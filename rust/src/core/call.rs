//! Anrufe nach MatrixRTC: Teilnahme im Raum bekannt geben und den Zugang zum
//! LiveKit-Server holen. Ton und Bild selbst laufen in der Oberflaeche ueber
//! LiveKit, nicht durch den Kern.

use std::{
    collections::{HashMap, HashSet},
    sync::Arc,
    time::{Duration, Instant},
};

use futures_util::{Stream, StreamExt};

use matrix_sdk::{
    deserialized_responses::SyncOrStrippedState,
    encryption::identities::Device,
    ruma::{
        api::{
            client::{delayed_events::update_delayed_event::UpdateAction, rtc::RtcTransport},
            error::ErrorKind,
        },
        events::call::member::{
            ActiveFocus, ActiveLivekitFocus, Application, CallApplicationContent,
            CallMemberEventContent, CallMemberStateKey, CallScope, Focus, LivekitFocus,
        },
        events::{
            rtc::notification::{
                NotificationType, OriginalSyncRtcNotificationEvent, RtcNotificationEventContent,
            },
            AnySyncMessageLikeEvent, Mentions, SyncMessageLikeEvent, SyncStateEvent,
            ToDeviceEventType,
        },
        serde::{
            base64::{Base64, Standard, UrlSafe},
            Raw,
        },
        MilliSecondsSinceUnixEpoch, OwnedDeviceId, OwnedEventId, OwnedRoomId, OwnedUserId, RoomId,
    },
    Client, Room,
};
use serde::Deserialize;
use serde_json::json;
use tokio::{sync::broadcast, task::JoinHandle};

use super::{Account, CallAccess, CallKey, CoreError, IncomingCall};

pub(super) const MEMBER_EVENT: &str = "org.matrix.msc3401.call.member";
/// Mit diesem Ereignis schickt jedes Geraet seinen Medienschluessel direkt
/// und Ende-zu-Ende verschluesselt an die anderen Geraete im Anruf.
const KEYS_EVENT: &str = "io.element.call.encryption_keys";
const KEY_LENGTH: usize = 16;
/// So lange klingelt es beim Angerufenen.
const RING_LIFETIME: Duration = Duration::from_secs(30);
const MAX_RING_LIFETIME_MS: u64 = 120_000;

/// So lange wartet der Server nach dem letzten Lebenszeichen, bevor er die
/// Teilnahme selbst beendet.
const LEAVE_DELAY: Duration = Duration::from_secs(8);
const HEARTBEAT: Duration = Duration::from_secs(4);
/// So lange gilt eine Teilnahme. In einem Sprachkanal bleibt man oft laenger,
/// deshalb wird sie vorher erneuert.
const MEMBERSHIP_LIFETIME: Duration = Duration::from_secs(4 * 60 * 60);
const RENEWAL: Duration = Duration::from_secs(3 * 60 * 60);
/// So lange haben die anderen Zeit, einen neuen Medienschluessel zu
/// empfangen, bevor damit verschluesselt wird (Wert wie bei Element Call).
const USE_KEY_DELAY: Duration = Duration::from_secs(1);
/// Kommt jemand dazu, wird ein juengerer Schluessel weiterverwendet, damit
/// nicht jeder Beitritt in einer Reihe einen neuen ausloest.
const KEY_GRACE: Duration = Duration::from_secs(10);

/// Eine laufende Teilnahme an einem Anruf.
pub(super) struct ActiveCall {
    heartbeat: Option<JoinHandle<()>>,
    key_sender: JoinHandle<()>,
    renewal: JoinHandle<()>,
    delay_id: Option<String>,
    pub(super) membership: Membership,
}

impl ActiveCall {
    pub(super) fn abort(&self) {
        if let Some(task) = &self.heartbeat {
            task.abort();
        }
        self.key_sender.abort();
        self.renewal.abort();
    }
}

/// Das eigene Teilnahme-Ereignis und alles, um es zu erneuern.
#[derive(Clone)]
pub(super) struct Membership {
    room: Room,
    state_key: CallMemberStateKey,
    device_id: OwnedDeviceId,
    focus: Focus,
    since: Instant,
    event: Arc<std::sync::Mutex<OwnedEventId>>,
}

impl Membership {
    pub(super) fn event_id(&self) -> OwnedEventId {
        self.event.lock().unwrap().clone()
    }

