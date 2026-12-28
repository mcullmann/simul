//! Schnittstelle nach Dart. Schmal gehalten: Die Oberflaeche kennt nur diese
//! Funktionen und Datentypen, nicht das Matrix-SDK.
//!
//! Fehler kommen als Text fuer die Anzeige zurueck und enthalten keine Geheimnisse.

use std::{path::Path, time::Duration};

use futures_util::StreamExt;

use super::{
    area::{AreaRoomInfo, CardInfo},
    forum::PostInfo,
    payment::PaymentInfo,
    together::TogetherInfo,
};
use crate::{
    core::{self, Account},
    frb_generated::StreamSink,
    slots::{self, account, activate, for_room, slot, slot_for_room, take, Slot},
};

pub struct SessionInfo {
    pub user_id: String,
    pub device_id: String,
    pub homeserver: String,
}

pub struct LoginResult {
    pub session: SessionInfo,
    /// Zum Aufbewahren im Schluesselbund. Enthaelt das Zugriffstoken.
    pub session_json: String,
}

pub struct RoomInfo {
    pub id: String,
    pub name: String,
    pub is_direct: bool,
    /// Matrix-ID des anderen, wenn es ein Chat zu zweit ist.
    pub peer: Option<String>,
    /// Adresse des Bildes, siehe `picture`.
    pub picture: Option<String>,
    pub is_encrypted: bool,
    /// Ein Forum statt eines gewoehnlichen Chats.
    pub is_forum: bool,
    /// Ein Sprachkanal: Man kommt dazu, ohne dass es klingelt.
    pub is_voice: bool,
    pub is_invite: bool,
    pub unread: u64,
    /// Selbst als ungelesen vorgemerkt.
    pub marked_unread: bool,
    pub favourite: bool,
    pub notify: Notify,
    pub last_activity_ms: Option<u64>,
    pub has_call: bool,
    pub preview: Option<PreviewInfo>,
    /// Nach so vielen Millisekunden verschwinden Nachrichten.
    pub vanish_ms: Option<u64>,
    /// Kennungen der angehefteten Nachrichten.
    pub pinned: Vec<String>,
    /// Gehoert der Raum einem Plugin, stehen hier seine Angaben.
    pub area: Option<AreaRoomInfo>,
    pub origin: String,
}

/// Worueber ein Chat benachrichtigt.
pub enum Notify {
    All,
    Mentions,
    Nothing,
}

pub enum Repeat {
    Never,
    Daily,
    Weekly,
}

/// Eine geplante Besprechung.
pub struct MeetingInfo {
    pub title: String,
    /// Beginn, bei Wiederholung der des ersten Termins.
    pub start_ms: u64,
    pub minutes: u32,
    pub repeat: Repeat,
    pub note: String,
}

impl From<core::Meeting> for MeetingInfo {
    fn from(m: core::Meeting) -> Self {
        Self {
            title: m.title,
            start_ms: m.start_ms,
            minutes: m.minutes,
            repeat: match m.repeat {
                core::Repeat::Never => Repeat::Never,
                core::Repeat::Daily => Repeat::Daily,
                core::Repeat::Weekly => Repeat::Weekly,
            },
            note: m.note,
        }
    }
}

/// Eine Aufgabe in einer Helferliste.
pub struct HelperTaskInfo {
    /// Wer mit diesem Zeichen reagiert, uebernimmt die Aufgabe. Beim Senden ohne
    /// Bedeutung, der Kern vergibt es.
    pub key: String,
    pub name: String,
    pub wanted: u32,
}

/// Ein Standort. Breite und Laenge stehen in Grad.
pub struct LocationInfo {
    pub lat: f64,
    pub lon: f64,
    /// Umkreis in Metern, in dem der Ort wirklich liegt.
    pub accuracy: Option<u32>,
    pub name: String,
    /// Dort war der Absender beim Senden. Sonst ein Ort, den er zeigen will.
    pub is_position: bool,
}

impl From<core::Location> for LocationInfo {
    fn from(place: core::Location) -> Self {
        Self {
            lat: place.lat(),
            lon: place.lon(),
            accuracy: place.accuracy,
            name: place.name,
            is_position: place.is_position,
        }
    }
}

/// Eine Helferliste.
pub struct HelperListInfo {
    pub title: String,
    pub note: String,
    pub tasks: Vec<HelperTaskInfo>,
}

impl From<core::HelperList> for HelperListInfo {
    fn from(list: core::HelperList) -> Self {
        Self {
            tasks: list
                .keyed()
                .map(|(key, task)| HelperTaskInfo {
                    key: key.to_owned(),
                    name: task.name.clone(),
                    wanted: task.wanted,
                })
                .collect(),
            title: list.title,
            note: list.note,
        }
    }
}

/// Eine Besprechung mit dem Ort, an dem sie steht.
pub struct PlannedMeetingInfo {
    pub room_id: String,
    pub event_id: String,
    pub meeting: MeetingInfo,
    /// Das eigene Konto hat abgesagt.
    pub declined: bool,
}

/// Der Status eines Kontos, zum Beispiel „Urlaub“.
pub struct StatusInfo {
    pub emoji: String,
    pub text: String,
}

/// Eine Umfrage und ihr Stand.
pub struct PollInfo {
    pub question: String,
    pub answers: Vec<PollAnswerInfo>,
    /// So viele Antworten darf jeder waehlen.
    pub max_selections: u32,
    /// Die Stimmen sollen erst am Ende zu sehen sein.
    pub hidden: bool,
    pub ended: bool,
}

pub struct PollAnswerInfo {
    pub id: String,
    pub text: String,
    /// Matrix-IDs derer, die so gestimmt haben.
    pub voters: Vec<String>,
}

/// Kurzform der letzten Nachricht eines Chats.
pub struct PreviewInfo {
    pub kind: MessageKind,
    pub text: String,
    pub sender_name: Option<String>,
    pub is_own: bool,
    pub send_state: SendState,
}

