//! Verbindet die privaten Chats mit dem Netz aus `net`.
//!
//! **Schluessel.** Jedes Geraet hat je Chat eine eigene Megolm-Sitzung,
//! dieselbe Verschluesselung wie in Matrix-Raeumen. Solange der Server
//! erreichbar ist, bekommen die Geraete der anderen den Schluessel dazu, Ende
//! zu Ende verschluesselt. Wer ihn hat, bestaetigt das. Im Notfall laesst sich
//! nichts mehr austauschen.
//!
//! **Nachrichten.** Solange der Notfall-Betrieb laeuft, geht jede Textnachricht
//! doppelt hinaus: als Paket und in die Sende-Warteschlange von Matrix. Beide
//! tragen dieselbe Kennung. Kommt spaeter die Fassung vom Server, ersetzt sie
//! die aus dem Paket.

use std::{
    collections::{BTreeMap, BTreeSet},
    path::Path,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};

use futures_util::{Stream, StreamExt};
use matrix_sdk::{
    config::RequestConfig,
    deserialized_responses::EncryptionInfo,
    encryption::identities::Device,
    event_handler::RawEvent,
    notification_settings::RoomNotificationMode,
    ruma::{
        events::{AnySyncMessageLikeEvent, AnyToDeviceEventContent, ToDeviceEventType},
        serde::Raw,
        OwnedDeviceId, OwnedRoomId, OwnedUserId, RoomId,
    },
    Client, Room, RoomMemberships, RoomState,
};
use matrix_sdk_base::crypto::CollectStrategy;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use tokio::{
    sync::{broadcast, Mutex, Notify},
    task::JoinHandle,
};
use vodozemac::megolm::{
    GroupSession, GroupSessionPickle, InboundGroupSession, InboundGroupSessionPickle,
    MegolmMessage, SessionConfig, SessionKey,
};

use super::{
    net::random_bytes,
    packet::{now_s, PacketId, MAX_HOPS, MAX_PACKET},
    Net, NetStatus, Packet, Priority, Way, Ways,
};
use crate::core::{
    area, community, thread::ChatId, vanish, Account, CoreError, Hint, Message, MessageKind,
    RoomPreview, RoomSummary, SendState,
};

const KEY_EVENT: &str = "app.simul.emergency.key";
const FIELD: &str = "app.simul.emergency";
const STORE: &[u8] = b"app.simul.emergency";
/// Mehr Text traegt kein Paket. Das sind etwa vier SMS.
pub const MAX_TEXT: usize = 600;
/// In groesseren Raeumen fragt niemand nach dem Einzelnen.
const MAX_PEOPLE: u64 = 50;
/// Empfangsbestaetigungen kosten Sendezeit, deshalb nur im kleinen Kreis.
const MAX_RECEIPTS: u64 = 6;
const DAY_MS: u64 = 24 * 60 * 60 * 1000;
const KEY_AGE_MS: u64 = 30 * DAY_MS;
/// Antwortet ein Geraet nicht, etwa weil es ausgeschaltet war.
const ASK_AGAIN_MS: u64 = DAY_MS;
const KEEP_MESSAGES_MS: u64 = 30 * DAY_MS;
const MAX_MESSAGES: usize = 1000;
/// Aeltere Schluessel eines Geraets fuer Pakete, die noch unterwegs sind.
const KEYS_PER_DEVICE: usize = 3;
const PROBE: Duration = Duration::from_secs(20);
const PREPARE: Duration = Duration::from_secs(10 * 60);

/// Was fuer eine Nachricht es ist.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Urgency {
    Text,
    /// „Mir geht es gut.“
    Alive,
    /// „Ich brauche Hilfe.“
    Help,
}

/// Was der Notfall-Betrieb ueber eine Nachricht im Verlauf weiss.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EmergencyMark {
    pub id: String,
    pub urgency: Urgency,
    /// Der Weg, ueber den sie kam. `None` bei eigenen und bei solchen, die
    /// zuerst ueber den Server kamen.
    pub way: Option<Way>,
    /// Die Nachricht ist ohne Server unterwegs oder angekommen und auf dem
    /// Server noch nicht zu finden.
    pub pending: bool,
    /// Matrix-IDs derer, die den Empfang ohne Server bestaetigt haben.
    pub received_by: Vec<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct EmergencyConfig {
    pub enabled: bool,
    /// Wege auch benutzen, solange der Server erreichbar ist.
    pub always: bool,
    pub ways: Ways,
}

/// Wie gut ein Chat vorbereitet ist.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Readiness {
    pub room_id: String,
    /// Matrix-IDs derer, die ohne Server erreichbar waeren.
    pub ready: Vec<String>,
    /// Alle im Chat ausser einem selbst.
    pub people: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EmergencyStatus {
    pub enabled: bool,
    /// `None`, solange noch nicht nachgesehen wurde.
    pub online: Option<bool>,
    pub net: NetStatus,
    pub rooms: Vec<Readiness>,
}

#[derive(Serialize, Deserialize)]
struct KeyContent {
    v: u32,
    room_id: OwnedRoomId,
    /// Der eigene Schluessel, falls der andere ihn noch nicht hat.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    key: Option<String>,
    /// Welche Sitzung des anderen dieses Geraet lesen kann.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    have: Option<String>,
    /// Der Notfall-Betrieb ist dort jetzt aus.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    off: bool,
}

/// Ein Geraet, das den eigenen Schluessel bekommen hat.
#[derive(Serialize, Deserialize, Clone)]
struct Given {
    user: OwnedUserId,
    device: OwnedDeviceId,
    sent_ms: u64,
    confirmed: bool,
}

#[derive(Serialize, Deserialize)]
struct OwnKey {
    session: GroupSessionPickle,
    id: String,
    created_ms: u64,
    given: Vec<Given>,
}