    fn content(
        device_id: &OwnedDeviceId,
        focus: &Focus,
        created: Option<MilliSecondsSinceUnixEpoch>,
        expires: Duration,
    ) -> CallMemberEventContent {
        CallMemberEventContent::new(
            Application::Call(CallApplicationContent::new(String::new(), CallScope::Room)),
            device_id.clone(),
            ActiveFocus::Livekit(ActiveLivekitFocus::new()),
            vec![focus.clone()],
            created,
            Some(expires),
        )
    }

    /// Verlaengert die Teilnahme. Ihr Beginn bleibt, damit sich an der
    /// Reihenfolge der Teilnehmer nichts aendert.
    async fn renew(&self) -> Result<(), CoreError> {
        let current = self
            .room
            .get_state_event_static_for_key::<CallMemberEventContent, _>(&self.state_key)
            .await
            .map_err(CoreError::other)?;
        let created =
            current
                .and_then(|raw| raw.deserialize().ok())
                .and_then(|event| match event {
                    SyncOrStrippedState::Sync(SyncStateEvent::Original(event)) => {
                        let memberships = event.content.memberships();
                        let created = memberships.first().and_then(|m| m.created_ts());
                        Some(created.unwrap_or(event.origin_server_ts))
                    }
                    _ => None,
                });
        // Ohne bekannten Beginn zaehlt die Zeit ab dem neuen Ereignis.
        let expires = match created {
            Some(_) => self.since.elapsed() + MEMBERSHIP_LIFETIME,
            None => MEMBERSHIP_LIFETIME,
        };
        let content = Self::content(&self.device_id, &self.focus, created, expires);
        let sent = self
            .room
            .send_state_event_for_key(&self.state_key, content)
            .await
            .map_err(CoreError::other)?;
        *self.event.lock().unwrap() = sent.event_id;
        Ok(())
    }

    /// Erneuert rechtzeitig, bei einem Fehler nach einer Minute noch einmal.
    async fn keep(self) {
        let mut wait = RENEWAL;
        loop {
            tokio::time::sleep(wait).await;
            wait = match self.renew().await {
                Ok(()) => RENEWAL,
                Err(_) => Duration::from_secs(60),
            };
        }
    }
}

type KeyStore = Arc<std::sync::Mutex<HashMap<OwnedRoomId, Vec<CallKey>>>>;

/// Merkt sich einen Schluessel und meldet ihn. Je Geraet und Nummer gilt nur
/// der neueste.
fn store_key(
    store: &KeyStore,
    updates: &broadcast::Sender<(String, CallKey)>,
    room_id: &RoomId,
    key: CallKey,
) {
    {
        let mut store = store.lock().unwrap();
        let keys = store.entry(room_id.to_owned()).or_default();
        keys.retain(|k| !(k.identity == key.identity && k.index == key.index));
        keys.push(key.clone());
    }
    let _ = updates.send((room_id.to_string(), key));
}

/// Was von anderen zu Anrufen eintrifft: ihre Medienschluessel (nur im
/// Speicher) und das Klingeln.
pub(super) struct CallInbox {
    received: KeyStore,
    updates: broadcast::Sender<(String, CallKey)>,
    rings: broadcast::Sender<IncomingCall>,
    listener: JoinHandle<()>,
}

impl CallInbox {
    /// Nimmt ab jetzt Schluessel entgegen. Unverschluesselt gesendete und
    /// solche fuer unbekannte Raeume werden verworfen.
    pub(super) fn start(client: &Client) -> Self {
        let received = KeyStore::default();
        let (updates, _) = broadcast::channel(64);
        let (rings, _) = broadcast::channel(8);
        let ring_sender = rings.clone();
        client.add_event_handler(
            // Bewusst alle Nachrichten-Ereignisse: Das Klingeln kommt je nach
            // Gegenstelle unter stabilem oder vorlaeufigem Namen an, und ein
            // Filter auf den Typ saehe nur den stabilen.
            move |event: AnySyncMessageLikeEvent, room: Room, client: Client| {
                let rings = ring_sender.clone();
                async move {
                    let AnySyncMessageLikeEvent::RtcNotification(SyncMessageLikeEvent::Original(
                        event,
                    )) = event
                    else {
                        return;
                    };
                    if let Some(call) = to_incoming_call(&event, &room, &client).await {
                        // Ohne Zuhoerer klingelt nichts; das ist gewollt.
                        let _ = rings.send(call);
                    }
                }
            },
        );
        let messages = client
            .subscribe_to_custom_to_device_messages(vec![ToDeviceEventType::from(KEYS_EVENT)]);
        let listener = {
            let client = client.clone();
            let received = received.clone();
            let updates = updates.clone();
            tokio::spawn(async move {
                let mut messages = Box::pin(messages);
                while let Some(message) = messages.next().await {
                    let Some(info) = &message.encryption_info else {
                        continue;
                    };
                    let Ok(content) = message.raw.get_field::<KeysContent>("content") else {
                        continue;
                    };
                    let Some((room_id, key)) = content
                        .and_then(|c| c.into_key(&info.sender, info.sender_device.as_deref()))
                    else {
                        continue;
                    };
                    if client.get_room(&room_id).is_none() {
                        continue;
                    }
                    store_key(&received, &updates, &room_id, key);
                }
            })
        };
        Self {
            received,
            updates,
            rings,
            listener,
        }
    }