/// Eine Community (Matrix-Space der obersten Ebene) oder die Einladung dazu.
pub struct CommunityInfo {
    pub id: String,
    pub name: String,
    pub topic: Option<String>,
    pub member_count: u64,
    pub is_invite: bool,
    pub can_manage: bool,
    pub can_invite: bool,
    /// Raeume, die dazugehoeren, soweit bekannt.
    pub rooms: Vec<String>,
}

/// Kanaele einer Community, die zusammenstehen. Ohne Namen sind es die
/// Kanaele der Community selbst, sonst die einer Kategorie.
pub struct ChannelGroupInfo {
    pub id: String,
    pub name: Option<String>,
    pub can_manage: bool,
    pub channels: Vec<ChannelInfo>,
}

pub struct ChannelInfo {
    pub id: String,
    pub name: String,
    pub topic: Option<String>,
    pub member_count: u64,
    pub is_joined: bool,
    pub is_forum: bool,
    /// Ein Sprachkanal: Man kommt dazu, ohne dass es klingelt.
    pub is_voice: bool,
    /// Wer gerade in diesem Sprachkanal ist.
    pub callers: Vec<CallerInfo>,
}

/// Jemand in einem Sprachkanal.
pub struct CallerInfo {
    pub user_id: String,
    pub name: String,
}

/// Eine gefundene Nachricht.
pub struct SearchHitInfo {
    pub room_id: String,
    pub event_id: String,
    pub sender: String,
    pub sender_name: Option<String>,
    pub is_own: bool,
    pub body: String,
    pub timestamp_ms: u64,
}

/// Zugang zu einem Anruf. Token und Schluessel gehoeren nie in ein Log.
pub struct CallAccessInfo {
    pub sfu_url: String,
    pub token: String,
    pub identity: String,
    pub key: Vec<u8>,
    pub key_index: u8,
}

/// Medienschluessel eines anderen Teilnehmers.
pub struct CallKeyInfo {
    pub identity: String,
    pub index: u8,
    pub key: Vec<u8>,
}

/// Wer im Anruf eines Raums ist und welche Medienschluessel schon da sind.
pub struct CallStateInfo {
    pub participants: Vec<String>,
    pub keys: Vec<CallKeyInfo>,
    /// Matrix-IDs derer, die die Hand heben, die erste Meldung zuerst.
    pub hands: Vec<String>,
}

/// Eine kurze Reaktion im laufenden Anruf.
pub struct CallReactionInfo {
    pub user_id: String,
    pub emoji: String,
}

pub struct ClipboardItemInfo {
    pub device_name: String,
    pub text: String,
}

pub struct IncomingCallInfo {
    pub room_id: String,
    pub room_name: String,
    pub caller_id: String,
    pub caller_name: String,
}

pub enum MessageKind {
    Text,
    Image,
    Sticker,
    Video,
    File,
    Voice,
    Payment,
    Poll,
    Meeting,
    Location,
    Helpers,
    Together,
    Card,
    Post,
    Unsupported,
    Undecryptable,
    Redacted,
    Notice,
    DayDivider,
}

pub enum SendState {
    Sending,
    Sent,
    Failed,
}

pub struct ReplyInfo {
    pub event_id: String,
    pub sender: String,
    pub sender_name: Option<String>,
    pub body: String,
}

/// Hinweis auf eine neue Nachricht fuer eine Benachrichtigung des Systems.
pub struct HintInfo {
    pub room_id: String,
    pub room_name: String,
    pub sender_name: String,
    /// Fehlt, wenn der Inhalt nicht lesbar ist.
    pub body: Option<String>,
    pub is_invite: bool,
    /// Der Bereich, falls der Raum einem Plugin gehoert.
    pub area: Option<String>,
}

pub struct ReactionInfo {
    pub key: String,
    pub count: u64,
    pub mine: bool,
    /// Matrix-IDs derer, die so reagiert haben.
    pub senders: Vec<String>,
}

/// Eine Erwaehnung, die im Text als `@name` steht.
pub struct MentionInfo {
    /// Matrix-ID oder `@room` fuer alle.
    pub user_id: String,
    pub name: String,
}

/// Ein Text, der erst spaeter hinausgeht.
pub struct ScheduledInfo {
    pub id: u64,
    /// Kennung des Chats oder der Unterhaltung.
    pub chat: String,
    pub text_body: String,
    pub at_ms: u64,
}

/// Was ueber ein Bild oder Video bekannt ist, bevor es gesendet wird.
pub struct MediaInfo {
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub duration_ms: Option<u32>,
    pub preview: Option<PreviewPicture>,
}