#[derive(Serialize, Deserialize)]
struct TheirKey {
    room_id: OwnedRoomId,
    user: OwnedUserId,
    device: OwnedDeviceId,
    id: String,
    session: InboundGroupSessionPickle,
    /// Schon gelesene Nachrichten: Keine laesst sich noch einmal einspielen.
    seen: BTreeSet<u32>,
}

#[derive(Serialize, Deserialize, Clone)]
struct Stored {
    id: String,
    room_id: OwnedRoomId,
    sender: OwnedUserId,
    urgency: Urgency,
    text: String,
    at_ms: u64,
    way: Option<Way>,
    read: bool,
    /// Die Fassung vom Server ist da.
    replaced: bool,
    received_by: BTreeSet<OwnedUserId>,
    /// Nur bei eigenen: das Paket dazu.
    packet: Option<PacketId>,
}

/// Alles, was zwischen zwei Starts bleibt. Liegt in der verschluesselten
/// Datenbank des Kontos.
#[derive(Serialize, Deserialize, Default)]
struct Book {
    own: BTreeMap<OwnedRoomId, OwnKey>,
    theirs: Vec<TheirKey>,
    messages: Vec<Stored>,
}

/// Der Klartext eines Pakets.
#[derive(Debug, PartialEq, Eq)]
enum Letter {
    Message {
        urgency: Urgency,
        id: [u8; 8],
        text: String,
    },
    Receipt([u8; 8]),
}

impl Letter {
    fn to_bytes(&self) -> Vec<u8> {
        let (kind, id, text) = match self {
            Self::Message { urgency, id, text } => (*urgency as u8, id, text.as_str()),
            Self::Receipt(id) => (3, id, ""),
        };
        [&[kind], &id[..], text.as_bytes()].concat()
    }

    fn from_bytes(bytes: &[u8]) -> Option<Self> {
        let (kind, rest) = bytes.split_first()?;
        let (id, text) = rest.split_at_checked(8)?;
        let id = id.try_into().ok()?;
        let urgency = match kind {
            0 => Urgency::Text,
            1 => Urgency::Alive,
            2 => Urgency::Help,
            3 => return Some(Self::Receipt(id)),
            _ => return None,
        };
        let text = std::str::from_utf8(text).ok()?.trim();
        (!text.is_empty()).then(|| Self::Message {
            urgency,
            id,
            text: text.to_owned(),
        })
    }

    fn priority(&self) -> Priority {
        match self {
            Self::Message { urgency, .. } => match urgency {
                Urgency::Text => Priority::Text,
                Urgency::Alive => Priority::Alive,
                Urgency::Help => Priority::Help,
            },
            Self::Receipt(_) => Priority::Text,
        }
    }
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Bindet Zeit und Vorrang an die Sitzung. Deren Kennung steht nie im Paket:
/// Wer den Schluessel nicht hat, sieht nicht, welche Pakete zusammengehoeren.
fn tag(session: &str, created: u32, priority: Priority, body: &[u8]) -> [u8; 8] {
    let mut hash = Sha256::new();
    hash.update(b"simul-notfall-1");
    hash.update(session);
    hash.update(created.to_be_bytes());
    hash.update([priority as u8]);
    hash.update(body);
    hash.finalize()[..8].try_into().unwrap()
}

impl OwnKey {
    fn new(now: u64) -> Self {
        let session = GroupSession::new(SessionConfig::version_1());
        Self {
            id: session.session_id(),
            session: session.pickle(),
            created_ms: now,
            given: Vec::new(),
        }
    }

    fn key(&self) -> String {
        self.open().session_key().to_base64()
    }

    fn open(&self) -> GroupSession {
        // `GroupSessionPickle` laesst sich nicht kopieren.
        let copy = serde_json::to_value(&self.session).and_then(serde_json::from_value);
        GroupSession::from_pickle(copy.expect("eigene Sitzung"))
    }

    fn seal(&mut self, letter: &Letter, created: u32) -> Packet {
        let mut session = self.open();
        let body = session.encrypt(letter.to_bytes()).to_bytes();
        self.session = session.pickle();
        let priority = letter.priority();
        Packet {
            priority,
            hops: MAX_HOPS,
            created,
            tag: tag(&self.id, created, priority, &body),
            body,
        }
    }
}

impl Book {
    /// Oeffnet ein Paket, wenn es fuer dieses Geraet ist und noch nicht
    /// gelesen wurde.
    fn open(&mut self, packet: &Packet) -> Option<(OwnedRoomId, OwnedUserId, Letter)> {
        let key = self
            .theirs
            .iter_mut()
            .find(|k| tag(&k.id, packet.created, packet.priority, &packet.body) == packet.tag)?;
        let message = MegolmMessage::from_bytes(&packet.body).ok()?;
        if key.seen.contains(&message.message_index()) {
            return None;
        }
        let copy = serde_json::to_value(&key.session).and_then(serde_json::from_value);
        let mut session = InboundGroupSession::from_pickle(copy.ok()?);
        let opened = session.decrypt(&message).ok()?;
        key.seen.insert(opened.message_index);
        let letter = Letter::from_bytes(&opened.plaintext)?;
        Some((key.room_id.clone(), key.user.clone(), letter))
    }

    fn learn(&mut self, new: TheirKey) {
        let same =
            |k: &TheirKey| k.room_id == new.room_id && k.user == new.user && k.device == new.device;
        if self.theirs.iter().any(|k| same(k) && k.id == new.id) {
            return;
        }
        if self.theirs.iter().filter(|k| same(k)).count() >= KEYS_PER_DEVICE {
            if let Some(oldest) = self.theirs.iter().position(same) {
                self.theirs.remove(oldest);
            }
        }
        self.theirs.push(new);
    }

    fn add(&mut self, message: Stored, now: u64) {
        self.messages.retain(|m| m.at_ms + KEEP_MESSAGES_MS > now);
        if self.messages.len() >= MAX_MESSAGES {
            self.messages.remove(0);
        }
        self.messages.push(message);
    }

