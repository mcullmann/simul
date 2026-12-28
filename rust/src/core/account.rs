use std::{collections::HashMap, path::Path, sync::Arc, time::Duration};

use futures_util::{Stream, StreamExt};
use matrix_sdk::{
    attachment::{
        AttachmentInfo, BaseAudioInfo, BaseFileInfo, BaseImageInfo, BaseVideoInfo, Thumbnail,
    },
    authentication::matrix::MatrixSession,
    encryption::{recovery::RecoveryState, BackupDownloadStrategy, EncryptionSettings},
    media::{MediaFormat, MediaRequestParameters, MediaThumbnailSettings},
    notification_settings::RoomNotificationMode,
    room::{edit::EditedContent, IncludeRelations, RelationsOptions},
    ruma::{
        api::{client::receipt::create_receipt::v3::ReceiptType, error::ErrorKind},
        events::relation::RelationType,
        events::room::message::{
            AudioMessageEventContent, MessageFormat, MessageType, TextMessageEventContent,
        },
        events::Mentions,
        EventId, OwnedEventId, OwnedRoomId, UInt, UserId,
    },
    Client, ClientBuildError, Room, RoomState,
};
use matrix_sdk_ui::timeline::{
    AttachmentConfig, AttachmentSource, EventSendState, InReplyToDetails, LatestEventValue,
    LatestEventValueLocalState, MsgLikeKind, Profile, RoomExt, Timeline, TimelineBuilder,
    TimelineDetails, TimelineEventItemId, TimelineFocus, TimelineItem, TimelineItemContent,
    TimelineItemKind, TimelineReadReceiptTracking, VirtualTimelineItem,
};
use serde::{Deserialize, Serialize};
use tokio::sync::{broadcast, Mutex};

use super::{
    area, compose,
    edits::Edits,
    emergency,
    erased::{is_passing, Erased},
    film, forum, helpers, location, meeting, payment, people, photo, polls, sticker,
    thread::ChatId,
    together, unsent, vanish, Attachment, CoreError, HelperList, Hint, Location, MediaDetails,
    Meeting, Mention, Message, MessageKind, Notify, Payment, Poll, Reaction, RecoveryStatus,
    ReplyPreview, RoomPreview, RoomSummary, SendState, Session, SyncMode, Together,
};

/// So lange wartet das Loeschen auf die Auskunft, welche Bearbeitungen es gibt.
const ASK_EDITS: Duration = Duration::from_secs(5);

/// Pause vor dem zweiten Versuch, aeltere Nachrichten zu laden.
const LOAD_PAUSE: Duration = Duration::from_millis(200);

/// Was zwischen zwei Starts aufbewahrt wird. Enthaelt das Zugriffstoken und
/// gehoert deshalb in den Schluesselbund des Betriebssystems, nie in ein Log.
#[derive(Serialize, Deserialize)]
struct StoredSession {
    homeserver: String,
    session: MatrixSession,
}

/// Ein angemeldetes Konto mit lokaler, verschluesselter Datenbank.
pub struct Account {
    pub(super) client: Client,
    homeserver: String,
    timelines: Mutex<HashMap<ChatId, Arc<Timeline>>>,
    pub(super) sync: super::sync::Syncer,
    hints: broadcast::Sender<Hint>,
    pub(super) calls: Mutex<HashMap<OwnedRoomId, super::call::ActiveCall>>,
    pub(super) call_keys: super::call::CallInbox,
    pub(super) call_signals: super::call_signals::CallSignals,
    pub(super) notification_settings:
        tokio::sync::OnceCell<matrix_sdk::notification_settings::NotificationSettings>,
    /// Eigene Aenderungen an Chats, von denen der Abgleich nichts meldet.
    pub(super) room_changes: broadcast::Sender<()>,
    pub(super) devices: super::devices::DeviceInbox,
    pub(super) directory: super::community::Directory,
    pub(super) ledgers: Mutex<HashMap<OwnedRoomId, super::payment::LedgerCache>>,
    /// Haelt Lesen und Schreiben der vorgemerkten Texte zusammen.
    pub(super) scheduled: Mutex<()>,
    /// Wo als Naechstes eine Nachricht verschwindet.
    pub(super) vanishing: vanish::Dues,
    pub(super) abouts: Arc<area::Abouts>,
    pub(super) signals: area::SignalInbox,
    pub(super) doors: super::door::Doors,
    pub(super) table: together::Table,
    pub(super) emergency: emergency::Emergency,
    pub(super) edits: Arc<Edits>,
    erased: Erased,
}

impl Account {
    /// Meldet sich mit Benutzername und Passwort an.
    ///
    /// `homeserver` ist eine Adresse (`https://matrix.example.org`) oder ein
    /// Servername (`example.org`). `data_dir` nimmt die lokale Datenbank auf,
    /// die mit `store_passphrase` verschluesselt wird.
    ///
    /// Liefert das Konto und die Sitzung als Text zum Aufbewahren im
    /// Schluesselbund. Das Passwort wird nicht gespeichert und nie protokolliert.
    pub async fn login(
        homeserver: &str,
        username: &str,
        password: &str,
        data_dir: &Path,
        store_passphrase: &str,
    ) -> Result<(Self, String), CoreError> {
        let client = build_client(homeserver, data_dir, store_passphrase, true).await?;
        client
            .matrix_auth()
            .login_username(username, password)
            .initial_device_display_name("Simul")
            .send()
            .await
            .map_err(map_login_error)?;

        let session = client
            .matrix_auth()
            .session()
            .ok_or(CoreError::InvalidSession)?;
        let homeserver = client.homeserver().to_string();
        let stored = StoredSession {
            homeserver: homeserver.clone(),
            session,
        };
        let session_json = serde_json::to_string(&stored).map_err(CoreError::other)?;

        Ok((Self::new(client, homeserver, data_dir).await, session_json))
    }

    /// Stellt eine frueher gespeicherte Sitzung ohne Netzwerkzugriff wieder her.
    pub async fn restore(
        session_json: &str,
        data_dir: &Path,
        store_passphrase: &str,
    ) -> Result<Self, CoreError> {
        let stored: StoredSession =
            serde_json::from_str(session_json).map_err(|_| CoreError::InvalidSession)?;
        let client = build_client(&stored.homeserver, data_dir, store_passphrase, false).await?;
        client
            .restore_session(stored.session)
            .await
            .map_err(|_| CoreError::InvalidSession)?;
        Ok(Self::new(client, stored.homeserver, data_dir).await)
    }

    async fn new(client: Client, homeserver: String, data_dir: &Path) -> Self {
        let (hints, _) = broadcast::channel(64);
        let room_changes = broadcast::channel(8).0;
        let emergency = emergency::Emergency::start(
            &client,
            data_dir,
            hints.clone(),
            broadcast::Sender::clone(&room_changes),
        )
        .await;
        let sender = hints.clone();
        let packets = emergency.shared();
        client
            .register_notification_handler(move |notification, room, _| {
                let sender = sender.clone();
                let packets = packets.clone();
                async move {
                    if packets.has_announced(&notification).await {
                        return;
                    }
                    if let Some(hint) = to_hint(notification, &room).await {
                        // Ohne Zuhoerer geht der Hinweis verloren; das ist gewollt.
                        let _ = sender.send(hint);
                    }
                }
            })
            .await;
        let call_keys = super::call::CallInbox::start(&client);
        let call_signals = super::call_signals::CallSignals::start(&client);
        let devices = super::devices::DeviceInbox::start(&client);
        let signals = area::SignalInbox::start(&client);
        let doors = super::door::Doors::start(&client);
        let erased = Erased::start(&client).await;
        let sync = super::sync::Syncer::new(client.clone(), erased.shared());
        let table = together::Table::start(&client, hints.clone());
        Self {
            signals,
            doors,
            table,
            abouts: Default::default(),
            edits: Default::default(),
            erased,
            call_keys,
            call_signals,
            notification_settings: Default::default(),
            room_changes,
            emergency,
            devices,
            sync,
            client,
            homeserver,
            timelines: Mutex::new(HashMap::new()),
            hints,
            calls: Mutex::new(HashMap::new()),
            directory: Default::default(),
            ledgers: Default::default(),
            scheduled: Mutex::default(),
            vanishing: vanish::Dues::default(),
        }
    }

    /// Hinweise auf neue Nachrichten, die laut Push-Regeln des Kontos
    /// gemeldet werden sollen. Der Text steht nur im Speicher, nie im Log.
    pub fn notifications(&self) -> impl Stream<Item = Hint> + use<> {
        use tokio::sync::broadcast::error::RecvError;
        futures_util::stream::unfold(self.hints.subscribe(), |mut receiver| async move {
            loop {
                match receiver.recv().await {
                    Ok(hint) => return Some((hint, receiver)),
                    Err(RecvError::Lagged(_)) => continue,
                    Err(RecvError::Closed) => return None,
                }
            }
        })
    }