/// Vorschaubild eines Videos als JPEG.
pub struct PreviewPicture {
    pub jpeg: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

pub struct AttachmentInfo {
    pub name: String,
    pub mime: Option<String>,
    pub size: Option<u64>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub duration_ms: Option<u64>,
    /// Lautstaerkeverlauf einer Sprachnachricht, Werte von 0 bis 100.
    pub waveform: Vec<u8>,
}

pub struct MessageInfo {
    pub id: String,
    /// Fehlt, solange die Nachricht noch nicht gesendet ist.
    pub event_id: Option<String>,
    pub kind: MessageKind,
    pub sender: String,
    pub sender_name: Option<String>,
    pub sender_picture: Option<String>,
    pub body: String,
    /// Der Text als HTML des Absenders. Nicht vertrauenswuerdig.
    pub formatted: Option<String>,
    pub mentions_me: bool,
    /// Matrix-IDs derer, die bis genau hierher gelesen haben.
    pub read_by: Vec<String>,
    pub timestamp_ms: u64,
    pub is_own: bool,
    pub edited: bool,
    pub send_state: SendState,
    pub reply_to: Option<ReplyInfo>,
    pub reactions: Vec<ReactionInfo>,
    pub attachment: Option<AttachmentInfo>,
    pub payment: Option<PaymentInfo>,
    pub poll: Option<PollInfo>,
    pub meeting: Option<MeetingInfo>,
    pub helpers: Option<HelperListInfo>,
    pub together: Option<TogetherInfo>,
    pub post: Option<PostInfo>,
    pub place: Option<LocationInfo>,
    pub card: Option<CardInfo>,
    /// Die erste Nachricht der Unterhaltung, zu der diese gehoert.
    pub thread_root: Option<String>,
    /// So viele Antworten hat die Unterhaltung, die hier beginnt.
    pub thread_replies: u32,
    /// Gesetzt, wenn sie auch ohne Server unterwegs war oder dringend ist.
    pub emergency: Option<super::emergency::EmergencyInfo>,
}

pub struct SharedFileInfo {
    pub event_id: String,
    pub kind: MessageKind,
    pub sender: String,
    pub sender_name: Option<String>,
    pub timestamp_ms: u64,
    pub attachment: AttachmentInfo,
}

pub enum RecoveryStatus {
    Unknown,
    Complete,
    NeedsKey,
    NotSetUp,
}

/// Wie es um die Verbindung zum Server steht.
pub enum Connection {
    Connecting,
    Online,
    Offline,
    SignedOut,
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Meldet sich an und startet den Abgleich. Mit `area` ist es das eigene Konto
/// dieses Bereichs, sonst das private.
pub async fn login(
    area: Option<String>,
    homeserver: String,
    username: String,
    password: String,
    data_dir: String,
    store_passphrase: String,
) -> Result<LoginResult, String> {
    let (account, session_json) = Account::login(
        &homeserver,
        &username,
        &password,
        Path::new(&data_dir),
        &store_passphrase,
    )
    .await
    .map_err(text)?;
    match activate(area, account).await {
        Ok(session) => Ok(LoginResult {
            session,
            session_json,
        }),
        Err(error) => {
            // Das eben angelegte Geraet soll nicht in der Liste stehen bleiben.
            if let Ok(account) =
                Account::restore(&session_json, Path::new(&data_dir), &store_passphrase).await
            {
                let _ = account.logout().await;
            }
            Err(error)
        }
    }
}

/// Stellt eine gespeicherte Sitzung wieder her und startet den Abgleich.
pub async fn restore(
    area: Option<String>,
    session_json: String,
    data_dir: String,
    store_passphrase: String,
) -> Result<SessionInfo, String> {
    let account = Account::restore(&session_json, Path::new(&data_dir), &store_passphrase)
        .await
        .map_err(text)?;
    activate(area, account).await
}

/// Meldet das Geraet ab, mit `area` das eigene Konto dieses Bereichs. Lokal wird die Sitzung in jedem Fall beendet,
/// auch wenn der Server nicht erreichbar ist.
pub async fn logout(area: Option<String>) -> Result<(), String> {
    let account = take(&area).await;
    if let Some(area) = &area {
        slots::reserve(area, false).await;
    }
    match account {
        Some(account) => account.logout().await.map_err(text),
        None => Ok(()),
    }
}

/// Haelt fest, dass ein Bereich ein eigenes Konto hat. Bis es laeuft, scheitern
/// Aufrufe aus diesem Bereich, statt ueber das private Konto zu gehen.
pub async fn reserve_area_account(area: String, reserved: bool) {
    slots::reserve(&area, reserved).await;
}

/// Beendet das Konto eines Bereichs auf diesem Geraet, bis `restore` es wieder
/// holt. Beim Server bleibt es angemeldet.
pub async fn suspend(area: String) {
    if let Some(account) = take(&Some(area)).await {
        account.stop().await;
    }
}

/// Liefert die Chatliste und danach jede neue Fassung.
pub async fn watch_rooms(
    area: Option<String>,
    sink: StreamSink<Vec<RoomInfo>>,
) -> Result<(), String> {
    let slot = slot(area).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut updates = Box::pin(account.room_updates());
    loop {
        let rooms = account
            .rooms()
            .await
            .into_iter()
            .map(|room| RoomInfo {
                picture: slot.picture(room.picture.clone()),
                ..room.into()
            })
            .collect();
        if sink.add(rooms).is_err() {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            update = updates.next() => if update.is_none() { return Ok(()) },
        }
        // Mehrere Aenderungen kurz hintereinander zu einer Fassung buendeln.
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
}

/// Liefert Einladungen in Communities und die betretenen, danach jede neue
/// Fassung.
pub async fn watch_communities(sink: StreamSink<Vec<CommunityInfo>>) -> Result<(), String> {
    let slot = slot(None).await?;
    let (account, mut shutdown) = (slot.account, slot.shutdown);
    let mut updates = Box::pin(account.room_updates());
    loop {
        let all = account.communities().await;
        if sink.add(all.into_iter().map(Into::into).collect()).is_err() {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            update = updates.next() => if update.is_none() { return Ok(()) },
        }
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
}

/// So oft fragt eine offene Community den Server nach neuen Kanaelen. Von
/// Kategorien, die das Konto nicht betreten hat, erfaehrt es sonst nichts.
const CHANNEL_REFRESH: Duration = Duration::from_secs(60);

/// Liefert die Kanaele einer Community und danach jede neue Fassung. Zuerst
/// kommt, was lokal bekannt ist, dann die Auskunft des Servers.
pub async fn watch_channels(
    community_id: String,
    sink: StreamSink<Vec<ChannelGroupInfo>>,
) -> Result<(), String> {
    let slot = slot(None).await?;
    let (account, mut shutdown) = (slot.account, slot.shutdown);
    let mut updates = Box::pin(account.room_updates());
    let mut known = None;
    let mut due = tokio::time::Instant::now();
    loop {
        // Nach dem Verlassen gibt es die Community nicht mehr.
        let Ok(groups) = account.channels(&community_id).await else {
            return Ok(());
        };
        let changed = known.as_ref() != Some(&groups);
        if changed {
            known = Some(groups.clone());
        }
        if sink
            .add(groups.into_iter().map(Into::into).collect())
            .is_err()
        {
            return Ok(());
        }
        if changed || due <= tokio::time::Instant::now() {
            due = tokio::time::Instant::now() + CHANNEL_REFRESH;
            // Ohne Verbindung bleibt es beim lokalen Stand.
            if account.refresh_community(&community_id).await.is_ok() && changed {
                continue;
            }
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            _ = tokio::time::sleep_until(due) => {}
            update = updates.next() => if update.is_none() { return Ok(()) },
        }
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
}

/// Tritt einem Kanal bei, den `watch_channels` gemeldet hat.
pub async fn join_channel(community_id: String, channel_id: String) -> Result<(), String> {
    let account = account().await?;
    account
        .join_channel(&community_id, &channel_id)
        .await
        .map_err(text)
}

/// Legt eine private Community an und liefert ihre ID.
pub async fn create_community(name: String) -> Result<String, String> {
    account().await?.create_community(&name).await.map_err(text)
}

/// Legt eine Kategorie an und liefert ihre ID.
pub async fn create_category(community_id: String, name: String) -> Result<String, String> {
    let account = account().await?;
    account
        .create_category(&community_id, &name)
        .await
        .map_err(text)
}

/// Legt einen verschluesselten Kanal an und liefert seine ID. `group_id` ist
/// die Community selbst oder eine ihrer Kategorien.
pub async fn create_channel(
    community_id: String,
    group_id: String,
    name: String,
) -> Result<String, String> {
    let account = account().await?;
    account
        .create_channel(&community_id, &group_id, &name)
        .await
        .map_err(text)
}

/// Legt einen verschluesselten Sprachkanal an und liefert seine ID.
pub async fn create_voice_channel(
    community_id: String,
    group_id: String,
    name: String,
) -> Result<String, String> {
    let account = account().await?;
    account
        .create_voice_channel(&community_id, &group_id, &name)
        .await
        .map_err(text)
}

/// Laedt jemanden in eine Community oder einen Raum ein.
pub async fn invite(room_id: String, user_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.invite(&room_id, &user_id).await.map_err(text)
}

/// Verlaesst eine Community mit allen ihren Kanaelen.
pub async fn leave_community(community_id: String) -> Result<(), String> {
    let account = account().await?;
    account.leave_community(&community_id).await.map_err(text)
}

/// Liefert Hinweise auf neue Nachrichten, die gemeldet werden sollen.
pub async fn watch_hints(area: Option<String>, sink: StreamSink<HintInfo>) -> Result<(), String> {
    let slot = slot(area).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut hints = Box::pin(account.notifications());
    loop {
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            hint = hints.next() => match hint {
                Some(h) => {
                    let info = HintInfo {
                        room_id: h.room_id,
                        room_name: h.room_name,
                        sender_name: h.sender_name,
                        body: h.body,
                        is_invite: h.is_invite,
                        area: h.area,
                    };
                    if sink.add(info).is_err() {
                        return Ok(());
                    }
                }
                None => return Ok(()),
            },
        }
    }
}

/// Liefert den Verlauf eines Chats und danach jede neue Fassung.
pub async fn watch_messages(
    room_id: String,
    sink: StreamSink<Vec<MessageInfo>>,
) -> Result<(), String> {
    let slot = slot_for_room(&room_id).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let (initial, updates) = account.subscribe_messages(&room_id).await.map_err(text)?;
    let mut updates = Box::pin(updates);
    let mut messages = initial;
    loop {
        if sink
            .add(messages.into_iter().map(|m| message_of(&slot, m)).collect())
            .is_err()
        {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            next = updates.next() => match next {
                Some(next) => messages = next,
                None => return Ok(()),
            },
        }
    }
}

/// Laedt aeltere Nachrichten nach. `true` heisst: Anfang des Chats erreicht.
pub async fn load_older(room_id: String) -> Result<bool, String> {
    for_room(&room_id)
        .await?
        .load_older(&room_id)
        .await
        .map_err(text)
}

fn mentioned(mentions: Vec<MentionInfo>) -> Vec<core::Mention> {
    mentions
        .into_iter()
        .map(|m| core::Mention {
            user_id: m.user_id,
            name: m.name,
        })
        .collect()
}

pub async fn send_text(
    room_id: String,
    text_body: String,
    mentions: Vec<MentionInfo>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_text(&room_id, &text_body, &mentioned(mentions))
        .await
        .map_err(text)
}

pub async fn schedule_text(
    chat: String,
    text_body: String,
    mentions: Vec<MentionInfo>,
    at_ms: u64,
) -> Result<(), String> {
    for_room(&chat)
        .await?
        .schedule_text(&chat, &text_body, mentioned(mentions), at_ms)
        .await
        .map_err(text)
}

/// Alle vorgemerkten Texte, der naechste zuerst.
pub async fn scheduled_texts() -> Result<Vec<ScheduledInfo>, String> {
    let all = account().await?.scheduled_texts().await.map_err(text)?;
    Ok(all
        .into_iter()
        .map(|s| ScheduledInfo {
            id: s.id,
            chat: s.chat,
            text_body: s.text,
            at_ms: s.at_ms,
        })
        .collect())
}

pub async fn cancel_scheduled(id: u64) -> Result<(), String> {
    account().await?.cancel_scheduled(id).await.map_err(text)
}

/// Schickt ab, was bis `now_ms` hinaus soll, und liefert die Anzahl.
pub async fn send_scheduled(now_ms: u64) -> Result<u32, String> {
    account().await?.send_scheduled(now_ms).await.map_err(text)
}

pub async fn send_reply(
    room_id: String,
    event_id: String,
    text_body: String,
    mentions: Vec<MentionInfo>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_reply(&room_id, &event_id, &text_body, &mentioned(mentions))
        .await
        .map_err(text)
}

/// Ersetzt den Text einer eigenen Nachricht.
pub async fn edit_text(
    room_id: String,
    event_id: String,
    text_body: String,
    mentions: Vec<MentionInfo>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .edit_text(&room_id, &event_id, &text_body, &mentioned(mentions))
        .await
        .map_err(text)
}

/// Loescht eine Nachricht fuer alle.
pub async fn delete_message(room_id: String, event_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .delete_message(&room_id, &event_id)
        .await
        .map_err(text)
}

/// Sucht in den Nachrichten, die dieses Geraet geladen hat.
pub async fn search_messages(query: String) -> Result<Vec<SearchHitInfo>, String> {
    let hits = account().await?.search_messages(&query).await;
    Ok(hits
        .map_err(text)?
        .into_iter()
        .map(|h| SearchHitInfo {
            room_id: h.room_id,
            event_id: h.event_id,
            sender: h.sender,
            sender_name: h.sender_name,
            is_own: h.is_own,
            body: h.body,
            timestamp_ms: h.timestamp_ms,
        })
        .collect())
}

/// Setzt eine Reaktion oder nimmt die eigene zurueck.
pub async fn toggle_reaction(room_id: String, event_id: String, key: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .toggle_reaction(&room_id, &event_id, &key)
        .await
        .map_err(text)
}

/// Sendet eine Datei. `width` und `height` sind die Bildmasse, falls bekannt.
pub async fn send_file(
    room_id: String,
    path: String,
    caption: Option<String>,
    details: MediaInfo,
    reply_to: Option<String>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_media(
            &room_id,
            Path::new(&path),
            caption.as_deref(),
            details.into(),
            reply_to.as_deref(),
        )
        .await
        .map_err(text)
}

/// Sendet ein Bild als Sticker. `body` beschreibt es in Worten. Danach wird die
/// Datei unter `path` nicht mehr gebraucht.
pub async fn send_sticker(
    room_id: String,
    path: String,
    body: String,
    width: Option<u32>,
    height: Option<u32>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_sticker(&room_id, Path::new(&path), &body, width.zip(height))
        .await
        .map_err(text)
}

/// Sendet eine Aufnahme als Sprachnachricht. `waveform` hat Werte von 0 bis 100.
/// Danach wird die Datei unter `path` nicht mehr gebraucht.
pub async fn send_voice(
    room_id: String,
    path: String,
    duration_ms: u64,
    waveform: Vec<u8>,
    reply_to: Option<String>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_voice(
            &room_id,
            Path::new(&path),
            duration_ms,
            &waveform,
            reply_to.as_deref(),
        )
        .await
        .map_err(text)
}

/// Laedt einen Anhang entschluesselt. Mit `preview` das Vorschaubild, falls vorhanden.
pub async fn attachment_bytes(
    room_id: String,
    event_id: String,
    preview: bool,
) -> Result<Vec<u8>, String> {
    for_room(&room_id)
        .await?
        .attachment_bytes(&room_id, &event_id, preview)
        .await
        .map_err(text)
}

/// Speichert einen Anhang entschluesselt unter `target_path`.
pub async fn save_attachment(
    room_id: String,
    event_id: String,
    target_path: String,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .save_attachment(&room_id, &event_id, Path::new(&target_path))
        .await
        .map_err(text)
}

/// Markiert den Chat als gelesen. Nur mit `tell` erfahren es die anderen.
pub async fn mark_read(room_id: String, tell: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .mark_read(&room_id, tell)
        .await
        .map_err(text)
}

/// Heftet eine Nachricht fuer alle an oder loest sie wieder.
pub async fn set_pinned(room_id: String, event_id: String, pinned: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_pinned(&room_id, &event_id, pinned)
        .await
        .map_err(text)
}

/// Die angehefteten Nachrichten, aelteste zuerst.
pub async fn pinned_messages(room_id: String) -> Result<Vec<MessageInfo>, String> {
    let slot = slot_for_room(&room_id).await?;
    let messages = slot.account.pinned_messages(&room_id).await.map_err(text)?;
    Ok(messages.into_iter().map(|m| message_of(&slot, m)).collect())
}

fn message_of(slot: &Slot, message: core::Message) -> MessageInfo {
    MessageInfo {
        sender_picture: slot.picture(message.sender_picture.clone()),
        ..message.into()
    }
}

/// Stellt eine Besprechung in den Chat. `when` ist die Zeit in Worten, fuer
/// Clients, die Besprechungen nicht kennen.
pub async fn shared_files(room_id: String) -> Result<Vec<SharedFileInfo>, String> {
    let files = for_room(&room_id).await?.shared_files(&room_id).await;
    let files = files.map_err(|e| e.to_string())?;
    Ok(files
        .into_iter()
        .map(|f| SharedFileInfo {
            event_id: f.event_id,
            kind: f.kind.into(),
            sender: f.sender,
            sender_name: f.sender_name,
            timestamp_ms: f.timestamp_ms,
            attachment: f.attachment.into(),
        })
        .collect())
}

pub async fn plan_meeting(
    room_id: String,
    meeting: MeetingInfo,
    when: String,
) -> Result<(), String> {
    let meeting = core::Meeting {
        title: meeting.title,
        start_ms: meeting.start_ms,
        minutes: meeting.minutes,
        repeat: match meeting.repeat {
            Repeat::Never => core::Repeat::Never,
            Repeat::Daily => core::Repeat::Daily,
            Repeat::Weekly => core::Repeat::Weekly,
        },
        note: meeting.note,
    };
    for_room(&room_id)
        .await?
        .plan_meeting(&room_id, meeting, &when)
        .await
        .map_err(text)
}

/// Stellt ein, nach wie vielen Millisekunden Nachrichten verschwinden. Ohne
/// Angabe bleiben sie.
pub async fn set_vanishing(room_id: String, lifetime_ms: Option<u64>) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_vanishing(&room_id, lifetime_ms)
        .await
        .map_err(text)
}

/// Loescht eigene abgelaufene Nachrichten beim Server, mit jedem laufenden
/// Konto die seinen. Liefert die Anzahl.
pub async fn sweep_vanished() -> Result<u32, String> {
    let mut count = 0;
    let mut failure = None;
    for account in slots::accounts().await {
        match account.sweep_vanished().await {
            Ok(swept) => count += swept,
            // Die anderen Konten sollen trotzdem drankommen.
            Err(e) => failure = Some(text(e)),
        }
    }
    failure.map_or(Ok(count), Err)
}

pub async fn send_location(room_id: String, place: LocationInfo) -> Result<(), String> {
    let place = core::Location::new(
        place.lat,
        place.lon,
        place.accuracy.map(f64::from),
        &place.name,
        place.is_position,
    )
    .ok_or_else(|| text(core::CoreError::InvalidPlace))?;
    for_room(&room_id)
        .await?
        .send_location(&room_id, &place)
        .await
        .map_err(text)
}

pub async fn send_helper_list(room_id: String, list: HelperListInfo) -> Result<(), String> {
    let list = core::HelperList {
        title: list.title,
        note: list.note,
        tasks: list
            .tasks
            .into_iter()
            .map(|t| core::HelperTask {
                name: t.name,
                wanted: t.wanted,
            })
            .collect(),
    };
    for_room(&room_id)
        .await?
        .send_helper_list(&room_id, list)
        .await
        .map_err(text)
}

/// Alle Besprechungen, die dieses Geraet kennt, auch vergangene.
pub async fn meetings() -> Result<Vec<PlannedMeetingInfo>, String> {
    let meetings = account().await?.meetings().await;
    Ok(meetings
        .into_iter()
        .map(|m| PlannedMeetingInfo {
            room_id: m.room_id,
            event_id: m.event_id,
            meeting: m.meeting.into(),
            declined: m.declined,
        })
        .collect())
}

/// Der Status eines Kontos, falls es einen hat.
pub async fn status(user_id: String) -> Result<Option<StatusInfo>, String> {
    let status = account().await?.status(&user_id).await.map_err(text)?;
    Ok(status.map(|s| StatusInfo {
        emoji: s.emoji,
        text: s.text,
    }))
}

/// Setzt den eigenen Status, beide Felder leer entfernen ihn.
pub async fn set_status(emoji: String, status_text: String) -> Result<(), String> {
    account()
        .await?
        .set_status(&emoji, &status_text)
        .await
        .map_err(text)
}

/// Stellt eine Umfrage.
pub async fn create_poll(
    room_id: String,
    question: String,
    answers: Vec<String>,
    multiple: bool,
    hidden: bool,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .create_poll(&room_id, &question, &answers, multiple, hidden)
        .await
        .map_err(text)
}

/// Stimmt ab. Die neue Auswahl ersetzt die vorige.
pub async fn vote(room_id: String, event_id: String, answers: Vec<String>) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .vote(&room_id, &event_id, answers)
        .await
        .map_err(text)
}

pub async fn end_poll(room_id: String, event_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .end_poll(&room_id, &event_id)
        .await
        .map_err(text)
}

/// Schickt den Inhalt einer Nachricht in den Chat `target`.
pub async fn forward(room_id: String, event_id: String, target: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .forward(&room_id, &event_id, &target)
        .await
        .map_err(text)
}

pub async fn set_notify(room_id: String, notify: Notify) -> Result<(), String> {
    let notify = match notify {
        Notify::All => core::Notify::All,
        Notify::Mentions => core::Notify::Mentions,
        Notify::Nothing => core::Notify::Nothing,
    };
    for_room(&room_id)
        .await?
        .set_notify(&room_id, notify)
        .await
        .map_err(text)
}

pub async fn set_favourite(room_id: String, favourite: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_favourite(&room_id, favourite)
        .await
        .map_err(text)
}

pub async fn mark_unread(room_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .mark_unread(&room_id)
        .await
        .map_err(text)
}

/// Der angefangene Text eines Chats.
pub async fn draft(room_id: String) -> Result<Option<String>, String> {
    for_room(&room_id)
        .await?
        .draft(&room_id)
        .await
        .map_err(text)
}

pub async fn set_draft(room_id: String, text_body: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_draft(&room_id, &text_body)
        .await
        .map_err(text)
}

pub async fn set_typing(room_id: String, typing: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_typing(&room_id, typing)
        .await
        .map_err(text)
}

/// Matrix-IDs derer, die in diesem Chat gerade schreiben.
pub async fn watch_typing(room_id: String, sink: StreamSink<Vec<String>>) -> Result<(), String> {
    let slot = slot_for_room(&room_id).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut typing = Box::pin(account.typing(&room_id).map_err(text)?);
    loop {
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            next = typing.next() => match next {
                Some(users) => if sink.add(users).is_err() { return Ok(()) },
                None => return Ok(()),
            },
        }
    }
}

/// Startet einen Direktchat mit einer Matrix-ID und liefert die Raum-ID.
pub async fn start_direct_chat(user_id: String) -> Result<String, String> {
    account()
        .await?
        .start_direct_chat(&user_id)
        .await
        .map_err(text)
}

pub async fn join_room(room_id: String) -> Result<(), String> {
    for_room(&room_id).await?.join(&room_id).await.map_err(text)
}

pub async fn leave_room(room_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .leave(&room_id)
        .await
        .map_err(text)
}

/// Tritt dem Anruf des Raums bei oder beginnt ihn.
pub async fn join_call(room_id: String) -> Result<CallAccessInfo, String> {
    let access = for_room(&room_id)
        .await?
        .join_call(&room_id)
        .await
        .map_err(text)?;
    Ok(CallAccessInfo {
        sfu_url: access.sfu_url,
        token: access.token,
        identity: access.identity,
        key: access.key,
        key_index: access.key_index,
    })
}

pub async fn leave_call(room_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .leave_call(&room_id)
        .await
        .map_err(text)
}

/// Liefert den Stand des Anrufs in einem Raum und danach jede neue Fassung.
pub async fn watch_call(room_id: String, sink: StreamSink<CallStateInfo>) -> Result<(), String> {
    let slot = slot_for_room(&room_id).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut rooms = Box::pin(account.room_updates());
    let mut keys = Box::pin(account.call_key_updates());
    let mut hands = Box::pin(account.call_hand_updates());
    loop {
        let state = CallStateInfo {
            participants: account.call_participants(&room_id),
            keys: account
                .call_keys(&room_id)
                .into_iter()
                .map(|k| CallKeyInfo {
                    identity: k.identity,
                    index: k.index,
                    key: k.key,
                })
                .collect(),
            hands: account.call_hands(&room_id).await,
        };
        if sink.add(state).is_err() {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            update = rooms.next() => if update.is_none() { return Ok(()) },
            update = keys.next() => if update.is_none() { return Ok(()) },
            update = hands.next() => if update.is_none() { return Ok(()) },
        }
    }
}

/// Hebt oder senkt die eigene Hand im laufenden Anruf.
pub async fn set_call_hand(room_id: String, raised: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_call_hand(&room_id, raised)
        .await
        .map_err(text)
}

/// Zeigt allen im Anruf kurz ein Emoji.
pub async fn send_call_reaction(room_id: String, emoji: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .send_call_reaction(&room_id, &emoji)
        .await
        .map_err(text)
}

/// Die kurzen Reaktionen im Anruf eines Raums, auch die eigenen.
pub async fn watch_call_reactions(
    room_id: String,
    sink: StreamSink<CallReactionInfo>,
) -> Result<(), String> {
    let slot = slot_for_room(&room_id).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut reactions = Box::pin(account.call_reactions());
    loop {
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            reaction = reactions.next() => {
                let Some(reaction) = reaction else { return Ok(()) };
                if reaction.room_id != room_id {
                    continue;
                }
                let info = CallReactionInfo {
                    user_id: reaction.user_id,
                    emoji: reaction.emoji,
                };
                if sink.add(info).is_err() {
                    return Ok(());
                }
            }
        }
    }
}