    /// Wer im Chat die eigenen Pakete lesen kann.
    fn ready(&self, room: &RoomId, own: &OwnedUserId) -> BTreeSet<OwnedUserId> {
        let given = self.own.get(room).into_iter().flat_map(|k| &k.given);
        given
            .filter(|g| g.confirmed && g.user != *own)
            .map(|g| g.user.clone())
            .collect()
    }
}

pub(in crate::core) struct Emergency {
    pub(super) shared: Arc<Shared>,
    tasks: Vec<JoinHandle<()>>,
}

pub(in crate::core) struct Shared {
    client: Client,
    pub(super) net: Arc<Net>,
    book: Mutex<Book>,
    config: std::sync::Mutex<EmergencyConfig>,
    online: std::sync::Mutex<Option<bool>>,
    changed: broadcast::Sender<()>,
    room_changes: broadcast::Sender<()>,
    hints: broadcast::Sender<Hint>,
    /// Sofort nachsehen, statt auf den naechsten Takt zu warten.
    wake: Notify,
    prepare: AtomicBool,
}

fn now_ms() -> u64 {
    vanish::now_ms()
}

/// Kennung und Art aus dem Inhalt einer Matrix-Nachricht.
fn read_field(content: &Value) -> Option<(String, Urgency)> {
    let field = content.get(FIELD)?;
    let id = field.get("id")?.as_str()?;
    let valid = id.len() == 16 && id.bytes().all(|b| b.is_ascii_hexdigit());
    let urgency = match field.get("urgency").and_then(Value::as_str) {
        Some("help") => Urgency::Help,
        Some("alive") => Urgency::Alive,
        _ => Urgency::Text,
    };
    valid.then(|| (id.to_owned(), urgency))
}

/// Dasselbe aus einem ganzen Ereignis.
pub(in crate::core) fn describe<T>(event: &Raw<T>) -> Option<EmergencyMark> {
    let (id, urgency) = read_field(&event.get_field("content").ok()??)?;
    Some(EmergencyMark {
        id,
        urgency,
        way: None,
        pending: false,
        received_by: Vec::new(),
    })
}

/// Nur private, verschluesselte Chats mit ueberschaubar vielen Menschen.
fn is_suitable(room: &Room) -> bool {
    room.state() == RoomState::Joined
        && room.encryption_state().is_encrypted()
        && !room.is_space()
        && !area::is_area(room)
        && !community::is_forum(room)
        && (2..=MAX_PEOPLE).contains(&room.active_members_count())
}

impl Emergency {
    pub(in crate::core) async fn start(
        client: &Client,
        data_dir: &Path,
        hints: broadcast::Sender<Hint>,
        room_changes: broadcast::Sender<()>,
    ) -> Self {
        let stored = client.state_store().get_custom_value(STORE).await;
        let book = stored
            .ok()
            .flatten()
            .and_then(|v| serde_json::from_slice(&v).ok())
            .unwrap_or_default();
        let shared = Arc::new(Shared {
            client: client.clone(),
            net: Net::new(Some(data_dir.join("notfall.pakete"))),
            book: Mutex::new(book),
            config: Default::default(),
            online: Default::default(),
            changed: broadcast::channel(16).0,
            room_changes,
            hints,
            wake: Notify::new(),
            prepare: AtomicBool::new(true),
        });
        let handler = Arc::downgrade(&shared);
        client.add_event_handler(move |_: AnySyncMessageLikeEvent, raw: RawEvent| {
            let shared = handler.upgrade();
            async move {
                let raw = Raw::<Value>::from_json(raw.0);
                let sender = raw.get_field::<OwnedUserId>("sender").ok().flatten();
                if let (Some(shared), Some(mark), Some(sender)) = (shared, describe(&raw), sender) {
                    shared.replace(&mark.id, &sender).await;
                }
            }
        });
        let keys =
            client.subscribe_to_custom_to_device_messages(vec![ToDeviceEventType::from(KEY_EVENT)]);
        let tasks = vec![
            tokio::spawn({
                let shared = shared.clone();
                async move {
                    let mut keys = Box::pin(keys);
                    while let Some(message) = keys.next().await {
                        if let (Some(info), Ok(Some(content))) = (
                            &message.encryption_info,
                            message.raw.get_field::<KeyContent>("content"),
                        ) {
                            // Scheitert die Antwort, fragt der andere wieder.
                            let _ = shared.receive_key(info, content).await;
                        }
                    }
                }
            }),
            tokio::spawn({
                let shared = shared.clone();
                async move {
                    let mut arrivals = shared.net.arrivals();
                    loop {
                        match arrivals.recv().await {
                            Ok(arrival) if arrival.way != Way::Own => {
                                shared.read(&arrival.packet, arrival.way).await;
                            }
                            Ok(_) => {}
                            Err(broadcast::error::RecvError::Lagged(_)) => {
                                shared.read_all().await;
                            }
                            Err(broadcast::error::RecvError::Closed) => return,
                        }
                    }
                }
            }),
            tokio::spawn(watch_over(shared.clone())),
        ];
        Self { shared, tasks }
    }

    pub(in crate::core) fn shared(&self) -> Arc<Shared> {
        self.shared.clone()
    }