    pub fn session(&self) -> Session {
        Session {
            user_id: self
                .client
                .user_id()
                .map(ToString::to_string)
                .unwrap_or_default(),
            device_id: self
                .client
                .device_id()
                .map(ToString::to_string)
                .unwrap_or_default(),
            homeserver: self.homeserver.clone(),
        }
    }

    /// Startet den Abgleich mit dem Server im Hintergrund: ueber Sliding Sync,
    /// wo der Server es kann, sonst auf dem bisherigen Weg. Bei Netzfehlern
    /// wird von selbst neu verbunden.
    pub fn start_sync(&self) {
        self.sync.start(None);
    }

    /// Welcher Abgleich laeuft. `None`, solange das noch nicht feststeht.
    pub fn sync_mode(&self) -> Option<SyncMode> {
        self.sync.mode()
    }

    /// Wie bei einem Server ohne Sliding Sync. Nur fuer Tests.
    #[doc(hidden)]
    pub fn start_classic_sync_for_test(&self) {
        self.sync.start(Some(SyncMode::Classic));
    }

    /// Beendet den Abgleich und schliesst offene Chat-Ansichten.
    pub async fn stop(&self) {
        self.sync.stop().await;
        for (_, call) in self.calls.lock().await.drain() {
            call.abort();
        }
        self.call_keys.stop();
        self.devices.stop();
        self.doors.stop();
        self.erased.stop();
        self.signals.stop();
        self.emergency.stop();
        self.timelines.lock().await.clear();
    }

    /// Meldet das Geraet beim Server ab. Die lokale Datenbank loescht der Aufrufer.
    pub async fn logout(&self) -> Result<(), CoreError> {
        self.stop().await;
        self.client.logout().await.map_err(CoreError::other)
    }

    /// Wie es um die Verbindung zum Server steht, und jede Aenderung daran.
    pub fn connection(&self) -> tokio::sync::watch::Receiver<super::Connection> {
        self.sync.connection()
    }

    /// Versucht noch einmal, eine Nachricht zu senden, die nicht hinausging.
    /// `id` ist die Kennung aus dem Verlauf.
    pub async fn resend(&self, room_id: &str, id: &str) -> Result<(), CoreError> {
        let handle = self.unsent(room_id, id).await?;
        // Nach einem Netzfehler steht die ganze Warteschlange.
        self.erased.shared().settle().await;
        handle.unwedge().await.map_err(CoreError::other)
    }

    /// Verwirft eine eigene Nachricht, die noch nicht hinausging.
    pub async fn discard(&self, room_id: &str, id: &str) -> Result<(), CoreError> {
        let handle = self.unsent(room_id, id).await?;
        handle.abort().await.map_err(CoreError::other)?;
        Ok(())
    }

    async fn unsent(
        &self,
        room_id: &str,
        id: &str,
    ) -> Result<matrix_sdk::send_queue::SendHandle, CoreError> {
        let items = self.timeline(room_id).await?.items().await;
        items
            .iter()
            .find(|item| item.unique_id().0 == id)
            .and_then(|item| item.as_event()?.local_echo_send_handle())
            .ok_or(CoreError::MessageNotFound)
    }

    /// Meldet sich, sobald sich an irgendeinem Raum etwas geaendert hat.
    pub fn room_updates(&self) -> impl Stream<Item = ()> + use<> {
        use tokio::sync::broadcast::error::RecvError;
        // Die Vorschau der letzten Nachricht entsteht erst nach dem Abgleich,
        // zum Beispiel wenn der Schluessel nachkommt. Davon erzaehlt nur der
        // zweite Kanal.
        let receivers = (
            self.client.subscribe_to_all_room_updates(),
            self.client.room_info_notable_update_receiver(),
            self.room_changes.subscribe(),
        );
        futures_util::stream::unfold(receivers, |(mut rooms, mut infos, mut own)| async move {
            let open = tokio::select! {
                update = rooms.recv() => !matches!(update, Err(RecvError::Closed)),
                update = infos.recv() => !matches!(update, Err(RecvError::Closed)),
                update = own.recv() => !matches!(update, Err(RecvError::Closed)),
            };
            open.then_some(((), (rooms, infos, own)))
        })
    }

    /// Die Chatliste: betretene Raeume und offene Einladungen, neueste zuerst.
    pub async fn rooms(&self) -> Vec<RoomSummary> {
        let mode = self.sync_mode();
        let settings = self.notification_settings().await;
        // Mehrere Raeume zugleich: Die Vorschau liest aus der Datenbank.
        let mut rooms: Vec<_> = futures_util::stream::iter(self.client.rooms())
            .filter_map(|room| async move {
                let is_invite = match room.state() {
                    RoomState::Joined => false,
                    RoomState::Invited => true,
                    _ => return None,
                };
                // Eben angelegt und noch nicht abgeglichen: Erst das erste
                // Ereignis sagt, ob der Raum privat ist oder einem Bereich gehoert.
                if !is_invite && room.creators().is_none() {
                    return None;
                }
                let known = !area::is_area(&room) || area::area_of(&room).is_some();
                (known && !room.is_space()).then_some((room, is_invite))
            })
            .map(|(room, is_invite)| async move {
                if !is_invite {
                    self.sync.watch_latest_message(room.room_id()).await;
                } else if people::blocked_invite(&room).await {
                    return None;
                }
                let mut summary = summarize(&room, is_invite, mode).await;
                self.describe_area(&room, &mut summary).await;
                self.emergency.shared().summarize(&room, &mut summary).await;
                let mode = settings
                    .get_user_defined_room_notification_mode(room.room_id())
                    .await;
                summary.notify = match mode {
                    Some(RoomNotificationMode::Mute) => Notify::Nothing,
                    Some(RoomNotificationMode::MentionsAndKeywordsOnly) => Notify::Mentions,
                    _ => Notify::All,
                };
                Some(summary)
            })
            .buffer_unordered(16)
            .filter_map(std::future::ready)
            .collect()
            .await;
        rooms.sort_by(|a, b| {
            b.is_invite
                .cmp(&a.is_invite)
                .then(b.favourite.cmp(&a.favourite))
                .then(b.last_activity_ms.cmp(&a.last_activity_ms))
                .then(a.name.cmp(&b.name))
        });
        rooms
    }

    /// Startet einen verschluesselten Direktchat oder liefert den vorhandenen.
    pub async fn start_direct_chat(&self, user_id: &str) -> Result<String, CoreError> {
        let user_id = UserId::parse(user_id.trim()).map_err(|_| CoreError::InvalidUserId)?;
        if let Some(room) = self.client.get_dm_room(&user_id) {
            return Ok(room.room_id().to_string());
        }
        let room = self
            .client
            .create_dm(&user_id)
            .await
            .map_err(CoreError::other)?;
        Ok(room.room_id().to_string())
    }