/// Meldet sich, wenn jemand anruft.
pub async fn watch_incoming_calls(
    area: Option<String>,
    sink: StreamSink<IncomingCallInfo>,
) -> Result<(), String> {
    let slot = slot(area).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut calls = Box::pin(account.incoming_calls());
    loop {
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            call = calls.next() => match call {
                Some(c) => {
                    let info = IncomingCallInfo {
                        room_id: c.room_id,
                        room_name: c.room_name,
                        caller_id: c.caller_id,
                        caller_name: c.caller_name,
                    };
                    if sink.add(info).is_err() {
                        return Ok(());
                    }
                }
                None => return Ok(()),
            },
        }
    }
}

/// Schickt Text an die anderen bestaetigten Geraete des Kontos. Liefert die
/// Namen derer, die ihn uebernommen haben.
pub async fn share_clipboard(text_body: String) -> Result<Vec<String>, String> {
    account()
        .await?
        .share_clipboard(&text_body)
        .await
        .map_err(text)
}

/// Schaltet ein oder aus, ob dieses Geraet Text von anderen eigenen Geraeten
/// annimmt. Nach dem Anmelden ist es aus.
pub async fn accept_clipboard(accept: bool) -> Result<(), String> {
    account().await?.accept_clipboard(accept);
    Ok(())
}