    pub(in crate::core) fn stop(&self) {
        for task in &self.tasks {
            task.abort();
        }
        self.shared.net.configure(None);
        self.shared.net.save();
    }
}

impl Drop for Emergency {
    fn drop(&mut self) {
        self.stop();
    }
}

/// Sieht nach, ob der Server da ist, tauscht dann Schluessel aus und schaltet
/// sonst die Wege ein.
async fn watch_over(shared: Arc<Shared>) {
    let mut missed = 0u32;
    let mut reached = 0u32;
    let mut prepared: Option<tokio::time::Instant> = None;
    loop {
        if !shared.config().enabled {
            shared.wake.notified().await;
            (missed, reached) = (0, 0);
            continue;
        }
        let request = RequestConfig::new()
            .disable_retry()
            .timeout(Duration::from_secs(6));
        if shared
            .client
            .fetch_server_versions(Some(request))
            .await
            .is_ok()
        {
            (missed, reached) = (0, reached.saturating_add(1));
        } else {
            (missed, reached) = (missed.saturating_add(1), 0);
        }
        // Ein einzelner Aussetzer ist noch kein Ausfall. Und ist der Server
        // wieder da, bleiben die Wege eine Weile an, damit Bestaetigungen noch
        // ankommen.
        let before = *shared.online.lock().unwrap();
        let online = match (missed, reached) {
            (0, _) if before.is_none() || reached >= 3 => Some(true),
            (0, _) => before,
            (2.., _) => Some(false),
            _ => before,
        };
        if online != before {
            *shared.online.lock().unwrap() = online;
            shared.apply();
        }
        if reached == 1 {
            // Nach einem Netzfehler wartet die Sende-Warteschlange sonst, bis
            // jemand etwas Neues schreibt.
            shared.client.send_queue().set_enabled(true).await;
        }
        let asked = shared.prepare.swap(false, Ordering::Relaxed);
        let due = prepared.is_none_or(|at| at.elapsed() > PREPARE);
        if reached > 0 && (asked || due) {
            shared.prepare_all().await;
            prepared = Some(tokio::time::Instant::now());
        } else if asked {
            shared.prepare.store(true, Ordering::Relaxed);
        }
        let pause = if missed == 1 {
            Duration::from_secs(3)
        } else {
            PROBE
        };
        tokio::select! {
            () = tokio::time::sleep(pause) => {}
            () = shared.wake.notified() => {}
        }
    }
}

impl Shared {
    fn config(&self) -> EmergencyConfig {
        self.config.lock().unwrap().clone()
    }

    fn own_user(&self) -> Option<OwnedUserId> {
        self.client.user_id().map(ToOwned::to_owned)
    }

    /// Schaltet die Wege passend zu Einstellung und Lage.
    fn apply(&self) {
        let config = self.config();
        let offline = *self.online.lock().unwrap() == Some(false);
        let run = config.enabled && (config.always || offline);
        self.net.configure(run.then_some(&config.ways));
        self.touch();
    }

    fn touch(&self) {
        let _ = self.changed.send(());
    }

    async fn save(&self, book: &Book) -> Result<(), CoreError> {
        area::write_value(&self.client, STORE, book).await
    }

    async fn prepare_all(&self) {
        let rooms = self.client.joined_rooms();
        for room in rooms.iter().filter(|r| is_suitable(r)) {
            // Beim naechsten Mal wieder.
            let _ = self.prepare_room(room).await;
        }
        self.touch();
    }

    /// Gibt den eigenen Schluessel an alle, die ihn noch nicht haben.
    async fn prepare_room(&self, room: &Room) -> Result<(), CoreError> {
        let members = room
            .members(RoomMemberships::JOIN)
            .await
            .map_err(CoreError::other)?;
        let users: BTreeSet<OwnedUserId> = members.iter().map(|m| m.user_id().to_owned()).collect();
        let mut devices = Vec::new();
        for user in &users {
            devices.extend(self.devices_of(user).await);
        }
        let now = now_ms();
        let (targets, content) = {
            let mut book = self.book.lock().await;
            // Wer nicht mehr dabei ist, liest auch nicht mehr mit.
            book.theirs
                .retain(|k| k.room_id != room.room_id() || users.contains(&k.user));
            let own = book
                .own
                .entry(room.room_id().to_owned())
                .or_insert_with(|| OwnKey::new(now));
            if own.given.iter().any(|g| !users.contains(&g.user))
                || now.saturating_sub(own.created_ms) > KEY_AGE_MS
            {
                *own = OwnKey::new(now);
            }
            own.given.retain(|g| {
                devices
                    .iter()
                    .any(|d| d.user_id() == g.user && d.device_id() == g.device)
            });
            let mut targets = Vec::new();
            for device in &devices {
                let known = own
                    .given
                    .iter_mut()
                    .find(|g| g.user == device.user_id() && g.device == device.device_id());
                match known {
                    Some(g) if g.confirmed || g.sent_ms + ASK_AGAIN_MS > now => continue,
                    Some(g) => g.sent_ms = now,
                    None => own.given.push(Given {
                        user: device.user_id().to_owned(),
                        device: device.device_id().to_owned(),
                        sent_ms: now,
                        confirmed: false,
                    }),
                }
                targets.push(device);
            }
            let content = KeyContent {
                v: 1,
                room_id: room.room_id().to_owned(),
                key: Some(own.key()),
                have: None,
                off: false,
            };
            if !targets.is_empty() {
                self.save(&book).await?;
            }
            (targets, content)
        };
        self.tell(targets, &content).await
    }

    async fn devices_of(&self, user: &OwnedUserId) -> Vec<Device> {
        let encryption = self.client.encryption();
        let mut devices: Vec<Device> = Vec::new();
        for attempt in 0..2 {
            if attempt > 0 {
                let _ = encryption.request_user_identity(user).await;
            }
            let known = encryption.get_user_devices(user).await.ok();
            devices = known.iter().flat_map(|all| all.devices()).collect();
            if !devices.is_empty() {
                break;
            }
        }
        let own = (self.client.user_id(), self.client.device_id());
        devices.retain(|d| (Some(d.user_id()), Some(d.device_id())) != own);
        devices
    }