    /// Nimmt eine Einladung an.
    pub async fn join(&self, room_id: &str) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let was_direct =
            room.state() == RoomState::Invited && room.is_direct().await.unwrap_or(false);
        room.join().await.map_err(CoreError::other)?;
        // Das SDK traegt den Direktchat nur ein, wenn es vom Beitritt nicht
        // schon ueber den Abgleich erfahren hat. Sonst bliebe er eine Gruppe.
        if was_direct && room.direct_targets().is_empty() {
            // Beigetreten ist man trotzdem, wenn das misslingt.
            let _ = room.set_is_direct(true).await;
        }
        Ok(())
    }

    /// Lehnt eine Einladung ab oder verlaesst einen Raum.
    pub async fn leave(&self, room_id: &str) -> Result<(), CoreError> {
        self.room(room_id)?.leave().await.map_err(CoreError::other)
    }

    pub async fn joined_member_count(&self, room_id: &str) -> Option<u64> {
        Some(self.room(room_id).ok()?.joined_members_count())
    }

    /// Der aktuell geladene Verlauf eines Chats, aelteste Nachricht zuerst.
    pub async fn messages(&self, room_id: &str) -> Result<Vec<Message>, CoreError> {
        let timeline = self.timeline(room_id).await?;
        let messages = Snapshot::of(timeline.room(), &self.edits)
            .await
            .messages(&timeline.items().await)
            .await;
        Ok(self.with_packets(room_id, timeline.room(), messages).await)
    }

    /// Unterhaltungen bleiben, wie sie sind: Pakete gehoeren in den Chat.
    async fn with_packets(
        &self,
        room_id: &str,
        room: &Room,
        messages: Vec<Message>,
    ) -> Vec<Message> {
        if room_id != room.room_id().as_str() {
            return messages;
        }
        self.emergency.shared().merge(room, messages).await
    }

    /// Der Verlauf eines Chats und danach jede neue Fassung, sobald sich etwas aendert.
    pub async fn subscribe_messages(
        &self,
        room_id: &str,
    ) -> Result<(Vec<Message>, impl Stream<Item = Vec<Message>> + use<>), CoreError> {
        let timeline = self.timeline(room_id).await?;
        let (items, updates) = timeline.subscribe().await;
        let room = timeline.room().clone();
        let mut snapshot = Snapshot::of(&room, &self.edits).await;
        let initial = snapshot.messages(&items).await;
        let initial = self.with_packets(room_id, &room, initial).await;
        // Nur im Chat selbst, nicht in Unterhaltungen.
        let packets = (room_id == room.room_id().as_str()).then(|| self.emergency.shared());
        let packet_changes = match &packets {
            Some(packets) => packets.changes().boxed(),
            None => futures_util::stream::pending().boxed(),
        };
        // Wer jemanden blockiert, sieht die Wirkung sofort.
        let blocked = self
            .client
            .subscribe_to_ignore_user_list_changes()
            .map(|_| ());
        let mut before = vanish::lifetime(&room);
        let lifetime = room.subscribe_info().filter_map(move |info| {
            let now = info.retention().and_then(vanish::lifetime_of);
            let changed = std::mem::replace(&mut before, now) != now;
            std::future::ready(changed.then_some(()))
        });
        let changes = futures_util::stream::select_all([
            updates.map(|_| ()).boxed(),
            blocked.boxed(),
            lifetime.boxed(),
            packet_changes,
        ]);
        let next = next_expiry(&initial, &room);
        let stream = futures_util::stream::unfold(
            (changes, timeline, room, next, packets, snapshot),
            |(mut changes, timeline, room, next, packets, mut snapshot)| async move {
                let expiry = async {
                    match next {
                        Some(wait) => tokio::time::sleep(wait).await,
                        None => std::future::pending().await,
                    }
                };
                tokio::select! {
                    change = changes.next() => change?,
                    () = expiry => {}
                }
                let mut messages = snapshot.messages(&timeline.items().await).await;
                if let Some(packets) = &packets {
                    messages = packets.merge(&room, messages).await;
                }
                let next = next_expiry(&messages, &room);
                Some((messages, (changes, timeline, room, next, packets, snapshot)))
            },
        );
        Ok((initial, stream))
    }

    /// Laedt aeltere Nachrichten nach. Liefert `true`, wenn der Anfang erreicht ist.
    pub async fn load_older(&self, room_id: &str) -> Result<bool, CoreError> {
        let timeline = self.timeline(room_id).await?;
        if let Ok(at_start) = timeline.paginate_backwards(30).await {
            return Ok(at_start);
        }
        // Kommt genau jetzt etwas Neues an, ordnet das SDK seine Ablage um und
        // findet die Stelle nicht mehr. Kurz danach klappt es.
        tokio::time::sleep(LOAD_PAUSE).await;
        timeline
            .paginate_backwards(30)
            .await
            .map_err(CoreError::other)
    }

    /// Sendet eine Textnachricht. Sie erscheint sofort im Verlauf und wird bei
    /// fehlender Verbindung von der Sende-Warteschlange des SDK nachgeliefert.
    pub async fn send_text(
        &self,
        room_id: &str,
        text: &str,
        mentions: &[Mention],
    ) -> Result<(), CoreError> {
        let content = compose::content(text, mentions).with_relation(None);
        if self.send_twice(room_id, &content, text, None).await? {
            return Ok(());
        }
        self.timeline(room_id)
            .await?
            .send(content.into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Antwortet auf eine Nachricht.
    pub async fn send_reply(
        &self,
        room_id: &str,
        event_id: &str,
        text: &str,
        mentions: &[Mention],
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let content = compose::content(text, mentions);
        let plain = content.clone().with_relation(None);
        if self
            .send_twice(room_id, &plain, text, Some(event_id.as_str()))
            .await?
        {
            return Ok(());
        }
        self.timeline(room_id)
            .await?
            .send_reply(content, event_id)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Ersetzt den Text einer eigenen Nachricht.
    pub async fn edit_text(
        &self,
        room_id: &str,
        event_id: &str,
        text: &str,
        mentions: &[Mention],
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let content = compose::content(text, mentions);
        self.timeline(room_id)
            .await?
            .edit(
                &TimelineEventItemId::EventId(event_id),
                EditedContent::RoomMessage(content),
            )
            .await
            .map_err(CoreError::other)
    }

    /// Loescht eine Nachricht fuer alle, samt ihren Bearbeitungen. Die sind auf
    /// dem Server eigene Ereignisse und blieben sonst lesbar.
    pub async fn delete_message(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let timeline = self.timeline(room_id).await?;
        let id = match EventId::parse(event_id) {
            Ok(id) => TimelineEventItemId::EventId(id),
            Err(_) => own_item(&timeline, event_id)
                .await
                .ok_or(CoreError::MessageNotFound)?,
        };
        if let TimelineEventItemId::EventId(event_id) = &id {
            let room = timeline.room();
            // Zuerst sie: Ist die Nachricht weg, liesse sich nichts wiederholen.
            // Ein stummer Server hielte das Loeschen sonst minutenlang auf.
            let answer = tokio::time::timeout(ASK_EDITS, edits_of(room, event_id)).await;
            let edits = match answer {
                Ok(Ok(edits)) => edits,
                Ok(Err(e)) if !is_passing(&e) => return Err(CoreError::other(e)),
                // Bekannte Bearbeitungen liessen sich erst spaeter loeschen.
                // Dann lieber ehrlich ein Fehler.
                failed if self.is_edited(&timeline, event_id).await => {
                    return Err(match failed {
                        Ok(Err(e)) => CoreError::other(e),
                        _ => CoreError::other("Der Server antwortet nicht"),
                    });
                }
                _ => {
                    let entry = (room.room_id().to_owned(), event_id.clone());
                    self.erased.remember(entry).await?;
                    Vec::new()
                }
            };
            for edit in edits {
                room.redact(&edit, None, None)
                    .await
                    .map_err(CoreError::other)?;
            }
        }
        timeline.redact(&id, None).await.map_err(CoreError::other)
    }

    async fn is_edited(&self, timeline: &Timeline, event_id: &OwnedEventId) -> bool {
        self.edits.of(event_id).is_some()
            || timeline
                .item_by_event_id(event_id)
                .await
                .is_some_and(|item| {
                    let content = item.content().as_message();
                    item.latest_edit_json().is_some() || content.is_some_and(|m| m.is_edited())
                })
    }

    /// Heftet eine Nachricht fuer alle an oder loest sie wieder.
    pub async fn set_pinned(
        &self,
        room_id: &str,
        event_id: &str,
        pinned: bool,
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let room = self.room(room_id)?;
        let done = if pinned {
            room.pin_event(&event_id).await
        } else {
            room.unpin_event(&event_id).await
        };
        done.map_err(|e| match e.client_api_error_kind() {
            Some(ErrorKind::Forbidden) => CoreError::PinForbidden,
            _ => CoreError::other(e),
        })?;
        Ok(())
    }

    /// Die angehefteten Nachrichten, aelteste zuerst.
    pub async fn pinned_messages(&self, room_id: &str) -> Result<Vec<Message>, CoreError> {
        let timeline = TimelineBuilder::new(&self.room(room_id)?)
            .with_focus(TimelineFocus::PinnedEvents)
            .build()
            .await
            .map_err(CoreError::other)?;
        let items = timeline.items().await;
        let mut messages = to_messages(&items, timeline.room(), &self.edits, None);
        messages.retain(|m| m.kind != MessageKind::DayDivider);
        Ok(messages)
    }

    /// Sagt den anderen, ob man gerade schreibt. Der Server vergisst es nach
    /// kurzer Zeit von selbst.
    pub async fn set_typing(&self, room_id: &str, typing: bool) -> Result<(), CoreError> {
        self.room(room_id)?
            .typing_notice(typing)
            .await
            .map_err(CoreError::other)
    }

    /// Matrix-IDs derer, die gerade schreiben, bei jeder Aenderung.
    pub fn typing(
        &self,
        room_id: &str,
    ) -> Result<impl Stream<Item = Vec<String>> + use<>, CoreError> {
        let (guard, receiver) = self.room(room_id)?.subscribe_to_typing_notifications();
        Ok(futures_util::stream::unfold(
            (guard, receiver),
            |(guard, mut receiver)| async move {
                loop {
                    match receiver.recv().await {
                        Ok(users) => {
                            let users = users.iter().map(ToString::to_string).collect();
                            return Some((users, (guard, receiver)));
                        }
                        // Etwas verpasst: Der naechste Stand zaehlt.
                        Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {}
                        Err(tokio::sync::broadcast::error::RecvError::Closed) => return None,
                    }
                }
            },
        ))
    }

    /// Setzt eine Reaktion oder nimmt die eigene zurueck.
    pub async fn toggle_reaction(
        &self,
        room_id: &str,
        event_id: &str,
        key: &str,
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        self.timeline(room_id)
            .await?
            .toggle_reaction(&TimelineEventItemId::EventId(event_id), key)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Sendet eine Datei. Bilder erscheinen beim Empfaenger als Bild, alles
    /// andere als Datei zum Herunterladen. In verschluesselten Raeumen wird
    /// die Datei vor dem Hochladen verschluesselt.
    ///
    /// `image_size` ist Breite und Hoehe in Pixeln, falls bekannt.
    pub async fn send_file(
        &self,
        room_id: &str,
        path: &Path,
        caption: Option<&str>,
        image_size: Option<(u32, u32)>,
        reply_to: Option<&str>,
    ) -> Result<(), CoreError> {
        let details = MediaDetails {
            size: image_size,
            ..Default::default()
        };
        self.send_media(room_id, path, caption, details, reply_to)
            .await
    }

    /// Wie `send_file`, mit allem, was ueber ein Bild oder Video bekannt ist.
    pub async fn send_media(
        &self,
        room_id: &str,
        path: &Path,
        caption: Option<&str>,
        details: MediaDetails,
        reply_to: Option<&str>,
    ) -> Result<(), CoreError> {
        let in_reply_to = reply_to
            .map(EventId::parse)
            .transpose()
            .map_err(|_| CoreError::MessageNotFound)?;
        let size = tokio::fs::metadata(path)
            .await
            .ok()
            .filter(|m| m.is_file())
            .ok_or(CoreError::FileNotReadable)?
            .len();
        let mime = mime_of(path);
        let size = UInt::new(size);
        let width = details.size.map(|(w, _)| UInt::from(w));
        let height = details.size.map(|(_, h)| UInt::from(h));
        let info = match mime.type_() {
            mime_guess::mime::IMAGE => AttachmentInfo::Image(BaseImageInfo {
                width,
                height,
                size,
                ..Default::default()
            }),
            mime_guess::mime::VIDEO => AttachmentInfo::Video(BaseVideoInfo {
                width,
                height,
                size,
                duration: details.duration_ms.map(Duration::from_millis),
                ..Default::default()
            }),
            _ => AttachmentInfo::File(BaseFileInfo { size }),
        };
        let thumbnail = details.preview.map(|p| Thumbnail {
            size: UInt::new_saturating(p.jpeg.len() as u64),
            data: p.jpeg,
            content_type: mime_guess::mime::IMAGE_JPEG,
            width: p.width.into(),
            height: p.height.into(),
        });
        let caption = caption
            .map(str::trim)
            .filter(|c| !c.is_empty())
            .map(TextMessageEventContent::plain);
        let config = AttachmentConfig {
            info: Some(info),
            thumbnail,
            caption,
            in_reply_to,
            ..Default::default()
        };
        let mut source = AttachmentSource::File(path.to_owned());
        let kind = mime.type_();
        if (kind == mime_guess::mime::IMAGE || kind == mime_guess::mime::VIDEO)
            && area::is_area(&*self.room(room_id)?)
        {
            // Fremde erfahren nicht, wo eine Aufnahme entstanden ist. Was sich
            // nicht bereinigen laesst, geht hier lieber gar nicht hinaus.
            let mut bytes = tokio::fs::read(path)
                .await
                .map_err(|_| CoreError::FileNotReadable)?;
            if kind == mime_guess::mime::VIDEO {
                if film::has_boxes(&bytes) {
                    film::clean(&mut bytes).ok_or(CoreError::VideoNotReadable)?;
                }
            } else if !bytes.starts_with(b"GIF8") {
                bytes = photo::cleaned(&bytes).ok_or(CoreError::ImageNotReadable)?.1;
            }
            let filename = path.file_name().unwrap_or_default().to_string_lossy();
            source = AttachmentSource::Data {
                bytes,
                filename: filename.into_owned(),
            };
        }
        self.timeline(room_id)
            .await?
            .send_attachment(source, mime, config)
            .use_send_queue()
            .await
            .map_err(CoreError::other)
    }

    /// Sendet eine Aufnahme als Sprachnachricht. Die Datei wird dabei ganz
    /// gelesen, danach darf der Aufrufer sie loeschen.
    pub async fn send_voice(
        &self,
        room_id: &str,
        path: &Path,
        duration_ms: u64,
        waveform: &[u8],
        reply_to: Option<&str>,
    ) -> Result<(), CoreError> {
        let in_reply_to = reply_to
            .map(EventId::parse)
            .transpose()
            .map_err(|_| CoreError::MessageNotFound)?;
        let bytes = tokio::fs::read(path)
            .await
            .map_err(|_| CoreError::FileNotReadable)?;
        let extension = path.extension().and_then(|e| e.to_str()).unwrap_or("ogg");
        // `mime_guess` nennt fuer m4a einen Typ, den andere Clients nicht kennen.
        let mime = match extension {
            "m4a" => "audio/mp4".parse().map_err(CoreError::other)?,
            _ => mime_guess::from_ext(extension).first_or_octet_stream(),
        };
        let info = AttachmentInfo::Voice(BaseAudioInfo {
            duration: Some(Duration::from_millis(duration_ms)),
            size: UInt::new(bytes.len() as u64),
            waveform: Some(
                waveform
                    .iter()
                    .map(|v| f32::from(*v.min(&100)) / 100.0)
                    .collect(),
            ),
        });
        let source = AttachmentSource::Data {
            bytes,
            filename: format!("Sprachnachricht.{extension}"),
        };
        let config = AttachmentConfig {
            info: Some(info),
            in_reply_to,
            ..Default::default()
        };
        self.timeline(room_id)
            .await?
            .send_attachment(source, mime, config)
            .use_send_queue()
            .await
            .map_err(CoreError::other)
    }

    /// Laedt einen Anhang und entschluesselt ihn. Mit `preview` kommt das
    /// Vorschaubild, falls die Nachricht eines hat, sonst der Anhang selbst.
    /// Nur Videos werden dafuer nicht geladen, sie zeigen kein Bild.
    /// Geladene Daten bleiben im verschluesselten lokalen Zwischenspeicher.
    pub async fn attachment_bytes(
        &self,
        room_id: &str,
        event_id: &str,
        preview: bool,
    ) -> Result<Vec<u8>, CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let item = self
            .timeline(room_id)
            .await?
            .item_by_event_id(&event_id)
            .await
            .ok_or(CoreError::MessageNotFound)?;
        let TimelineItemContent::MsgLike(content) = item.content() else {
            return Err(CoreError::MessageNotFound);
        };
        let media = self.client.media();
        let message = match &content.kind {
            MsgLikeKind::Message(message) => message,
            MsgLikeKind::Sticker(s) => {
                let request = MediaRequestParameters {
                    source: sticker::source(s.content()),
                    format: MediaFormat::File,
                };
                return media
                    .get_media_content(&request, true)
                    .await
                    .map_err(CoreError::other);
            }
            _ => return Err(CoreError::MessageNotFound),
        };
        macro_rules! load {
            ($content:expr) => {{
                let thumbnail = if preview {
                    let settings =
                        MediaThumbnailSettings::new(UInt::from(800u32), UInt::from(800u32));
                    media
                        .get_thumbnail($content, settings, true)
                        .await
                        .ok()
                        .flatten()
                } else {
                    None
                };
                match thumbnail {
                    Some(bytes) => Some(bytes),
                    None => media
                        .get_file($content, true)
                        .await
                        .map_err(CoreError::other)?,
                }
            }};
        }
        let bytes = match message.msgtype() {
            MessageType::Video(c)
                if preview && c.info.as_ref().is_none_or(|i| i.thumbnail_source.is_none()) =>
            {
                return Err(CoreError::NoPreview);
            }
            MessageType::Image(c) => load!(c),
            MessageType::File(c) => load!(c),
            MessageType::Video(c) => load!(c),
            MessageType::Audio(c) => load!(c),
            _ => None,
        };
        bytes.ok_or(CoreError::MessageNotFound)
    }

    /// Speichert einen Anhang entschluesselt unter `target`.
    pub async fn save_attachment(
        &self,
        room_id: &str,
        event_id: &str,
        target: &Path,
    ) -> Result<(), CoreError> {
        let bytes = self.attachment_bytes(room_id, event_id, false).await?;
        tokio::fs::write(target, bytes)
            .await
            .map_err(|_| CoreError::FileNotWritable)
    }

    /// Markiert den Chat bis zur neuesten Nachricht als gelesen. Mit `tell`
    /// sehen das auch die anderen, sonst nur die eigenen Geraete.
    pub async fn mark_read(&self, room_id: &str, tell: bool) -> Result<(), CoreError> {
        let kind = if tell {
            ReceiptType::Read
        } else {
            ReceiptType::ReadPrivate
        };
        // Antworten aus Unterhaltungen stehen auch im Chat. Wer dort bis zum
        // Ende gelesen hat, hat sie gesehen, und umgekehrt.
        let room = self.room(room_id)?;
        self.emergency.shared().mark_read(room.room_id()).await;
        self.timeline(room.room_id().as_str())
            .await?
            .mark_as_read(kind)
            .await
            .map_err(CoreError::other)?;
        // Die eigene Vormerkung bliebe sonst stehen, wenn es nichts Neues gab.
        room.set_unread_flag(false).await.map_err(CoreError::other)
    }

    pub fn recovery_status(&self) -> RecoveryStatus {
        match self.client.encryption().recovery().state() {
            RecoveryState::Unknown => RecoveryStatus::Unknown,
            RecoveryState::Enabled => RecoveryStatus::Complete,
            RecoveryState::Incomplete => RecoveryStatus::NeedsKey,
            RecoveryState::Disabled => RecoveryStatus::NotSetUp,
        }
    }

    /// Richtet die Schluessel-Sicherung fuer das Konto ein und liefert den
    /// Sicherheitsschluessel. Er wird nur dieses eine Mal ausgegeben und
    /// nicht gespeichert.
    pub async fn enable_recovery(&self) -> Result<String, CoreError> {
        use matrix_sdk::encryption::recovery::RecoveryError;
        let encryption = self.client.encryption();
        encryption.wait_for_e2ee_initialization_tasks().await;
        // Ohne die Identitaet des Kontos kaeme eine Sicherung heraus, die
        // keinem anderen Geraet hilft.
        let status = encryption.cross_signing_status().await;
        if !status.is_some_and(|s| s.is_complete()) {
            return Err(CoreError::SetUpElsewhere);
        }
        encryption
            .recovery()
            .enable()
            .wait_for_backups_to_upload()
            .await
            .map_err(|e| match e {
                RecoveryError::BackupExistsOnServer => CoreError::SetUpElsewhere,
                other => CoreError::other(other),
            })
    }

    /// Holt mit dem Sicherheitsschluessel des Kontos die Schluessel auf dieses
    /// Geraet. Danach sind aeltere verschluesselte Nachrichten lesbar und das
    /// Geraet gilt als verifiziert. Der Schluessel wird nicht gespeichert.
    pub async fn recover(&self, recovery_key: &str) -> Result<(), CoreError> {
        self.client
            .encryption()
            .recovery()
            .recover(recovery_key.trim())
            .await
            .map_err(|_| CoreError::InvalidRecoveryKey)
    }

    /// Ein einzelner Abgleich. Nur fuer Tests: `true`, wenn er gelingt.
    #[doc(hidden)]
    pub async fn sync_once_for_test(&self) -> bool {
        self.client
            .sync_once(super::sync::classic_settings())
            .await
            .is_ok()
    }

    /// Der Raum zu einem Chat, bei einer Unterhaltung der, in dem sie steht.
    pub(super) fn room(&self, room_id: &str) -> Result<Room, CoreError> {
        let chat = ChatId::parse(room_id)?;
        self.client
            .get_room(&chat.room)
            .ok_or(CoreError::RoomNotFound)
    }

    pub(super) async fn timeline(&self, room_id: &str) -> Result<Arc<Timeline>, CoreError> {
        let room = self.room(room_id)?;
        let chat = ChatId::parse(room_id)?;
        let mut timelines = self.timelines.lock().await;
        if let Some(timeline) = timelines.get(&chat) {
            return Ok(timeline.clone());
        }
        let builder = TimelineBuilder::new(&room)
            .track_read_marker_and_receipts(TimelineReadReceiptTracking::MessageLikeEvents);
        let builder = match &chat.thread {
            Some(thread) => builder.with_focus(TimelineFocus::Thread {
                thread_id: thread.clone(),
            }),
            None => builder,
        };
        self.edits.load(&room).await;
        let timeline = Arc::new(builder.build().await.map_err(CoreError::other)?);
        timelines.insert(chat, timeline.clone());
        drop(timelines);
        self.sync.open_room(room.room_id()).await;
        Ok(timeline)
    }
}

async fn build_client(
    homeserver: &str,
    data_dir: &Path,
    store_passphrase: &str,
    discover: bool,
) -> Result<Client, CoreError> {
    let homeserver = homeserver.trim();
    if homeserver.is_empty() || homeserver.contains(char::is_whitespace) {
        return Err(CoreError::InvalidHomeserver);
    }
    // Eine vollstaendige Adresse gilt woertlich. Nur ein blosser Servername
    // (`example.org`) wird ueber .well-known aufgeloest.
    let is_url = homeserver.starts_with("http://") || homeserver.starts_with("https://");
    let builder = if discover && !is_url {
        Client::builder().server_name_or_homeserver_url(homeserver)
    } else {
        Client::builder().homeserver_url(homeserver)
    };
    builder
        .sqlite_store(data_dir, Some(store_passphrase))
        .with_encryption_settings(EncryptionSettings {
            // Ein neues Konto bekommt bei der ersten Anmeldung seine
            // Cross-Signing-Identitaet. Besteht schon eine, bleibt sie unberuehrt.
            // Eine Schluessel-Sicherung legt der Client nie von sich aus an.
            auto_enable_cross_signing: true,
            auto_enable_backups: false,
            backup_download_strategy: BackupDownloadStrategy::AfterDecryptionFailure,
        })
        .build()
        .await
        .map_err(|e| match e {
            ClientBuildError::Url(_) => CoreError::InvalidHomeserver,
            ClientBuildError::Http(_) | ClientBuildError::AutoDiscovery(_) => {
                CoreError::HomeserverUnreachable
            }
            ClientBuildError::SqliteStore(_) => CoreError::Store,
            other => CoreError::other(other),
        })
}

fn map_login_error(error: matrix_sdk::Error) -> CoreError {
    if let Some(ErrorKind::Forbidden) = error.client_api_error_kind() {
        return CoreError::InvalidCredentials;
    }
    if let Some(ErrorKind::Unrecognized) = error.client_api_error_kind() {
        return CoreError::PasswordLoginUnsupported;
    }
    match CoreError::other(&error) {
        CoreError::Offline => CoreError::HomeserverUnreachable,
        CoreError::Other(_) if matches!(error, matrix_sdk::Error::Http(_)) => {
            CoreError::HomeserverUnreachable
        }
        other => other,
    }
}

async fn to_hint(notification: matrix_sdk::sync::Notification, room: &Room) -> Option<Hint> {
    use matrix_sdk::{
        deserialized_responses::RawAnySyncOrStrippedTimelineEvent,
        ruma::events::{AnySyncMessageLikeEvent, AnySyncTimelineEvent, SyncMessageLikeEvent},
    };

    if !notification.actions.iter().any(|a| a.should_notify()) {
        return None;
    }
    let area = area::area_of(room).map(|(area, _)| area);
    if area.is_none() && area::is_area(room) {
        return None;
    }
    let room_name = super::people::room_name(room).await;
    let mut hint = Hint {
        room_id: room.room_id().to_string(),
        room_name,
        sender_name: String::new(),
        body: None,
        is_invite: false,
        area,
    };
    let raw = match notification.event {
        RawAnySyncOrStrippedTimelineEvent::Sync(raw) => raw,
        RawAnySyncOrStrippedTimelineEvent::Stripped(_) => {
            hint.is_invite = true;
            return (!people::blocked_invite(room).await).then_some(hint);
        }
    };
    let event = raw.deserialize().ok()?;
    let sender = event.sender();
    if room.client().is_user_ignored(sender).await {
        return None;
    }
    hint.sender_name = match room.get_member_no_sync(sender).await {
        Ok(Some(member)) => member.name().to_owned(),
        _ => sender.localpart().to_owned(),
    };
    if let AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomMessage(
        SyncMessageLikeEvent::Original(message),
    )) = &event
    {
        hint.body = forum::short_text(&raw).or_else(|| {
            Some(match &message.content.msgtype {
                MessageType::Image(_) => "Bild".to_owned(),
                MessageType::File(_) => "Datei".to_owned(),
                MessageType::Audio(c) if c.voice.is_some() => "Sprachnachricht".to_owned(),
                MessageType::Audio(_) => "Audio".to_owned(),
                MessageType::Video(_) => "Video".to_owned(),
                MessageType::Location(c) => location::place_of(c)
                    .map_or_else(|| "Standort".to_owned(), |place| place.short_text()),
                other => payment::short_text(&raw)
                    .or_else(|| meeting::short_text(&raw))
                    .or_else(|| helpers::short_text(&raw))
                    .or_else(|| together::short_text(&raw))
                    .or_else(|| html(other).map(|html| compose::plain(&html)))
                    .unwrap_or_else(|| other.body().to_owned()),
            })
        });
    }
    if let AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::Sticker(_)) = &event {
        hint.body = Some("Sticker".to_owned());
    }
    Some(hint)
}