    pub(super) fn stop(&self) {
        self.listener.abort();
    }
}

#[derive(Deserialize)]
struct KeysContent {
    keys: KeyEntry,
    room_id: OwnedRoomId,
    member: KeyMember,
}

#[derive(Deserialize)]
struct KeyEntry {
    index: u8,
    key: String,
}

#[derive(Deserialize)]
struct KeyMember {
    claimed_device_id: OwnedDeviceId,
}

impl KeysContent {
    /// Der Absender ist der kryptografisch belegte, nicht der behauptete.
    fn into_key(
        self,
        sender: &matrix_sdk::ruma::UserId,
        sender_device: Option<&matrix_sdk::ruma::DeviceId>,
    ) -> Option<(OwnedRoomId, CallKey)> {
        if sender_device.is_some_and(|d| d != self.member.claimed_device_id) {
            return None;
        }
        let key = Base64::<Standard>::parse(&self.keys.key)
            .map(Base64::into_inner)
            .or_else(|_| Base64::<UrlSafe>::parse(&self.keys.key).map(Base64::into_inner))
            .ok()?;
        Some((
            self.room_id,
            CallKey {
                identity: format!("{sender}:{}", self.member.claimed_device_id),
                index: self.keys.index,
                key,
            },
        ))
    }
}

/// Wo der Zugang zum LiveKit-Server zu holen ist.
struct Transport {
    sfu_url: String,
    /// Zugangsdienst fuer den aelteren Weg mit OpenID-Token.
    service_url: Option<String>,
}

#[derive(Deserialize)]
struct LegacyToken {
    url: String,
    jwt: String,
}

impl Account {
    /// Wer gerade im Anruf dieses Raums ist (Matrix-IDs, aelteste Teilnahme zuerst).
    pub fn call_participants(&self, room_id: &str) -> Vec<String> {
        let Ok(room_id) = RoomId::parse(room_id) else {
            return Vec::new();
        };
        let Some(room) = self.client.get_room(&room_id) else {
            return Vec::new();
        };
        let mut users: Vec<String> = Vec::new();
        for user in room.active_room_call_participants() {
            let user = user.to_string();
            if !users.contains(&user) {
                users.push(user);
            }
        }
        users
    }