/// Text von anderen eigenen Geraeten.
pub async fn watch_clipboard(sink: StreamSink<ClipboardItemInfo>) -> Result<(), String> {
    let slot = slot(None).await?;
    let (account, mut shutdown) = (slot.account, slot.shutdown);
    let mut items = Box::pin(account.clipboard_items());
    loop {
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            item = items.next() => match item {
                Some(i) => {
                    let info = ClipboardItemInfo {
                        device_name: i.device_name,
                        text: i.text,
                    };
                    if sink.add(info).is_err() {
                        return Ok(());
                    }
                }
                None => return Ok(()),
            },
        }
    }
}

pub async fn recovery_status(area: Option<String>) -> Result<RecoveryStatus, String> {
    Ok(slot(area).await?.account.recovery_status().into())
}

/// Holt mit dem Sicherheitsschluessel die Schluessel auf dieses Geraet.
pub async fn recover(area: Option<String>, recovery_key: String) -> Result<(), String> {
    slot(area)
        .await?
        .account
        .recover(&recovery_key)
        .await
        .map_err(text)
}

/// Richtet den Sicherheitsschluessel des privaten Kontos ein und liefert ihn.
/// Er kommt nur dieses eine Mal und wird nirgends gespeichert.
pub async fn set_up_recovery() -> Result<String, String> {
    account().await?.enable_recovery().await.map_err(text)
}