async fn summarize(room: &Room, is_invite: bool, mode: Option<SyncMode>) -> RoomSummary {
    let name = super::people::room_name(room).await;
    let is_direct = room.is_direct().await.unwrap_or(false);
    let targets = room.direct_targets();
    let peer = targets.iter().next().and_then(|id| id.as_user_id());
    let peer_id = peer.filter(|_| is_direct && targets.len() == 1);
    let peer = peer_id.map(ToString::to_string);
    RoomSummary {
        id: room.room_id().to_string(),
        name,
        is_direct,
        peer,
        picture: people::room_picture(room, peer_id).await,
        is_encrypted: room.encryption_state().is_encrypted(),
        is_forum: super::community::is_forum(room),
        is_voice: super::community::is_voice(room),
        is_invite,
        // Ueber Sliding Sync meldet Synapse immer 0; dort zaehlt der Client
        // selbst, was er nach dem Entschluesseln auch genauer kann.
        unread: match mode {
            Some(SyncMode::Classic) => room.unread_notification_counts().notification_count,
            _ => room.num_unread_notifications(),
        },
        marked_unread: room.is_marked_unread(),
        favourite: room.is_favourite(),
        notify: Notify::All,
        last_activity_ms: room.latest_event_timestamp().map(|ts| u64::from(ts.0)),
        has_call: !is_invite && room.has_active_room_call(),
        preview: preview(room).await,
        vanish_ms: vanish::lifetime(room),
        pinned: room
            .pinned_event_ids()
            .unwrap_or_default()
            .iter()
            .map(ToString::to_string)
            .collect(),
        area: None,
        origin: "matrix".to_owned(),
    }
}