    /// Tritt dem Anruf des Raums bei (oder beginnt ihn) und liefert den Zugang
    /// zum LiveKit-Server. Das Token steht nur im Speicher, nie im Log.
    pub async fn join_call(&self, room_id: &str) -> Result<CallAccess, CoreError> {
        let room = self.joined_room(room_id)?;
        let user_id = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        let device_id = self.client.device_id().ok_or(CoreError::InvalidSession)?;
        let member_id = format!("{device_id}_m.call");

        let starts_call = room.active_room_call_participants().is_empty();
        let transport = find_transport(&self.client, &room).await?;
        let (sfu_url, token) = get_token(&self.client, &room, &transport, &member_id).await?;

        let state_key = CallMemberStateKey::new(user_id.to_owned(), Some(member_id.clone()), true)
            .as_ref()
            .to_owned();

        // Zuerst die Abmeldung fuer den Notfall hinterlegen, dann anmelden:
        // So bleibt niemand im Anruf haengen, dessen Client abstuerzt.
        let delay_id = match room
            .send_state_event_raw(MEMBER_EVENT, &state_key, json!({}))
            .into_delayed(LEAVE_DELAY)
            .await
        {
            Ok(response) => Some(response.delay_id),
            // Server ohne verzoegerte Ereignisse: Die Teilnahme laeuft dann
            // erst mit ihrer Ablaufzeit aus.
            Err(_) => None,
        };

        let focus = match &transport.service_url {
            // Aeltere Gegenstellen (auch Element X) erwarten Dienstadresse und
            // Alias noch im Ereignis, deshalb die als veraltet markierte Form.
            #[allow(deprecated)]
            Some(service_url) => {
                let mut focus = LivekitFocus::with_service_url(service_url.clone());
                focus.alias = Some(room.room_id().to_string());
                Focus::Livekit(focus)
            }
            None => Focus::livekit(transport.sfu_url.clone()),
        };
        let member_key: CallMemberStateKey = state_key.parse().map_err(CoreError::other)?;
        let own_device = device_id.to_owned();
        let content = Membership::content(&own_device, &focus, None, MEMBERSHIP_LIFETIME);
        let joined = room
            .send_state_event_for_key(&member_key, content)
            .await
            .map_err(|e| match e.client_api_error_kind() {
                Some(ErrorKind::Forbidden) => CoreError::CallNotAllowed,
                _ => CoreError::other(e),
            })?;

        let heartbeat = delay_id.clone().map(|delay_id| {
            let client = self.client.clone();
            tokio::spawn(async move {
                loop {
                    tokio::time::sleep(HEARTBEAT).await;
                    // Ein verpasstes Lebenszeichen ist kein Fehler; das naechste folgt.
                    let _ = client
                        .update_delayed_event(delay_id.clone(), UpdateAction::Restart, None)
                        .await;
                }
            })
        });
        let membership = Membership {
            room: room.clone(),
            state_key: member_key,
            device_id: own_device,
            focus,
            since: Instant::now(),
            event: Arc::new(std::sync::Mutex::new(joined.event_id)),
        };
        // Wer einen Anruf beginnt, laesst es bei den anderen klingeln. In einen
        // Sprachkanal setzt man sich dagegen einfach hinein.
        if starts_call && !super::community::is_voice(&room) {
            let mut ring = RtcNotificationEventContent::new(
                MilliSecondsSinceUnixEpoch::now(),
                RING_LIFETIME,
                NotificationType::Ring,
            );
            ring.mentions = Some(Mentions::with_room_mention());
            // Klingelt es nicht, kommt der Anruf trotzdem zustande.
            let _ = room.send(ring).await;
        }

        let mut calls = self.calls.lock().await;
        if let Some(previous) = calls.remove(room.room_id()) {
            previous.abort();
        }
        let identity = format!("{user_id}:{device_id}");
        // Eigene Schluessel eines frueheren Anrufs gelten nicht mehr.
        if let Some(keys) = self
            .call_keys
            .received
            .lock()
            .unwrap()
            .get_mut(room.room_id())
        {
            keys.retain(|k| k.identity != identity);
        }
        let key = new_media_key();
        let key_sender = tokio::spawn(
            KeySender {
                client: self.client.clone(),
                room: room.clone(),
                received: self.call_keys.received.clone(),
                updates: self.call_keys.updates.clone(),
                own: CallKey {
                    identity: identity.clone(),
                    index: 0,
                    key: key.clone(),
                },
                created: Instant::now(),
                sent: HashSet::new(),
            }
            .run(),
        );
        calls.insert(
            room.room_id().to_owned(),
            ActiveCall {
                heartbeat,
                key_sender,
                renewal: tokio::spawn(membership.clone().keep()),
                delay_id,
                membership,
            },
        );
        drop(calls);
        // Sonst kaeme von mehreren Zeichen kurz hintereinander nur das letzte an.
        self.sync.open_room(room.room_id()).await;
        self.load_call_hands(room);

        Ok(CallAccess {
            sfu_url,
            token,
            identity,
            key,
            key_index: 0,
        })
    }

    /// Die bisher empfangenen Medienschluessel der anderen Teilnehmer, dazu
    /// der eigene, sobald er waehrend des Anrufs gewechselt hat.
    pub fn call_keys(&self, room_id: &str) -> Vec<CallKey> {
        let Ok(room_id) = RoomId::parse(room_id) else {
            return Vec::new();
        };
        let received = self.call_keys.received.lock().unwrap();
        received.get(&room_id).cloned().unwrap_or_default()
    }