/// Wie es um die Verbindung des privaten Kontos steht, bei jeder Aenderung neu.
pub async fn watch_connection(sink: StreamSink<Connection>) -> Result<(), String> {
    let slot = slot(None).await?;
    let (mut connection, mut shutdown) = (slot.account.connection(), slot.shutdown);
    loop {
        let now = *connection.borrow_and_update();
        if sink.add(now.into()).is_err() {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            changed = connection.changed() => if changed.is_err() { return Ok(()) },
        }
    }
}

/// Versucht noch einmal, eine Nachricht zu senden, die nicht hinausging.
pub async fn resend_message(room_id: String, id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.resend(&room_id, &id).await.map_err(text)
}

/// Verwirft eine eigene Nachricht, die noch nicht hinausging.
pub async fn discard_message(room_id: String, id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.discard(&room_id, &id).await.map_err(text)
}

pub(crate) fn text(error: core::CoreError) -> String {
    error.to_string()
}

impl From<core::Session> for SessionInfo {
    fn from(s: core::Session) -> Self {
        Self {
            user_id: s.user_id,
            device_id: s.device_id,
            homeserver: s.homeserver,
        }
    }
}

impl From<core::RoomSummary> for RoomInfo {
    fn from(r: core::RoomSummary) -> Self {
        Self {
            id: r.id,
            name: r.name,
            is_direct: r.is_direct,
            peer: r.peer,
            picture: r.picture,
            is_encrypted: r.is_encrypted,
            is_forum: r.is_forum,
            is_voice: r.is_voice,
            is_invite: r.is_invite,
            unread: r.unread,
            marked_unread: r.marked_unread,
            favourite: r.favourite,
            notify: match r.notify {
                core::Notify::All => Notify::All,
                core::Notify::Mentions => Notify::Mentions,
                core::Notify::Nothing => Notify::Nothing,
            },
            last_activity_ms: r.last_activity_ms,
            has_call: r.has_call,
            preview: r.preview.map(|p| PreviewInfo {
                kind: p.kind.into(),
                text: p.text,
                sender_name: p.sender_name,
                is_own: p.is_own,
                send_state: p.send_state.into(),
            }),
            vanish_ms: r.vanish_ms,
            pinned: r.pinned,
            area: r.area.map(Into::into),
            origin: r.origin,
        }
    }
}