/// Die letzte Nachricht in Kurzform. Bei Einladungen und in leeren Chats
/// gibt es keine.
async fn preview(room: &Room) -> Option<RoomPreview> {
    let (content, profile, is_own, send_state) = match RoomExt::latest_event(room).await {
        LatestEventValue::Remote { sender, .. } if room.client().is_user_ignored(&sender).await => {
            return None;
        }
        LatestEventValue::Remote {
            content,
            profile,
            is_own,
            ..
        } => (content, profile, is_own, SendState::Sent),
        LatestEventValue::Local {
            content,
            profile,
            state,
            ..
        } => {
            let state = match state {
                LatestEventValueLocalState::IsSending => SendState::Sending,
                LatestEventValueLocalState::HasBeenSent => SendState::Sent,
                LatestEventValueLocalState::CannotBeSent => SendState::Failed,
            };
            (content, profile, true, state)
        }
        LatestEventValue::None | LatestEventValue::RemoteInvite { .. } => return None,
    };
    let described = describe(&content)?;
    let (kind, text) = match short_extra(room) {
        Some(extra) if matches!(described.kind, MessageKind::Text | MessageKind::Image) => extra,
        _ => (described.kind, short_text(described)),
    };
    let latest = room.latest_event_timestamp().map_or(0, |ts| ts.0.into());
    if kind != MessageKind::Payment
        && vanish::expired(latest, vanish::lifetime(room), vanish::now_ms())
    {
        return None;
    }
    (!text.is_empty()).then(|| RoomPreview {
        kind,
        text,
        sender_name: display_name(&profile),
        is_own,
        send_state,
    })
}