    /// Meldet sich, wenn jemand anruft.
    pub fn incoming_calls(&self) -> impl Stream<Item = IncomingCall> + use<> {
        use broadcast::error::RecvError;
        let receiver = self.call_keys.rings.subscribe();
        futures_util::stream::unfold(receiver, |mut receiver| async move {
            loop {
                match receiver.recv().await {
                    Ok(call) => return Some((call, receiver)),
                    Err(RecvError::Lagged(_)) => continue,
                    Err(RecvError::Closed) => return None,
                }
            }
        })
    }

    /// Jeder neue Medienschluessel (auch der eigene nach einem Wechsel),
    /// zusammen mit seinem Raum.
    pub fn call_key_updates(&self) -> impl Stream<Item = (String, CallKey)> + use<> {
        use broadcast::error::RecvError;
        let receiver = self.call_keys.updates.subscribe();
        futures_util::stream::unfold(receiver, |mut receiver| async move {
            loop {
                match receiver.recv().await {
                    Ok(update) => return Some((update, receiver)),
                    Err(RecvError::Lagged(_)) => continue,
                    Err(RecvError::Closed) => return None,
                }
            }
        })
    }

    /// Erneuert die eigene Teilnahme sofort. Nur fuer Tests.
    #[doc(hidden)]
    pub async fn renew_call_for_test(&self, room_id: &str) -> Result<(), CoreError> {
        let room = self.joined_room(room_id)?;
        let calls = self.calls.lock().await;
        let call = calls.get(room.room_id()).ok_or(CoreError::NotInCall)?;
        call.membership.renew().await
    }

    /// Verlaesst den Anruf des Raums.
    pub async fn leave_call(&self, room_id: &str) -> Result<(), CoreError> {
        let room = self.joined_room(room_id)?;
        let user_id = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        let device_id = self.client.device_id().ok_or(CoreError::InvalidSession)?;
        let call = self.calls.lock().await.remove(room.room_id());
        if let Some(call) = &call {
            call.abort();
        }
        self.call_keys
            .received
            .lock()
            .unwrap()
            .remove(room.room_id());
        let state_key = CallMemberStateKey::new(
            user_id.to_owned(),
            Some(format!("{device_id}_m.call")),
            true,
        )
        .as_ref()
        .to_owned();
        room.send_state_event_raw(MEMBER_EVENT, &state_key, json!({}))
            .await
            .map_err(CoreError::other)?;
        // Die hinterlegte Abmeldung wird nicht mehr gebraucht.
        if let Some(delay_id) = call.and_then(|c| c.delay_id) {
            let _ = self
                .client
                .update_delayed_event(delay_id, UpdateAction::Cancel, None)
                .await;
        }
        Ok(())
    }

    pub(super) fn joined_room(&self, room_id: &str) -> Result<Room, CoreError> {
        let room_id: OwnedRoomId = RoomId::parse(room_id).map_err(|_| CoreError::RoomNotFound)?;
        self.client
            .get_room(&room_id)
            .ok_or(CoreError::RoomNotFound)
    }
}

/// Macht aus einem Klingel-Ereignis einen eingehenden Anruf. Eigene, alte
/// und stille Ereignisse klingeln nicht.
async fn to_incoming_call(
    event: &OriginalSyncRtcNotificationEvent,
    room: &Room,
    client: &Client,
) -> Option<IncomingCall> {
    if client.user_id() == Some(&*event.sender)
        || event.content.notification_type != NotificationType::Ring
    {
        return None;
    }
    if client.is_user_ignored(&event.sender).await {
        return None;
    }
    let now = MilliSecondsSinceUnixEpoch::now().get();
    let lifetime = u64::try_from(event.content.lifetime.as_millis()).ok()?;
    let sent: u64 = event.origin_server_ts.get().into();
    if u64::from(now) > sent.saturating_add(lifetime.min(MAX_RING_LIFETIME_MS)) {
        return None;
    }
    let room_name = super::people::room_name(room).await;
    let caller_name = match room.get_member_no_sync(&event.sender).await {
        Ok(Some(member)) => member.name().to_owned(),
        _ => event.sender.localpart().to_owned(),
    };
    Some(IncomingCall {
        room_id: room.room_id().to_string(),
        room_name,
        caller_id: event.sender.to_string(),
        caller_name,
    })
}