impl From<core::MessageKind> for MessageKind {
    fn from(kind: core::MessageKind) -> Self {
        match kind {
            core::MessageKind::Text => MessageKind::Text,
            core::MessageKind::Image => MessageKind::Image,
            core::MessageKind::Sticker => MessageKind::Sticker,
            core::MessageKind::Video => MessageKind::Video,
            core::MessageKind::File => MessageKind::File,
            core::MessageKind::Voice => MessageKind::Voice,
            core::MessageKind::Payment => MessageKind::Payment,
            core::MessageKind::Poll => MessageKind::Poll,
            core::MessageKind::Meeting => MessageKind::Meeting,
            core::MessageKind::Location => MessageKind::Location,
            core::MessageKind::Helpers => MessageKind::Helpers,
            core::MessageKind::Together => MessageKind::Together,
            core::MessageKind::Post => MessageKind::Post,
            core::MessageKind::Card => MessageKind::Card,
            core::MessageKind::Unsupported => MessageKind::Unsupported,
            core::MessageKind::Undecryptable => MessageKind::Undecryptable,
            core::MessageKind::Redacted => MessageKind::Redacted,
            core::MessageKind::Notice => MessageKind::Notice,
            core::MessageKind::DayDivider => MessageKind::DayDivider,
        }
    }
}