/// Art und Kurztext, wenn die letzte Nachricht eine Zahlung, Besprechung,
/// Helferliste oder ein Beitrag ist.
fn short_extra(room: &Room) -> Option<(MessageKind, String)> {
    use matrix_sdk_base::latest_event::LatestEventValue as Value;
    let (payment, meeting, helpers, together, post) =
        match matrix_sdk_base::Room::latest_event(room) {
            Value::Remote(event) => (
                payment::short_text(event.raw()),
                meeting::short_text(event.raw()),
                helpers::short_text(event.raw()),
                together::short_text(event.raw()),
                forum::short_text(event.raw()),
            ),
            Value::LocalIsSending(value)
            | Value::LocalHasBeenSent { value, .. }
            | Value::LocalCannotBeSent(value) => {
                let raw = value.content.raw().0;
                (
                    payment::short_text_of_content(raw),
                    meeting::short_text_of_content(raw),
                    helpers::short_text_of_content(raw),
                    together::short_text_of_content(raw),
                    forum::short_text_of_content(raw),
                )
            }
            _ => (None, None, None, None, None),
        };
    payment
        .map(|text| (MessageKind::Payment, text))
        .or(meeting.map(|text| (MessageKind::Meeting, text)))
        .or(helpers.map(|text| (MessageKind::Helpers, text)))
        .or(together.map(|text| (MessageKind::Together, text)))
        .or(post.map(|text| (MessageKind::Post, text)))
}

/// Liest die Zeitleiste zusammen mit dem, was noch nicht gesendet ist.
struct Snapshot {
    room: Room,
    edits: Arc<Edits>,
    unsent: unsent::Unsent,
}

impl Snapshot {
    async fn of(room: &Room, edits: &Arc<Edits>) -> Self {
        Self {
            room: room.clone(),
            edits: edits.clone(),
            unsent: unsent::Unsent::of(room).await,
        }
    }

    async fn messages(
        &mut self,
        items: &matrix_sdk_ui::eyeball_im::Vector<Arc<TimelineItem>>,
    ) -> Vec<Message> {
        self.unsent.catch_up(items).await;
        to_messages(items, &self.room, &self.edits, Some(&self.unsent))
    }
}

fn to_messages(
    items: &matrix_sdk_ui::eyeball_im::Vector<Arc<TimelineItem>>,
    room: &Room,
    edits: &Edits,
    unsent: Option<&unsent::Unsent>,
) -> Vec<Message> {
    let client = room.client();
    let area = area::area_of(room).map(|(area, _)| area);
    let mut messages: Vec<Message> = items
        .iter()
        .filter_map(|item| to_message(item, client.user_id(), area.as_deref(), edits, unsent))
        .collect();
    payment::apply_states(&mut messages);
    // Nicht jeder Server haelt Nachrichten von Blockierten zurueck.
    let blocked = client.subscribe_to_ignore_user_list_changes().get();
    if !blocked.is_empty() {
        messages.retain(|m| !blocked.iter().any(|user| user.as_str() == m.sender));
    }
    if let Some(lifetime) = vanish::lifetime(room) {
        let now = vanish::now_ms();
        messages.retain(|m| !vanishes(m) || !vanish::expired(m.timestamp_ms, Some(lifetime), now));
        // Tage, an denen nichts mehr steht, brauchen keine Ueberschrift.
        let mut below = false;
        for i in (0..messages.len()).rev() {
            let divider = messages[i].kind == MessageKind::DayDivider;
            if divider && !below {
                messages.remove(i);
            }
            below = !divider;
        }
    }
    messages
}

/// Zahlungen bleiben: Aus ihnen rechnet die Gruppenkasse.
fn vanishes(message: &Message) -> bool {
    message.kind != MessageKind::DayDivider && message.payment.is_none()
}

/// Wann die naechste sichtbare Nachricht ablaeuft.
fn next_expiry(messages: &[Message], room: &Room) -> Option<Duration> {
    let lifetime = vanish::lifetime(room)?;
    let vanishing = messages.iter().filter(|m| vanishes(m));
    let due = vanishing.map(|m| m.timestamp_ms).min()? + lifetime;
    Some(Duration::from_millis(
        due.saturating_sub(vanish::now_ms()) + 1,
    ))
}

/// Eine eigene Nachricht, die beim Anzeigen noch keine Ereigniskennung hatte.
/// Inzwischen kann sie eine haben.
pub(super) async fn own_item(timeline: &Timeline, id: &str) -> Option<TimelineEventItemId> {
    let items = timeline.items().await;
    let event = items
        .iter()
        .find(|item| item.unique_id().0 == id)?
        .as_event()?;
    event.is_own().then(|| event.identifier())
}