/// Ein frischer, zufaelliger Medienschluessel fuer dieses Geraet.
fn new_media_key() -> Vec<u8> {
    // Zufall aus der Kryptobibliothek des SDK (Betriebssystem-Zufall).
    let secret = matrix_sdk::encryption::vodozemac::Curve25519SecretKey::new();
    secret.to_bytes()[..KEY_LENGTH].to_vec()
}

type CallDevice = (OwnedUserId, OwnedDeviceId);

/// Verteilt den eigenen Medienschluessel an jedes Geraet im Anruf, auch an
/// solche, die spaeter dazukommen. Verlaesst jemand den Anruf, gibt es einen
/// neuen Schluessel, den nur die Verbliebenen bekommen; wer spaeter
/// dazukommt, kann das bisher Gesagte ebenfalls nicht entschluesseln.
struct KeySender {
    client: Client,
    room: Room,
    received: KeyStore,
    updates: broadcast::Sender<(String, CallKey)>,
    own: CallKey,
    created: Instant,
    /// Diese Geraete haben den aktuellen Schluessel.
    sent: HashSet<CallDevice>,
}

impl KeySender {
    async fn run(mut self) {
        let mut changes = self.room.subscribe_info();
        let mut updates = self.updates.subscribe();
        // Der erste Schluessel jedes anderen Geraets, um Rueckkehrer zu erkennen.
        let mut first_keys: HashMap<String, Vec<u8>> = {
            let received = self.received.lock().unwrap();
            let keys = received.get(self.room.room_id());
            keys.into_iter()
                .flatten()
                .filter(|k| k.index == 0)
                .map(|k| (k.identity.clone(), k.key.clone()))
                .collect()
        };
        loop {
            let devices = self.devices_in_call().await;
            let left = self
                .sent
                .iter()
                .any(|(user, device)| !self.room.is_device_in_active_room_call(user, device));
            let joined = devices.iter().any(|(id, _)| !self.sent.contains(id));
            let used = !self.sent.is_empty();
            let rotate = left || (joined && used && self.created.elapsed() > KEY_GRACE);
            if rotate {
                self.own.index = self.own.index.wrapping_add(1);
                self.own.key = new_media_key();
                self.created = Instant::now();
                self.sent.clear();
            }
            self.send(&devices).await;
            if rotate {
                // Erst verschluesseln, wenn die anderen ihn haben duerften.
                tokio::time::sleep(USE_KEY_DELAY).await;
                store_key(
                    &self.received,
                    &self.updates,
                    self.room.room_id(),
                    self.own.clone(),
                );
                // Inzwischen kann schon der Naechste gegangen sein.
                continue;
            }
            tokio::select! {
                _ = changes.next() => {}
                update = updates.recv() => if let Ok((room_id, key)) = update {
                    self.forget_returned(&room_id, key, &mut first_keys);
                },
                _ = tokio::time::sleep(Duration::from_secs(2)) => {}
            }
        }
    }

    /// Alle anderen Geraete, die gerade im Anruf sind.
    async fn devices_in_call(&self) -> Vec<(CallDevice, Device)> {
        let own = (self.client.user_id(), self.client.device_id());
        let mut found: Vec<(CallDevice, Device)> = Vec::new();
        for user in self.room.active_room_call_participants() {
            let Ok(devices) = self.client.encryption().get_user_devices(&user).await else {
                continue;
            };
            for device in devices.devices() {
                let id = (user.clone(), device.device_id().to_owned());
                if own != (Some(&*id.0), Some(&*id.1))
                    && self.room.is_device_in_active_room_call(&id.0, &id.1)
                    && !found.iter().any(|(known, _)| *known == id)
                {
                    found.push((id, device));
                }
            }
        }
        found
    }

    /// Schickt den aktuellen Schluessel an alle, die ihn noch nicht haben.
    async fn send(&mut self, devices: &[(CallDevice, Device)]) {
        let targets: Vec<_> = devices
            .iter()
            .filter(|(id, _)| !self.sent.contains(id))
            .collect();
        if targets.is_empty() {
            return;
        }
        let key = Base64::<Standard, _>::new(self.own.key.clone()).encode();
        let content = json!({
            "keys": { "index": self.own.index, "key": key },
            "room_id": self.room.room_id(),
            "member": { "claimed_device_id": self.client.device_id() },
            "session": { "call_id": "", "application": "m.call", "scope": "m.room" },
            "sent_ts": MilliSecondsSinceUnixEpoch::now(),
        });
        let Ok(content) = Raw::new(&content).map(Raw::cast_unchecked) else {
            return;
        };
        let result = self
            .client
            .encryption()
            .encrypt_and_send_raw_to_device(
                targets.iter().map(|(_, device)| device).collect(),
                KEYS_EVENT,
                content,
                matrix_sdk_base::crypto::CollectStrategy::AllDevices,
            )
            .await;
        // Was nicht ankam, wird in der naechsten Runde wiederholt.
        if let Ok(failures) = result {
            for (id, _) in targets {
                if !failures.contains(id) {
                    self.sent.insert(id.clone());
                }
            }
        }
    }