    async fn tell(&self, devices: Vec<&Device>, content: &KeyContent) -> Result<(), CoreError> {
        if devices.is_empty() {
            return Ok(());
        }
        let raw: Raw<AnyToDeviceEventContent> = Raw::new(content)
            .map_err(CoreError::other)?
            .cast_unchecked();
        self.client
            .encryption()
            // Dieselben Geraete, die auch die Nachrichten des Chats lesen.
            .encrypt_and_send_raw_to_device(devices, KEY_EVENT, raw, CollectStrategy::AllDevices)
            .await
            .map(|_| ())
            .map_err(CoreError::other)
    }

    async fn receive_key(
        &self,
        info: &EncryptionInfo,
        content: KeyContent,
    ) -> Result<(), CoreError> {
        let (true, 1) = (self.config().enabled, content.v) else {
            return Ok(());
        };
        let Some(room) = self.client.get_room(&content.room_id) else {
            return Ok(());
        };
        let member = room.get_member(&info.sender).await;
        let joined = matches!(member, Ok(Some(m)) if *m.membership() == matrix_sdk::ruma::events::room::member::MembershipState::Join);
        if !is_suitable(&room) || !joined || !area::is_from_sender(&self.client, info).await {
            return Ok(());
        }
        // Belegt ist nur der Schluessel, mit dem verschluesselt wurde. Das Geraet
        // dazu steht in der eigenen Liste, nicht in der Nachricht.
        let matrix_sdk::deserialized_responses::AlgorithmInfo::OlmV1Curve25519AesSha2 {
            curve25519_public_key_base64: sender_key,
        } = &info.algorithm_info
        else {
            return Ok(());
        };
        let devices = self.devices_of(&info.sender).await;
        let Some(device) = devices.iter().find(|d| {
            d.curve25519_key()
                .is_some_and(|k| k.to_base64() == *sender_key)
        }) else {
            return Ok(());
        };
        let now = now_ms();
        let mut learned = None;
        let answer = {
            let mut book = self.book.lock().await;
            if let Some(key) = content.key.as_deref() {
                let key = SessionKey::from_base64(key).map_err(CoreError::other)?;
                let session = InboundGroupSession::new(&key, SessionConfig::version_1());
                let id = session.session_id();
                book.learn(TheirKey {
                    room_id: content.room_id.clone(),
                    user: info.sender.clone(),
                    device: device.device_id().to_owned(),
                    id: id.clone(),
                    session: session.pickle(),
                    seen: BTreeSet::new(),
                });
                learned = Some(id);
            }
            let own = book
                .own
                .entry(content.room_id.clone())
                .or_insert_with(|| OwnKey::new(now));
            let confirmed = content.have.as_ref() == Some(&own.id);
            let position = own
                .given
                .iter()
                .position(|g| g.user == info.sender && g.device == device.device_id());
            let entry = match position {
                Some(position) => &mut own.given[position],
                None => {
                    own.given.push(Given {
                        user: info.sender.clone(),
                        device: device.device_id().to_owned(),
                        sent_ms: now,
                        confirmed: false,
                    });
                    own.given.last_mut().unwrap()
                }
            };
            entry.confirmed = confirmed;
            entry.sent_ms = now;
            // Ohne Schluessel und mit richtiger Bestaetigung ist alles gesagt.
            let answer = (!content.off && (learned.is_some() || !confirmed)).then(|| KeyContent {
                v: 1,
                room_id: content.room_id.clone(),
                key: (!confirmed).then(|| own.key()),
                have: learned.clone(),
                off: false,
            });
            self.save(&book).await?;
            answer
        };
        self.touch();
        if learned.is_some() {
            // Vielleicht liegt schon etwas da, das erst jetzt lesbar ist.
            self.read_all().await;
        }
        match answer {
            Some(answer) => self.tell(vec![device], &answer).await,
            None => Ok(()),
        }
    }

    /// Sagt allen, die den Schluessel haben, dass hier niemand mehr zuhoert.
    async fn sign_off(&self) {
        let given: Vec<(OwnedRoomId, Vec<Given>)> = {
            let mut book = self.book.lock().await;
            let given = book
                .own
                .iter_mut()
                .map(|(room, key)| (room.clone(), std::mem::take(&mut key.given)))
                .collect();
            let _ = self.save(&book).await;
            given
        };
        for (room_id, given) in given {
            let mut devices = Vec::new();
            for g in given {
                let encryption = self.client.encryption();
                let device = encryption.get_device(&g.user, &g.device).await;
                devices.extend(device.ok().flatten());
            }
            let content = KeyContent {
                v: 1,
                room_id,
                key: None,
                have: None,
                off: true,
            };
            let _ = self.tell(devices.iter().collect(), &content).await;
        }
    }

    async fn read_all(&self) {
        for (_, held) in self.net.to_share_all() {
            if !held.own {
                self.read(&held.packet, Way::File).await;
            }
        }
    }