fn to_message(
    item: &TimelineItem,
    own_user: Option<&UserId>,
    area: Option<&str>,
    edits: &Edits,
    unsent: Option<&unsent::Unsent>,
) -> Option<Message> {
    let id = item.unique_id().0.clone();
    let event = match item.kind() {
        TimelineItemKind::Event(event) => event,
        TimelineItemKind::Virtual(VirtualTimelineItem::DateDivider(ts)) => {
            return Some(Message {
                id,
                kind: MessageKind::DayDivider,
                timestamp_ms: u64::from(ts.0),
                ..Message::empty()
            });
        }
        TimelineItemKind::Virtual(_) => return None,
    };

    let mut described = describe(event.content())?;
    // Ist die eigene Bearbeitung noch unterwegs, fehlt ihr Inhalt im SDK.
    let own_edit = match (described.edited, event.latest_edit_json(), event.event_id()) {
        (true, None, Some(id)) if event.is_own() => edits.of(&id.to_owned()),
        _ => None,
    };
    let latest_edit = event.latest_edit_json().or(own_edit.as_ref());
    // Eine bearbeitete Zahlung bleibt Text: Die Kasse rechnet mit der ersten
    // Fassung, und die soll niemand unbemerkt umschreiben.
    if described.kind == MessageKind::Text && !described.edited {
        if let Some((text, payment)) = event.original_json().and_then(payment::describe) {
            described.kind = MessageKind::Payment;
            described.body = text;
            described.payment = Some(payment);
            described.formatted = None;
        } else if let Some((text, meeting)) = event.original_json().and_then(meeting::describe) {
            described.kind = MessageKind::Meeting;
            described.body = text;
            described.meeting = Some(meeting);
            described.formatted = None;
        } else if let Some((text, list)) = event.original_json().and_then(helpers::describe) {
            described.kind = MessageKind::Helpers;
            described.body = text;
            described.helpers = Some(list);
            described.formatted = None;
        }
    }
    if let (MessageKind::Text, None) = (described.kind, area) {
        // Auch bearbeitet gilt die erste Fassung: Alle Zuege beziehen sich auf sie.
        if let Some(card) = event.original_json().and_then(together::describe) {
            described.kind = MessageKind::Together;
            described.body = card.title.clone();
            described.together = Some(card);
            described.formatted = None;
            described.edited = false;
        }
    }
    if matches!(
        described.kind,
        MessageKind::Text | MessageKind::Image | MessageKind::Video
    ) {
        let post = event
            .original_json()
            .and_then(|raw| forum::describe(raw, latest_edit, &described.body));
        if let Some(post) = post {
            described.kind = MessageKind::Post;
            described.body = post.title.clone();
            described.formatted = post.formatted();
            described.post = Some(post);
        }
    }
    if let (MessageKind::Text, Some(area)) = (described.kind, area) {
        // Eine Karte gilt nur in ihrem Bereich. Anderswo ist sie blosser Text.
        described.card = event
            .original_json()
            .or_else(|| unsent?.get(event.transaction_id()?))
            .and_then(|raw| area::describe(raw, latest_edit))
            .filter(|card| card.area == area);
        if let (Some(card), Some(_)) = (&mut described.card, event.encryption_info()) {
            card.only_sealed_images();
        }
        if described.card.is_some() {
            described.kind = MessageKind::Card;
            described.formatted = None;
        }
    }
    let reply_to = match event.content() {
        TimelineItemContent::MsgLike(content) => content.in_reply_to.as_ref().map(reply_preview),
        _ => None,
    };
    let (thread_root, thread_replies) = match event.content() {
        TimelineItemContent::MsgLike(content) => (
            content.thread_root.as_ref().map(ToString::to_string),
            content.thread_summary.as_ref().map_or(0, |t| t.num_replies),
        ),
        _ => (None, 0),
    };
    let reactions = event
        .reactions()
        .iter()
        .map(|(key, by_sender)| Reaction {
            key: key.clone(),
            count: by_sender.len() as u64,
            mine: own_user.is_some_and(|me| by_sender.contains_key(me)),
            senders: by_sender.keys().map(ToString::to_string).collect(),
        })
        .collect();

    let send_state = match event.send_state() {
        None | Some(EventSendState::Sent { .. }) => SendState::Sent,
        Some(EventSendState::NotSentYet { .. }) => SendState::Sending,
        // Nach einem Netzfehler geht es von selbst weiter, siehe `sync`.
        Some(EventSendState::SendingFailed {
            is_recoverable: true,
            ..
        }) => SendState::Sending,
        Some(EventSendState::SendingFailed { .. }) => SendState::Failed,
    };

    Some(Message {
        id,
        event_id: event.event_id().map(ToString::to_string),
        kind: described.kind,
        sender: event.sender().to_string(),
        sender_name: display_name(event.sender_profile()),
        sender_picture: match event.sender_profile() {
            TimelineDetails::Ready(profile) => profile.avatar_url.as_ref().map(ToString::to_string),
            _ => None,
        },
        body: described.body,
        formatted: described.formatted,
        mentions_me: !event.is_own()
            && described
                .mentions
                .is_some_and(|m| m.room || own_user.is_some_and(|me| m.user_ids.contains(me))),
        read_by: event
            .read_receipts()
            .keys()
            // Wer schreibt, hat gelesen; das sagt niemandem etwas Neues.
            .filter(|user| Some(&***user) != own_user && **user != event.sender())
            .map(ToString::to_string)
            .collect(),
        timestamp_ms: u64::from(event.timestamp().0),
        is_own: event.is_own(),
        edited: described.edited,
        send_state,
        reply_to,
        reactions,
        attachment: described.attachment,
        payment: described.payment,
        poll: described.poll,
        meeting: described.meeting,
        helpers: described.helpers,
        together: described.together,
        post: described.post,
        place: described.place,
        card: described.card,
        thread_root,
        thread_replies,
        emergency: event.original_json().and_then(emergency::describe),
    })
}

fn display_name(profile: &TimelineDetails<Profile>) -> Option<String> {
    match profile {
        TimelineDetails::Ready(profile) => profile.display_name.clone(),
        _ => None,
    }
}

struct Described {
    kind: MessageKind,
    body: String,
    formatted: Option<String>,
    mentions: Option<Mentions>,
    edited: bool,
    attachment: Option<Attachment>,
    payment: Option<Payment>,
    poll: Option<Poll>,
    meeting: Option<Meeting>,
    helpers: Option<HelperList>,
    together: Option<Together>,
    post: Option<forum::Post>,
    place: Option<Location>,
    card: Option<area::Card>,
}

impl Described {
    fn plain(kind: MessageKind, body: impl Into<String>) -> Self {
        Self {
            kind,
            body: body.into(),
            formatted: None,
            mentions: None,
            edited: false,
            attachment: None,
            payment: None,
            poll: None,
            meeting: None,
            helpers: None,
            together: None,
            post: None,
            place: None,
            card: None,
        }
    }
}

/// Uebersetzt den Inhalt eines Ereignisses in das, was die Oberflaeche zeigt.
/// `None` heisst: Die einfache Ansicht blendet das Ereignis aus.
fn describe(content: &TimelineItemContent) -> Option<Described> {
    let described = match content {
        TimelineItemContent::MsgLike(content) => match &content.kind {
            MsgLikeKind::Message(message) => {
                let edited = message.is_edited();
                Described {
                    mentions: message.mentions().cloned(),
                    ..describe_message(message.msgtype(), edited)
                }
            }
            MsgLikeKind::Sticker(s) => Described {
                attachment: Some(sticker::attachment(s.content())),
                ..Described::plain(MessageKind::Sticker, "")
            },
            MsgLikeKind::Poll(state) => {
                let poll = polls::to_poll(state);
                Described {
                    edited: state.is_edit(),
                    poll: Some(poll.clone()),
                    ..Described::plain(MessageKind::Poll, poll.question)
                }
            }
            MsgLikeKind::Redacted => Described::plain(MessageKind::Redacted, ""),
            MsgLikeKind::UnableToDecrypt(_) => Described::plain(MessageKind::Undecryptable, ""),
            _ => return None,
        },
        TimelineItemContent::CallInvite | TimelineItemContent::RtcNotification { .. } => {
            Described::plain(MessageKind::Notice, "Anruf")
        }
        // Beitritte, Namensaenderungen und andere Zustandsereignisse blendet
        // die einfache Ansicht aus.
        _ => return None,
    };
    Some(described)
}

/// Der Dateityp nach der Endung.
fn mime_of(path: &Path) -> mime_guess::Mime {
    // Unter `ts` liegt eher ein Programmtext als ein Fernsehmitschnitt.
    if path.extension().is_some_and(|e| e == "ts") {
        return mime_guess::mime::TEXT_PLAIN;
    }
    mime_guess::from_path(path).first_or_octet_stream()
}