    /// Meldet sich ein Geraet mit einem anderen ersten Schluessel, war es
    /// zwischendurch weg (etwa nach einem Absturz) und braucht unseren neu.
    fn forget_returned(
        &mut self,
        room_id: &str,
        key: CallKey,
        first_keys: &mut HashMap<String, Vec<u8>>,
    ) {
        if room_id != self.room.room_id().as_str()
            || key.index != 0
            || key.identity == self.own.identity
        {
            return;
        }
        let before = first_keys.insert(key.identity.clone(), key.key.clone());
        if before.is_some_and(|before| before != key.key) {
            self.sent
                .retain(|(user, device)| format!("{user}:{device}") != key.identity);
        }
    }
}

/// Sucht den LiveKit-Server des eigenen Homeservers.
#[allow(deprecated)]
async fn find_transport(client: &Client, _room: &Room) -> Result<Transport, CoreError> {
    let transports = client
        .discover_rtc_transports()
        .await
        .map_err(CoreError::other)?
        .unwrap_or_default();
    let mut legacy = None;
    for transport in transports {
        match transport {
            RtcTransport::LiveKit(t) => {
                return Ok(Transport {
                    sfu_url: t.url,
                    service_url: t.service_url,
                });
            }
            RtcTransport::LegacyLiveKit(t) => {
                if let Some(service_url) = t.service_url {
                    legacy.get_or_insert(Transport {
                        sfu_url: t.url.unwrap_or_default(),
                        service_url: Some(service_url),
                    });
                }
            }
            _ => {}
        }
    }
    legacy.ok_or(CoreError::CallsNotSupported)
}

/// Holt das LiveKit-Token: zuerst ueber den Homeserver, sonst auf dem
/// aelteren Weg direkt beim Zugangsdienst.
async fn get_token(
    client: &Client,
    room: &Room,
    transport: &Transport,
    member_id: &str,
) -> Result<(String, String), CoreError> {
    if !transport.sfu_url.is_empty() {
        let response = client
            .rtc_livekit_get_token(
                transport.sfu_url.clone(),
                room.room_id().to_owned(),
                String::new(),
                member_id.to_owned(),
                None,
            )
            .await;
        if let Ok(response) = response {
            return Ok((transport.sfu_url.clone(), response.jwt));
        }
    }
    let service_url = transport
        .service_url
        .as_deref()
        .ok_or(CoreError::CallsNotSupported)?;
    legacy_token(client, room, service_url).await
}

async fn legacy_token(
    client: &Client,
    room: &Room,
    service_url: &str,
) -> Result<(String, String), CoreError> {
    let device_id = client.device_id().ok_or(CoreError::InvalidSession)?;
    let openid = client
        .account()
        .request_openid_token()
        .await
        .map_err(CoreError::other)?;
    let body = json!({
        "room": room.room_id(),
        "openid_token": {
            "access_token": openid.access_token,
            "token_type": "Bearer",
            "matrix_server_name": openid.matrix_server_name,
            "expires_in": openid.expires_in.as_secs(),
        },
        "device_id": device_id,
    });
    let response = client
        .http_client()
        .raw()
        .post(format!("{}/sfu/get", service_url.trim_end_matches('/')))
        .header("Content-Type", "application/json")
        .body(serde_json::to_vec(&body).map_err(CoreError::other)?)
        .send()
        .await
        .map_err(|_| CoreError::CallServiceUnreachable)?;
    if !response.status().is_success() {
        return Err(CoreError::CallServiceUnreachable);
    }
    let bytes = response
        .bytes()
        .await
        .map_err(|_| CoreError::CallServiceUnreachable)?;
    let token: LegacyToken =
        serde_json::from_slice(&bytes).map_err(|_| CoreError::CallServiceUnreachable)?;
    Ok((token.url, token.jwt))
}