    /// Liest ein Paket, wenn es fuer dieses Geraet ist.
    async fn read(&self, packet: &Packet, way: Way) {
        if !self.config().enabled {
            return;
        }
        let mut book = self.book.lock().await;
        let Some((room_id, sender, letter)) = book.open(packet) else {
            return;
        };
        let room = self.client.get_room(&room_id);
        let Some(room) = room.filter(|r| r.state() == RoomState::Joined) else {
            return;
        };
        if self.client.is_user_ignored(&sender).await {
            return;
        }
        match letter {
            Letter::Receipt(id) => {
                let id = hex(&id);
                let own = self.own_user();
                let ready = own.as_ref().map(|own| book.ready(&room_id, own));
                let message = book.messages.iter_mut().find(|m| {
                    m.id == id && m.room_id == room_id && Some(&m.sender) == own.as_ref()
                });
                if let Some(message) = message {
                    message.received_by.insert(sender);
                    let all = ready.is_some_and(|r| r.is_subset(&message.received_by));
                    if let (true, Some(packet)) = (all, message.packet) {
                        self.net.settle(&packet);
                    }
                }
                let _ = self.save(&book).await;
                drop(book);
            }
            Letter::Message { urgency, id, text } => {
                let id_text = hex(&id);
                if book.messages.iter().any(|m| m.id == id_text) {
                    let _ = self.save(&book).await;
                    return;
                }
                let now = now_ms();
                let own = Some(&sender) == self.own_user().as_ref();
                let stored = Stored {
                    id: id_text,
                    room_id: room_id.clone(),
                    sender: sender.clone(),
                    urgency,
                    text,
                    at_ms: (u64::from(packet.created) * 1000).min(now),
                    way: Some(way),
                    read: own,
                    replaced: false,
                    received_by: BTreeSet::new(),
                    packet: None,
                };
                book.add(stored.clone(), now);
                if !own && room.active_members_count() <= MAX_RECEIPTS {
                    if let Some(key) = book.own.get_mut(&room_id) {
                        let receipt = key.seal(&Letter::Receipt(id), now_s());
                        self.net.publish(receipt);
                    }
                }
                let _ = self.save(&book).await;
                drop(book);
                if !own {
                    self.announce(&room, &stored).await;
                }
            }
        }
        self.touch();
        let _ = self.room_changes.send(());
    }

    async fn announce(&self, room: &Room, message: &Stored) {
        if message.urgency != Urgency::Help {
            let settings = self.client.notification_settings().await;
            let mode = settings
                .get_user_defined_room_notification_mode(room.room_id())
                .await;
            if mode == Some(RoomNotificationMode::Mute) {
                return;
            }
        }
        let name = room
            .get_member_no_sync(&message.sender)
            .await
            .ok()
            .flatten();
        let _ = self.hints.send(Hint {
            room_id: room.room_id().to_string(),
            room_name: crate::core::people::room_name(room).await,
            sender_name: name.map_or_else(
                || message.sender.localpart().to_owned(),
                |member| member.name().to_owned(),
            ),
            body: Some(message.text.clone()),
            is_invite: false,
            area: None,
        });
    }

    /// Die Fassung vom Server ist da.
    async fn replace(&self, id: &str, sender: &OwnedUserId) {
        let mut book = self.book.lock().await;
        let mut found = false;
        for message in book
            .messages
            .iter_mut()
            .filter(|m| m.id == id && m.sender == *sender)
        {
            found |= !message.replaced;
            message.replaced = true;
        }
        if found {
            let _ = self.save(&book).await;
            drop(book);
            self.touch();
            let _ = self.room_changes.send(());
        }
    }

    /// Ob diese Nachricht schon als Paket ankam und gemeldet wurde.
    pub(in crate::core) async fn has_announced(
        &self,
        notification: &matrix_sdk::sync::Notification,
    ) -> bool {
        use matrix_sdk::deserialized_responses::RawAnySyncOrStrippedTimelineEvent as Event;
        let Event::Sync(event) = &notification.event else {
            return false;
        };
        let Some(mark) = describe(event) else {
            return false;
        };
        let book = self.book.lock().await;
        book.messages
            .iter()
            .any(|m| m.id == mark.id && m.way.is_some())
    }

    pub(in crate::core) fn changes(&self) -> impl Stream<Item = ()> + use<> {
        use broadcast::error::RecvError;
        futures_util::stream::unfold(self.changed.subscribe(), |mut receiver| async move {
            match receiver.recv().await {
                Err(RecvError::Closed) => None,
                _ => Some(((), receiver)),
            }
        })
    }

    /// Ergaenzt einen Verlauf um das, was nur als Paket ankam, und um das, was
    /// ueber die eigenen Pakete bekannt ist.
    pub(in crate::core) async fn merge(
        &self,
        room: &Room,
        mut messages: Vec<Message>,
    ) -> Vec<Message> {
        let stored: Vec<Stored> = {
            let book = self.book.lock().await;
            let here = |m: &&Stored| m.room_id == room.room_id();
            book.messages.iter().filter(here).cloned().collect()
        };
        let own = self.own_user();
        let lifetime = vanish::lifetime(room);
        for message in stored {
            let is_own = Some(&message.sender) == own.as_ref();
            let mark = |pending| EmergencyMark {
                id: message.id.clone(),
                urgency: message.urgency,
                way: message.way,
                pending,
                received_by: message
                    .received_by
                    .iter()
                    .map(ToString::to_string)
                    .collect(),
            };
            let twin = messages
                .iter_mut()
                .find(|m| m.emergency.as_ref().is_some_and(|e| e.id == message.id));
            if let Some(twin) = twin {
                // Den Absender bestimmt der Server, nicht das Paket.
                if twin.sender == message.sender {
                    twin.emergency = Some(mark(false));
                }
                continue;
            }
            if message.replaced {
                continue;
            }
            if is_own && message.packet.is_some() {
                // Noch nicht gesendet: Die Kennung ist der Ansicht nicht
                // bekannt, wohl aber der Text.
                let waiting = messages.iter_mut().find(|m| {
                    m.is_own
                        && m.event_id.is_none()
                        && m.emergency.is_none()
                        && m.body == message.text
                });
                if let Some(waiting) = waiting {
                    waiting.emergency = Some(mark(true));
                }
                continue;
            }
            let blocked = self.client.is_user_ignored(&message.sender).await;
            if blocked || vanish::expired(message.at_ms, lifetime, now_ms()) {
                continue;
            }
            let member = room
                .get_member_no_sync(&message.sender)
                .await
                .ok()
                .flatten();
            let place = messages
                .iter()
                .rposition(|m| m.timestamp_ms <= message.at_ms)
                .map_or(0, |i| i + 1);
            messages.insert(
                place,
                Message {
                    id: format!("notfall-{}", message.id),
                    kind: MessageKind::Text,
                    sender: message.sender.to_string(),
                    sender_name: member
                        .as_ref()
                        .and_then(|m| m.display_name().map(Into::into)),
                    sender_picture: member
                        .as_ref()
                        .and_then(|m| m.avatar_url().map(ToString::to_string)),
                    body: message.text.clone(),
                    timestamp_ms: message.at_ms,
                    is_own,
                    emergency: Some(mark(true)),
                    ..Message::empty()
                },
            );
        }
        messages
    }