/// Text und Anhang einer Nachricht. Erwaehnungen traegt der Aufrufer ein.
fn describe_message(message: &MessageType, edited: bool) -> Described {
    match message {
        MessageType::Text(_) | MessageType::Notice(_) | MessageType::Emote(_) => Described {
            edited,
            formatted: html(message),
            ..Described::plain(MessageKind::Text, message.body())
        },
        MessageType::Image(c) => Described {
            edited,
            attachment: Some(Attachment {
                name: c.filename().to_owned(),
                mime: c.info.as_ref().and_then(|i| i.mimetype.clone()),
                size: c.info.as_ref().and_then(|i| i.size).map(u64::from),
                width: c.info.as_ref().and_then(|i| i.width).and_then(to_u32),
                height: c.info.as_ref().and_then(|i| i.height).and_then(to_u32),
                duration_ms: None,
                waveform: Vec::new(),
            }),
            ..Described::plain(MessageKind::Image, c.caption().unwrap_or_default())
        },
        MessageType::File(c) => file(
            c.filename(),
            c.caption(),
            c.info.as_ref().and_then(|i| i.mimetype.clone()),
            c.info.as_ref().and_then(|i| i.size),
            edited,
        ),
        MessageType::Video(c) => {
            let info = c.info.as_ref();
            Described {
                edited,
                attachment: Some(Attachment {
                    name: c.filename().to_owned(),
                    mime: info.and_then(|i| i.mimetype.clone()),
                    size: info.and_then(|i| i.size).map(u64::from),
                    width: info.and_then(|i| i.width).and_then(to_u32),
                    height: info.and_then(|i| i.height).and_then(to_u32),
                    duration_ms: info
                        .and_then(|i| i.duration)
                        .and_then(|d| u64::try_from(d.as_millis()).ok()),
                    waveform: Vec::new(),
                }),
                ..Described::plain(MessageKind::Video, c.caption().unwrap_or_default())
            }
        }
        MessageType::Audio(c) if c.voice.is_some() => voice(c, edited),
        MessageType::Audio(c) => file(
            c.filename(),
            c.caption(),
            c.info.as_ref().and_then(|i| i.mimetype.clone()),
            c.info.as_ref().and_then(|i| i.size),
            edited,
        ),
        MessageType::Location(c) => match location::place_of(c) {
            Some(place) => Described {
                edited,
                place: Some(place.clone()),
                ..Described::plain(MessageKind::Location, place.short_text())
            },
            None => Described::plain(MessageKind::Unsupported, message.body()),
        },
        _ => Described::plain(MessageKind::Unsupported, message.body()),
    }
}

/// Bild, Video oder Datei in einer Nachricht.
pub(super) fn shared_file(message: &MessageType) -> Option<(MessageKind, Attachment)> {
    let described = describe_message(message, false);
    let shared = matches!(
        described.kind,
        MessageKind::Image | MessageKind::Video | MessageKind::File
    );
    shared.then_some(described.kind).zip(described.attachment)
}

/// Die formatierte Fassung eines Textes, falls der Absender eine mitschickt.
fn html(content: &MessageType) -> Option<String> {
    let formatted = match content {
        MessageType::Text(c) => c.formatted.as_ref(),
        MessageType::Notice(c) => c.formatted.as_ref(),
        MessageType::Emote(c) => c.formatted.as_ref(),
        _ => None,
    }?;
    (formatted.format == MessageFormat::Html).then(|| formatted.body.clone())
}

fn to_u32(value: matrix_sdk::ruma::UInt) -> Option<u32> {
    u32::try_from(u64::from(value)).ok()
}

fn file(
    name: &str,
    caption: Option<&str>,
    mime: Option<String>,
    size: Option<matrix_sdk::ruma::UInt>,
    edited: bool,
) -> Described {
    Described {
        edited,
        attachment: Some(Attachment {
            name: name.to_owned(),
            mime,
            size: size.map(u64::from),
            width: None,
            height: None,
            duration_ms: None,
            waveform: Vec::new(),
        }),
        ..Described::plain(MessageKind::File, caption.unwrap_or_default())
    }
}

/// So viele Balken hat der Lautstaerkeverlauf hoechstens.
const MAX_WAVEFORM: usize = 120;

fn voice(content: &AudioMessageEventContent, edited: bool) -> Described {
    let info = content.info.as_ref();
    let details = content.audio.as_ref();
    let duration = info
        .and_then(|i| i.duration)
        .or_else(|| details.map(|d| d.duration));
    let waveform: Vec<u8> = details
        .map(|d| {
            d.waveform
                .iter()
                .map(|a| (u64::from(a.get()).min(1024) * 100 / 1024) as u8)
                .collect()
        })
        .unwrap_or_default();
    Described {
        edited,
        attachment: Some(Attachment {
            name: content.filename().to_owned(),
            mime: info.and_then(|i| i.mimetype.clone()),
            size: info.and_then(|i| i.size).map(u64::from),
            width: None,
            height: None,
            duration_ms: duration.and_then(|d| u64::try_from(d.as_millis()).ok()),
            waveform: shorten(&waveform, MAX_WAVEFORM),
        }),
        // Der Text ist nur ein Ersatz fuer Clients ohne Sprachnachrichten.
        ..Described::plain(MessageKind::Voice, content.caption().unwrap_or_default())
    }
}

/// Kuerzt den Verlauf auf `max` Werte. Jeder steht fuer die lauteste Stelle
/// seines Abschnitts.
fn shorten(waveform: &[u8], max: usize) -> Vec<u8> {
    if waveform.len() <= max {
        return waveform.to_vec();
    }
    (0..max)
        .map(|i| {
            let from = i * waveform.len() / max;
            let to = (i + 1) * waveform.len() / max;
            waveform[from..to].iter().copied().max().unwrap_or(0)
        })
        .collect()
}

/// Beschreibt eine Nachricht in einer Zeile, fuer Zitate und die Chatliste.
fn short_text(described: Described) -> String {
    if let Some(html) = described.formatted {
        return compose::plain(&html);
    }
    if !described.body.is_empty() {
        return described.body;
    }
    match (described.kind, described.attachment) {
        (MessageKind::Voice, _) => "Sprachnachricht".to_owned(),
        (MessageKind::Image, _) => "Bild".to_owned(),
        (MessageKind::Video, _) => "Video".to_owned(),
        (MessageKind::Sticker, _) => "Sticker".to_owned(),
        (MessageKind::Undecryptable, _) => "Verschlüsselte Nachricht".to_owned(),
        (MessageKind::Redacted, _) => "Nachricht gelöscht".to_owned(),
        (_, Some(attachment)) => attachment.name,
        _ => String::new(),
    }
}

fn reply_preview(details: &InReplyToDetails) -> ReplyPreview {
    let event_id = details.event_id.to_string();
    match &details.event {
        TimelineDetails::Ready(event) => {
            let body = describe(&event.content).map(short_text).unwrap_or_default();
            ReplyPreview {
                event_id,
                sender: event.sender.to_string(),
                sender_name: display_name(&event.sender_profile),
                body,
            }
        }
        _ => ReplyPreview {
            event_id,
            sender: String::new(),
            sender_name: None,
            body: String::new(),
        },
    }
}

/// Alle Bearbeitungen einer Nachricht. Kennt der Server die Abfrage nicht, ist
/// die Liste leer, damit das Loeschen trotzdem geht. Jeder andere Fehler gilt:
/// Sonst bliebe unbemerkt etwas lesbar.
pub(super) async fn edits_of(
    room: &Room,
    event_id: &EventId,
) -> Result<Vec<OwnedEventId>, matrix_sdk::Error> {
    let (mut found, mut from) = (Vec::new(), None::<String>);
    // Die Grenze gilt nur fuer den Fall, dass der Server endlos blaettert.
    for _ in 0..50 {
        let options = RelationsOptions {
            from: from.take(),
            limit: Some(UInt::from(100u8)),
            include_relations: IncludeRelations::RelationsOfType(RelationType::Replacement),
            ..Default::default()
        };
        let page = match room.relations(event_id.to_owned(), options).await {
            Ok(page) => page,
            Err(e)
                if matches!(
                    e.client_api_error_kind(),
                    Some(ErrorKind::Unrecognized | ErrorKind::NotFound)
                ) =>
            {
                break
            }
            Err(e) => return Err(e),
        };
        found.extend(
            page.chunk
                .iter()
                .filter_map(|e| e.event_id().map(ToOwned::to_owned)),
        );
        from = page.next_batch_token;
        if from.is_none() || page.chunk.is_empty() {
            break;
        }
    }
    Ok(found)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn programmtext_ist_kein_video() {
        let mime = |name| mime_of(Path::new(name)).to_string();
        assert_eq!(mime("app.ts"), "text/plain");
        assert_eq!(mime("film.mp4"), "video/mp4");
        assert_eq!(mime("ohne"), "application/octet-stream");
    }
}