impl From<core::SendState> for SendState {
    fn from(state: core::SendState) -> Self {
        match state {
            core::SendState::Sending => SendState::Sending,
            core::SendState::Sent => SendState::Sent,
            core::SendState::Failed => SendState::Failed,
        }
    }
}

impl From<MediaInfo> for core::MediaDetails {
    fn from(m: MediaInfo) -> Self {
        Self {
            size: m.width.zip(m.height),
            duration_ms: m.duration_ms.map(u64::from),
            preview: m.preview.map(|p| core::PreviewPicture {
                jpeg: p.jpeg,
                width: p.width,
                height: p.height,
            }),
        }
    }
}

impl From<core::Attachment> for AttachmentInfo {
    fn from(a: core::Attachment) -> Self {
        Self {
            name: a.name,
            mime: a.mime,
            size: a.size,
            width: a.width,
            height: a.height,
            duration_ms: a.duration_ms,
            waveform: a.waveform,
        }
    }
}

impl From<core::Message> for MessageInfo {
    fn from(m: core::Message) -> Self {
        Self {
            emergency: m.emergency.map(Into::into),
            id: m.id,
            event_id: m.event_id,
            reply_to: m.reply_to.map(|r| ReplyInfo {
                event_id: r.event_id,
                sender: r.sender,
                sender_name: r.sender_name,
                body: r.body,
            }),
            reactions: m
                .reactions
                .into_iter()
                .map(|r| ReactionInfo {
                    key: r.key,
                    count: r.count,
                    mine: r.mine,
                    senders: r.senders,
                })
                .collect(),
            attachment: m.attachment.map(Into::into),
            thread_root: m.thread_root,
            thread_replies: m.thread_replies,
            payment: m.payment.map(Into::into),
            meeting: m.meeting.map(Into::into),
            helpers: m.helpers.map(Into::into),
            together: m.together.map(Into::into),
            post: m.post.map(Into::into),
            place: m.place.map(Into::into),
            card: m.card.map(Into::into),
            poll: m.poll.map(|p| PollInfo {
                question: p.question,
                answers: p
                    .answers
                    .into_iter()
                    .map(|a| PollAnswerInfo {
                        id: a.id,
                        text: a.text,
                        voters: a.voters,
                    })
                    .collect(),
                max_selections: p.max_selections,
                hidden: p.hidden,
                ended: p.ended,
            }),
            kind: m.kind.into(),
            sender: m.sender,
            sender_name: m.sender_name,
            sender_picture: m.sender_picture,
            body: m.body,
            formatted: m.formatted,
            mentions_me: m.mentions_me,
            read_by: m.read_by,
            timestamp_ms: m.timestamp_ms,
            is_own: m.is_own,
            edited: m.edited,
            send_state: m.send_state.into(),
        }
    }
}

impl From<core::RecoveryStatus> for RecoveryStatus {
    fn from(s: core::RecoveryStatus) -> Self {
        match s {
            core::RecoveryStatus::Unknown => Self::Unknown,
            core::RecoveryStatus::Complete => Self::Complete,
            core::RecoveryStatus::NeedsKey => Self::NeedsKey,
            core::RecoveryStatus::NotSetUp => Self::NotSetUp,
        }
    }
}

impl From<core::Connection> for Connection {
    fn from(c: core::Connection) -> Self {
        match c {
            core::Connection::Connecting => Self::Connecting,
            core::Connection::Online => Self::Online,
            core::Connection::Offline => Self::Offline,
            core::Connection::SignedOut => Self::SignedOut,
        }
    }
}

impl From<core::Community> for CommunityInfo {
    fn from(c: core::Community) -> Self {
        Self {
            id: c.id,
            name: c.name,
            topic: c.topic,
            member_count: c.member_count,
            is_invite: c.is_invite,
            can_manage: c.can_manage,
            can_invite: c.can_invite,
            rooms: c.rooms,
        }
    }
}

impl From<core::ChannelGroup> for ChannelGroupInfo {
    fn from(g: core::ChannelGroup) -> Self {
        Self {
            id: g.id,
            name: g.name,
            can_manage: g.can_manage,
            channels: g.channels.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<core::Channel> for ChannelInfo {
    fn from(c: core::Channel) -> Self {
        Self {
            id: c.id,
            name: c.name,
            topic: c.topic,
            member_count: c.member_count,
            is_joined: c.is_joined,
            is_forum: c.is_forum,
            is_voice: c.is_voice,
            callers: c
                .callers
                .into_iter()
                .map(|p| CallerInfo {
                    user_id: p.user_id,
                    name: p.name,
                })
                .collect(),
        }
    }
}