    /// Ergaenzt die Chatliste um Neues, das der Server noch nicht kennt.
    pub(in crate::core) async fn summarize(&self, room: &Room, summary: &mut RoomSummary) {
        let book = self.book.lock().await;
        let waiting: Vec<&Stored> = book
            .messages
            .iter()
            .filter(|m| m.room_id == room.room_id() && m.way.is_some() && !m.replaced)
            .collect();
        summary.unread += waiting.iter().filter(|m| !m.read).count() as u64;
        let Some(latest) = waiting.iter().max_by_key(|m| m.at_ms) else {
            return;
        };
        if summary.last_activity_ms.is_some_and(|at| at > latest.at_ms)
            || vanish::expired(latest.at_ms, vanish::lifetime(room), now_ms())
        {
            return;
        }
        let latest = (*latest).clone();
        drop(book);
        let member = room.get_member_no_sync(&latest.sender).await.ok().flatten();
        summary.last_activity_ms = Some(latest.at_ms);
        summary.preview = Some(RoomPreview {
            kind: MessageKind::Text,
            text: latest.text,
            sender_name: member.map(|m| m.name().to_owned()),
            is_own: Some(&latest.sender) == self.own_user().as_ref(),
            send_state: SendState::Sent,
        });
    }

    pub(in crate::core) async fn mark_read(&self, room_id: &RoomId) {
        let mut book = self.book.lock().await;
        let mut changed = false;
        for message in book.messages.iter_mut().filter(|m| m.room_id == room_id) {
            changed |= !std::mem::replace(&mut message.read, true);
        }
        if changed {
            let _ = self.save(&book).await;
            drop(book);
            let _ = self.room_changes.send(());
        }
    }

    /// Legt ein Paket an und liefert das Feld, das die Fassung fuer Matrix
    /// damit verbindet. `None`, wenn der Notfall-Betrieb gerade nicht laeuft,
    /// niemand vorbereitet ist oder der Text zu lang ist.
    async fn pack(&self, room: &Room, text: &str, urgency: Urgency) -> Option<Value> {
        let text = text.trim();
        if !self.net.is_running() || text.is_empty() || text.len() > MAX_TEXT {
            return None;
        }
        let own_user = self.own_user()?;
        let mut book = self.book.lock().await;
        if !is_suitable(room) || book.ready(room.room_id(), &own_user).is_empty() {
            return None;
        }
        let id = random_bytes::<8>();
        let created = now_s();
        let letter = Letter::Message {
            urgency,
            id,
            text: text.to_owned(),
        };
        let packet = book.own.get_mut(room.room_id())?.seal(&letter, created);
        debug_assert!(packet.to_bytes().len() <= MAX_PACKET);
        let stored = Stored {
            id: hex(&id),
            room_id: room.room_id().to_owned(),
            sender: own_user,
            urgency,
            text: text.to_owned(),
            at_ms: now_ms(),
            way: None,
            read: true,
            replaced: false,
            received_by: BTreeSet::new(),
            packet: Some(packet.id()),
        };
        book.add(stored, now_ms());
        // Zuerst sichern: Mit demselben Stand der Sitzung darf nie ein zweites
        // Paket entstehen.
        self.save(&book).await.ok()?;
        drop(book);
        self.net.publish(packet);
        self.touch();
        Some(field(&hex(&id), urgency))
    }
}

fn field(id: &str, urgency: Urgency) -> Value {
    let urgency = match urgency {
        Urgency::Text => "text",
        Urgency::Alive => "alive",
        Urgency::Help => "help",
    };
    json!({ "id": id, "urgency": urgency })
}

impl Account {
    /// Stellt den Notfall-Betrieb ein. Eingeschaltet tauscht er Schluessel mit
    /// den privaten Chats aus, solange der Server da ist, und benutzt die Wege,
    /// sobald er fehlt.
    pub async fn configure_emergency(&self, config: EmergencyConfig) {
        let shared = &self.emergency.shared;
        let before = std::mem::replace(&mut *shared.config.lock().unwrap(), config.clone());
        if before == config {
            return;
        }
        if before.enabled && !config.enabled {
            *shared.online.lock().unwrap() = None;
            shared.apply();
            shared.sign_off().await;
            return;
        }
        shared.prepare.store(true, Ordering::Relaxed);
        shared.apply();
        shared.wake.notify_one();
    }

    pub async fn emergency_status(&self) -> EmergencyStatus {
        let shared = &self.emergency.shared;
        let enabled = shared.config().enabled;
        let mut rooms = Vec::new();
        if let (true, Some(own)) = (enabled, shared.own_user()) {
            let book = shared.book.lock().await;
            for room in self.client.joined_rooms() {
                if !is_suitable(&room) {
                    continue;
                }
                rooms.push(Readiness {
                    room_id: room.room_id().to_string(),
                    ready: book
                        .ready(room.room_id(), &own)
                        .iter()
                        .map(ToString::to_string)
                        .collect(),
                    people: room.active_members_count().saturating_sub(1) as u32,
                });
            }
        }
        EmergencyStatus {
            enabled,
            online: *shared.online.lock().unwrap(),
            net: shared.net.status(),
            rooms,
        }
    }

    /// Meldet sich, wenn sich am Zustand etwas geaendert hat.
    pub fn emergency_changes(&self) -> impl Stream<Item = ()> + use<> {
        let net = futures_util::stream::unfold(
            self.emergency.shared.net.changes(),
            |mut changes| async move { changes.changed().await.ok().map(|()| ((), changes)) },
        );
        futures_util::stream::select(self.emergency.shared.changes().boxed(), net.boxed())
    }

    /// Sendet ein Lebenszeichen oder einen Hilferuf, ueber den Server und, wenn
    /// der Notfall-Betrieb laeuft, ueber alle anderen Wege.
    pub async fn send_urgent(
        &self,
        room_id: &str,
        text: &str,
        urgency: Urgency,
    ) -> Result<(), CoreError> {
        let text = text.trim();
        if text.is_empty() || text.len() > MAX_TEXT {
            return Err(CoreError::EmergencyText);
        }
        let room = self.room(room_id)?;
        let packed = self.emergency.shared.pack(&room, text, urgency).await;
        let field = packed.unwrap_or_else(|| field(&hex(&random_bytes::<8>()), urgency));
        let content = json!({ "msgtype": "m.text", "body": text, FIELD: field });
        self.send_raw_message(room_id, &content).await
    }

    /// Schickt eine Textnachricht doppelt, wenn der Notfall-Betrieb laeuft.
    /// `false`: Sie muss auf dem gewoehnlichen Weg hinaus.
    pub(in crate::core) async fn send_twice(
        &self,
        room_id: &str,
        content: impl Serialize,
        text: &str,
        reply_to: Option<&str>,
    ) -> Result<bool, CoreError> {
        if ChatId::parse(room_id)?.thread.is_some() {
            return Ok(false);
        }
        let room = self.room(room_id)?;
        let Some(field) = self.emergency.shared.pack(&room, text, Urgency::Text).await else {
            return Ok(false);
        };
        let mut content = serde_json::to_value(content).map_err(CoreError::other)?;
        content[FIELD] = field;
        if let Some(event_id) = reply_to {
            content["m.relates_to"] = json!({ "m.in_reply_to": { "event_id": event_id } });
        }
        self.send_raw_message(room_id, &content).await?;
        Ok(true)
    }

    /// Das Netz, fuer Wege, die ausserhalb des Kerns laufen, und fuer Dateien.
    pub fn emergency_net(&self) -> Arc<Net> {
        self.emergency.shared.net.clone()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn their(own: &OwnKey) -> TheirKey {
        let key = SessionKey::from_base64(&own.key()).unwrap();
        TheirKey {
            room_id: "!raum:matrix.test".try_into().unwrap(),
            user: "@anna:matrix.test".try_into().unwrap(),
            device: "ANNA".into(),
            id: own.id.clone(),
            session: InboundGroupSession::new(&key, SessionConfig::version_1()).pickle(),
            seen: BTreeSet::new(),
        }
    }

    fn letter(text: &str) -> Letter {
        Letter::Message {
            urgency: Urgency::Text,
            id: [7; 8],
            text: text.to_owned(),
        }
    }

    #[test]
    fn nur_wer_den_schluessel_hat_liest_und_nur_einmal() {
        let mut own = OwnKey::new(0);
        let mut bert = Book::default();
        bert.learn(their(&own));
        let packet = own.seal(&letter("Hallo"), 1000);
        assert!(Book::default().open(&packet).is_none());
        let mut stranger = Book::default();
        stranger.learn(their(&OwnKey::new(0)));
        assert!(stranger.open(&packet).is_none());
        let (_, user, read) = bert.open(&packet).unwrap();
        assert_eq!(
            (user.as_str(), read),
            ("@anna:matrix.test", letter("Hallo"))
        );
        assert!(bert.open(&packet).is_none());
    }

    #[test]
    fn veraendertes_wird_nicht_geoeffnet() {
        let mut own = OwnKey::new(0);
        let mut bert = Book::default();
        bert.learn(their(&own));
        let packet = own.seal(&letter("Hallo"), 1000);
        for change in [
            |p: &mut Packet| p.created += 1,
            |p: &mut Packet| p.priority = Priority::Help,
            |p: &mut Packet| p.body[5] ^= 1,
        ] {
            let mut changed = packet.clone();
            change(&mut changed);
            assert!(bert.open(&changed).is_none());
        }
        // Beim Weitertragen aendert sich nur die Zahl der Stationen.
        let mut carried = packet;
        carried.hops = 1;
        assert!(bert.open(&carried).is_some());
    }

    #[test]
    fn wer_den_schluessel_spaeter_bekommt_liest_frueheres_nicht() {
        let mut own = OwnKey::new(0);
        let before = own.seal(&letter("vorher"), 1);
        let mut clara = Book::default();
        clara.learn(their(&own));
        assert!(clara.open(&before).is_none());
        assert!(clara.open(&own.seal(&letter("nachher"), 2)).is_some());
    }

    #[test]
    fn eine_kurze_nachricht_passt_in_einen_funkrahmen() {
        let mut own = OwnKey::new(0);
        let short = own.seal(&letter(&"x".repeat(100)), 1);
        assert!(short.to_bytes().len() <= 230, "{}", short.to_bytes().len());
        let long = own.seal(&letter(&"x".repeat(MAX_TEXT)), 1);
        assert!(long.to_bytes().len() <= MAX_PACKET);
    }

    #[test]
    fn unsinn_im_klartext_wird_abgelehnt() {
        assert_eq!(Letter::from_bytes(&[]), None);
        assert_eq!(Letter::from_bytes(&[0; 9]), None);
        assert_eq!(Letter::from_bytes(&[9, 0, 0, 0, 0, 0, 0, 0, 0, b'x']), None);
        assert_eq!(Letter::from_bytes(&[3; 9]), Some(Letter::Receipt([3; 8])));
        assert!(read_field(&json!({ FIELD: { "id": "../../../../etc/" } })).is_none());
        assert_eq!(
            read_field(&json!({ FIELD: field("0123456789abcdef", Urgency::Help) })),
            Some(("0123456789abcdef".to_owned(), Urgency::Help))
        );
    }
}
