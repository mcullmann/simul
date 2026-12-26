//! Bereiche: Raeume, Karten und Zeichen der Plugins, getrennt von allem
//! Privaten.
//!
//! Der Raumtyp `app.simul.area.<plugin>.<art>` sagt, wohin ein Raum gehoert. Er
//! steht schon in der Einladung und laesst sich nachtraeglich nicht aendern. Es
//! gibt Tafeln (`board` offen, `sealed` und `closed` verschluesselt), auf Wunsch mit
//! einer Art dahinter, und Gespraeche (`chat` zu zweit, `group` fuer mehrere,
//! beide verschluesselt). Darin stehen Karten: gewoehnliche Nachrichten mit
//! einem eigenen Feld, das nur das Plugin deutet.
//!
//! Angaben der Plugins sind immer JSON als Text. Matrix erlaubt in Ereignissen
//! keine Kommazahlen, und der Kern soll den Inhalt nicht kennen muessen.

use std::{collections::HashMap, io::Cursor, sync::Mutex as SyncMutex, time::Duration};

use futures_util::{stream, Stream, StreamExt};
use matrix_sdk::{
    deserialized_responses::{AlgorithmInfo, EncryptionInfo},
    encryption::identities::Device,
    media::{MediaFormat, MediaRequestParameters, MediaThumbnailSettings},
    room::power_levels::RoomPowerLevelChanges,
    ruma::{
        api::{
            client::{
                room::create_room::v3::{
                    CreationContent, Request as CreateRoomRequest, RoomPreset,
                },
                state::get_state_event_for_key::v3::Request as StateRequest,
            },
            error::ErrorKind,
        },
        events::{
            room::{
                encryption::RoomEncryptionEventContent,
                history_visibility::{HistoryVisibility, RoomHistoryVisibilityEventContent},
                join_rules::{JoinRule, RoomJoinRulesEventContent},
                MediaSource,
            },
            AnyInitialStateEvent, AnyToDeviceEventContent, InitialStateEvent, StateEventType,
            ToDeviceEventType,
        },
        room::RoomType,
        serde::Raw,
        EventId, MilliSecondsSinceUnixEpoch, OwnedRoomId, OwnedUserId, RoomId, TransactionId, UInt,
        UserId,
    },
    Client, Room, RoomMemberships, RoomState,
};
use matrix_sdk_base::crypto::CollectStrategy;
use matrix_sdk_ui::timeline::TimelineEventItemId;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::{
    sync::{broadcast, Mutex},
    task::JoinHandle,
};

use super::{
    account::own_item, community::channel_power_levels, forum_home::server_name, people, photo,
    unsent, Account, CoreError, FoundForum, Notify, PublicForum, RoomSummary,
};

const TYPE_PREFIX: &str = "app.simul.area.";
/// So lange wartet der Kern, bevor er glaubt, dass ein Raum keine Angaben hat.
const NEW_ROOM_PAUSE: Duration = Duration::from_secs(2);
/// Was beim Anlegen eines Raums mitgegeben wurde. Fuer den Server lesbar.
const ABOUT_EVENT: &str = "app.simul.about";
const FIELD: &str = "app.simul.card";
const SIGNAL_EVENT: &str = "app.simul.signal";

const MAX_AREA: usize = 40;
const MAX_KIND: usize = 40;
/// Ein Matrix-Ereignis fasst 64 KB, verschluesselt um ein Drittel weniger.
const MAX_DATA: usize = 20 * 1024;
const MAX_TEXT: usize = 10_000;
/// Laenger soll eine Anfrage nicht sein.
const MAX_REASON: usize = 300;
/// Ab hier gehoert jemand zur Aufsicht.
const MODERATOR: i64 = 50;
const MAX_IMAGES: usize = 20;
const MAX_IMAGE_BYTES: usize = 20 * 1024 * 1024;
const MAX_SOUND_BYTES: usize = 10 * 1024 * 1024;
/// So viele Zeichen bewahrt ein Bereich auf, danach faellt das Aelteste weg.
const MAX_SIGNALS: usize = 500;
/// Von einer Person hoechstens, sonst koennte sie alle anderen verdraengen.
const MAX_SIGNALS_PER_SENDER: usize = 20;

/// Wer eine Tafel finden und lesen kann.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Access {
    /// Jeder findet, liest und betritt sie. Nicht verschluesselt.
    Open,
    /// Jeder findet und betritt sie, liest aber erst, was danach kommt. Der
    /// Server kann nicht mitlesen.
    Sealed,
    /// Jeder findet sie und kann anfragen, die Aufsicht laesst ihn hinein.
    /// Verschluesselt. Der Raumtyp ist derselbe wie bei [`Access::Sealed`], damit
    /// eine Tafel spaeter umgestellt werden kann.
    OnRequest,
    /// Nur auf Einladung, verschluesselt.
    Closed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AreaKind {
    /// Mit der Art, die das Plugin ihr gibt.
    Board(Access, Option<String>),
    Chat,
    /// Gespraech fuer mehrere, nur auf Einladung.
    Group,
}

impl AreaKind {
    fn is_on_request(&self) -> bool {
        matches!(self, Self::Board(Access::OnRequest, _))
    }
}

/// Eine Tafel aus dem Verzeichnis eines Servers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FoundBoard {
    pub access: Access,
    pub kind: Option<String>,
    pub room: FoundForum,
}

/// Zu welchem Bereich ein Raum gehoert.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AreaRoom {
    pub area: String,
    pub kind: AreaKind,
    /// Beschreibung einer Tafel.
    pub topic: String,
    /// Hat eine Tafel, die jeder findet, etwa `#berlin:example.org`.
    pub address: Option<String>,
    pub members: u64,
    /// Wer den Raum angelegt hat. Der Server prueft den Absender, `about`
    /// dagegen kann jeder frei waehlen.
    pub creator: Option<String>,
    /// Darf loeschen, was andere geschrieben haben, und Leute entfernen.
    pub can_moderate: bool,
    /// Das eigene Konto hat den Raum angelegt, niemand sonst. Das steht im ersten
    /// Ereignis des Raums und laesst sich nicht aendern.
    pub is_founder: bool,
    /// JSON, das beim Anlegen mitgegeben wurde. Fehlt, solange es nicht geladen
    /// ist oder der Raum nicht betreten.
    pub about: Option<String>,
    /// Wer hinein will. Nur fuer die Aufsicht.
    pub waiting: Vec<Waiting>,
}

/// Jemand, der bei einer Tafel angefragt hat.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Waiting {
    pub user_id: String,
    pub name: String,
    /// Was er dazu geschrieben hat. Der Server liest es mit.
    pub reason: String,
}

/// Ein Bild einer Karte.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CardImage {
    /// Adresse und, bei verschluesselten Bildern, der Schluessel als JSON.
    pub source: String,
    pub width: Option<u32>,
    pub height: Option<u32>,
}

/// Eine Karte auf einer Tafel oder in einem Gespraech.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Card {
    pub area: String,
    pub kind: String,
    /// JSON-Objekt.
    pub data: String,
    pub images: Vec<CardImage>,
}

impl CardImage {
    fn is_sealed(&self) -> bool {
        matches!(
            serde_json::from_str(&self.source),
            Ok(MediaSource::Encrypted(_))
        )
    }
}

impl Card {
    /// Fuer Karten, die verschluesselt kamen: Ein offenes Bild laese der Server
    /// mit, obwohl das Gespraech als verschluesselt gilt. Es faellt weg.
    pub(super) fn only_sealed_images(&mut self) {
        self.images.retain(CardImage::is_sealed);
    }
}

/// Ein verschluesseltes Zeichen von einer Person an eine andere.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Signal {
    pub id: String,
    pub sender: String,
    pub kind: String,
    /// JSON-Objekt.
    pub data: String,
    /// Wann es hier ankam.
    pub received_ms: u64,
}

#[derive(Serialize, Deserialize)]
struct SignalContent {
    id: String,
    area: String,
    kind: String,
    data: String,
}

#[derive(Serialize, Deserialize)]
struct Envelope {
    v: u32,
    area: String,
    kind: String,
    data: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    images: Vec<ImageField>,
}

#[derive(Serialize, Deserialize)]
struct ImageField {
    source: Value,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    w: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    h: Option<u32>,
}

pub(super) fn valid_name(name: &str, max: usize) -> bool {
    (1..=max).contains(&name.len())
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn checked_area(area: &str) -> Result<&str, CoreError> {
    valid_name(area, MAX_AREA)
        .then_some(area)
        .ok_or(CoreError::InvalidArea)
}

/// `data` muss ein JSON-Objekt sein, das in ein Ereignis passt.
pub(super) fn valid_data(data: &str) -> bool {
    data.len() <= MAX_DATA && matches!(serde_json::from_str(data), Ok(Value::Object(_)))
}

fn room_type(area: &str, kind: &AreaKind) -> RoomType {
    let (name, extra) = match kind {
        AreaKind::Board(Access::Open, extra) => ("board", extra.as_deref()),
        AreaKind::Board(Access::Sealed | Access::OnRequest, extra) => ("sealed", extra.as_deref()),
        AreaKind::Board(Access::Closed, extra) => ("closed", extra.as_deref()),
        AreaKind::Chat => ("chat", None),
        AreaKind::Group => ("group", None),
    };
    let extra = extra.map(|e| format!(".{e}")).unwrap_or_default();
    RoomType::from(format!("{TYPE_PREFIX}{area}.{name}{extra}"))
}

fn parse_type(room_type: &str) -> Option<(&str, AreaKind)> {
    let mut parts = room_type.strip_prefix(TYPE_PREFIX)?.splitn(3, '.');
    let (area, name, extra) = (parts.next()?, parts.next()?, parts.next());
    let board = |access| AreaKind::Board(access, extra.map(str::to_owned));
    let kind = match name {
        "board" => board(Access::Open),
        "sealed" => board(Access::Sealed),
        "closed" => board(Access::Closed),
        "chat" if extra.is_none() => AreaKind::Chat,
        "group" if extra.is_none() => AreaKind::Group,
        _ => return None,
    };
    let valid = valid_name(area, MAX_AREA) && extra.is_none_or(|e| valid_name(e, MAX_KIND));
    valid.then_some((area, kind))
}

/// Der Bereich eines Raums. `None` heisst: privat.
pub(super) fn area_of(room: &matrix_sdk_base::Room) -> Option<(String, AreaKind)> {
    let room_type = room.room_type()?;
    parse_type(room_type.as_str()).map(|(area, kind)| (area.to_owned(), kind))
}

/// Ob der Raum einem Plugin gehoert, auch wenn diese Fassung seine Art nicht
/// kennt. Solche Raeume sollen nie zwischen den privaten auftauchen.
pub(super) fn is_area(room: &matrix_sdk_base::Room) -> bool {
    room.room_type()
        .is_some_and(|t| t.as_str().starts_with(TYPE_PREFIX))
}

fn content_of<T>(event: &Raw<T>) -> Option<Raw<Value>> {
    event.get_field("content").ok()?
}

fn parse<T>(content: &Raw<T>) -> Option<Card> {
    let envelope: Envelope = content.get_field(FIELD).ok()??;
    let valid = envelope.v == 1
        && valid_name(&envelope.area, MAX_AREA)
        && valid_name(&envelope.kind, MAX_KIND)
        && valid_data(&envelope.data);
    valid.then(|| Card {
        area: envelope.area,
        kind: envelope.kind,
        data: envelope.data,
        images: envelope
            .images
            .into_iter()
            .take(MAX_IMAGES)
            .filter(|i| serde_json::from_value::<MediaSource>(i.source.clone()).is_ok())
            .map(|i| CardImage {
                source: i.source.to_string(),
                width: i.w,
                height: i.h,
            })
            .collect(),
    })
}

/// Die Karte in einem Ereignis. `edit` ist dessen juengste Bearbeitung.
pub(super) fn describe<T>(event: &Raw<T>, edit: Option<&Raw<T>>) -> Option<Card> {
    let original = parse(&content_of(event)?)?;
    let current = edit
        .and_then(content_of)
        .and_then(|content| content.get_field::<Raw<Value>>("m.new_content").ok()?)
        .and_then(|content| parse(&content));
    Some(current.unwrap_or(original))
}

/// Der fertige Inhalt einer Nachricht mit dieser Karte.
fn content(card: Card, text: &str) -> Result<Value, CoreError> {
    let text = text.trim();
    let valid = valid_name(&card.area, MAX_AREA)
        && valid_name(&card.kind, MAX_KIND)
        && valid_data(&card.data)
        && card.images.len() <= MAX_IMAGES
        && (1..=MAX_TEXT).contains(&text.chars().count());
    if !valid {
        return Err(CoreError::InvalidCard);
    }
    let images = card
        .images
        .into_iter()
        .map(|i| {
            Ok(ImageField {
                source: serde_json::from_str(&i.source).map_err(|_| CoreError::InvalidCard)?,
                w: i.width,
                h: i.height,
            })
        })
        .collect::<Result<_, CoreError>>()?;
    let field = Envelope {
        v: 1,
        area: card.area,
        kind: card.kind,
        data: card.data,
        images,
    };
    let mut content = json!({ "msgtype": "m.text", "body": text });
    content[FIELD] = serde_json::to_value(field).map_err(CoreError::other)?;
    Ok(content)
}

fn board_type(area: &str, access: Access, kind: Option<&str>) -> Result<RoomType, CoreError> {
    if kind.is_some_and(|k| !valid_name(k, MAX_KIND)) {
        return Err(CoreError::InvalidArea);
    }
    let kind = AreaKind::Board(access, kind.map(str::to_owned));
    Ok(room_type(checked_area(area)?, &kind))
}

fn encryption() -> Raw<AnyInitialStateEvent> {
    InitialStateEvent::with_empty_state_key(RoomEncryptionEventContent::with_recommended_defaults())
        .to_raw_any()
}

fn on_request() -> Raw<AnyInitialStateEvent> {
    InitialStateEvent::with_empty_state_key(RoomJoinRulesEventContent::new(JoinRule::Knock))
        .to_raw_any()
}

fn history_visibility(from: HistoryVisibility) -> Raw<AnyInitialStateEvent> {
    InitialStateEvent::with_empty_state_key(RoomHistoryVisibilityEventContent::new(from))
        .to_raw_any()
}

/// Was Simul selbst aufnimmt: Ogg oder MP4.
fn is_sound(bytes: &[u8]) -> bool {
    bytes.starts_with(b"OggS") || bytes.get(4..8) == Some(b"ftyp")
}

/// Wer eingeladen ist, soll nach dem Beitritt lesen, was seit der Einladung
/// geschrieben wurde. Aelteres liest er nicht.
fn readable_from_invite() -> Raw<AnyInitialStateEvent> {
    history_visibility(HistoryVisibility::Invited)
}

fn about_content(about: &str) -> Value {
    json!({ "v": 1, "data": about })
}

fn about_event(about: &str) -> Result<Raw<AnyInitialStateEvent>, CoreError> {
    if !valid_data(about) {
        return Err(CoreError::InvalidCard);
    }
    let event = json!({ "type": ABOUT_EVENT, "state_key": "", "content": about_content(about) });
    Ok(Raw::new(&event).map_err(CoreError::other)?.cast_unchecked())
}

fn about_of(content: &Value) -> Option<String> {
    let data = content["data"].as_str()?;
    (content["v"] == 1 && valid_data(data)).then(|| data.to_owned())
}

/// Angaben zu Raeumen, die der Abgleich nicht mitliefert.
#[derive(Default)]
pub(super) struct Abouts {
    /// `None`: wird gerade geholt.
    known: SyncMutex<HashMap<OwnedRoomId, Option<String>>>,
}

impl Abouts {
    /// Merkt sich, was dieses Geraet einem neuen Raum mitgegeben hat.
    fn set(&self, id: OwnedRoomId, about: String) {
        self.known.lock().unwrap().insert(id, Some(about));
    }

    /// Nimmt eine Antwort des Servers auf. Bekanntes gilt weiter: Waehrend der
    /// Server einen Raum anlegt, antwortet er noch, es gebe keine Angaben.
    fn loaded(&self, id: OwnedRoomId, about: Option<String>) {
        let mut known = self.known.lock().unwrap();
        if matches!(known.get(&id), Some(Some(_))) {
            return;
        }
        match about {
            Some(about) => known.insert(id, Some(about)),
            // Bei der naechsten Fassung der Raeume noch einmal versuchen.
            None => known.remove(&id),
        };
    }
}

/// Die Matrix-ID des anderen in einem Gespraech zu zweit.
async fn peer_of(room: &Room) -> Option<OwnedUserId> {
    if room.state() == RoomState::Invited {
        return room.invite_details().await.ok().map(|i| i.inviter_id);
    }
    let me = room.own_user_id();
    // Auch wer gegangen ist, bleibt der, mit dem man geschrieben hat.
    room.heroes()
        .await
        .into_iter()
        .map(|hero| hero.user_id)
        .find(|id| id != me)
}

impl Account {
    /// Ob dieses Konto den Raum eines Chats kennt.
    pub fn knows_room(&self, chat: &str) -> bool {
        super::thread::ChatId::parse(chat).is_ok_and(|id| self.client.get_room(&id.room).is_some())
    }

    /// Der Bereich, dem ein Chat gehoert. `None` bei privaten und unbekannten.
    pub fn room_area(&self, chat: &str) -> Option<String> {
        let id = super::thread::ChatId::parse(chat).ok()?.room;
        let room = self.client.get_room(&id)?;
        area_of(&room).map(|(area, _)| area)
    }

    /// Wozu ein Raum gehoert, samt seinen Angaben. Fehlen sie noch, holt sie der
    /// Kern im Hintergrund und meldet dann eine Aenderung der Raeume.
    async fn area_room(&self, room: &Room) -> Option<AreaRoom> {
        let (area, mut kind) = area_of(room)?;
        if let AreaKind::Board(access, _) = &mut kind {
            // Der Raumtyp verspricht nur, hier zaehlt, wie der Raum wirklich ist.
            *access = match (room.join_rule(), room.encryption_state().is_encrypted()) {
                (Some(JoinRule::Public), false) => Access::Open,
                (Some(JoinRule::Public), true) => Access::Sealed,
                (Some(JoinRule::Knock), true) => Access::OnRequest,
                _ => Access::Closed,
            };
        }
        let can_moderate = match room.power_levels().await {
            Ok(levels) => levels.user_can_redact_event_of_other(room.own_user_id()),
            Err(_) => false,
        };
        // Bei einer Einladung nennt der Einladende die Angaben, sie zaehlen nicht.
        let is_founder = room.state() == RoomState::Joined
            && room.creators().is_some_and(|all| {
                all.iter().all(|id| id == room.own_user_id()) && !all.is_empty()
            });
        let waiting = if can_moderate && kind.is_on_request() {
            self.waiting(room).await
        } else {
            Vec::new()
        };
        let about = if room.state() == RoomState::Joined {
            self.about(room)
        } else {
            None
        };
        Some(AreaRoom {
            area,
            kind,
            topic: room.topic().unwrap_or_default(),
            address: room.canonical_alias().map(|a| a.to_string()),
            can_moderate,
            // Nicht `creators()`: Dort nennt der Gruender weitere selbst.
            creator: room.create_content().map(|c| c.creator.to_string()),
            is_founder,
            members: room.joined_members_count(),
            about,
            waiting,
        })
    }

    /// Wer auf eine Antwort der Aufsicht wartet. Kennt der Kern noch nicht alle
    /// Mitglieder, holt er sie im Hintergrund und meldet dann eine Aenderung.
    async fn waiting(&self, room: &Room) -> Vec<Waiting> {
        if !room.are_members_synced() {
            let (room, changed) = (room.clone(), self.room_changes.clone());
            tokio::spawn(async move {
                if room.sync_members().await.is_ok() && room.are_members_synced() {
                    let _ = changed.send(());
                }
            });
        }
        let Ok(members) = room.members_no_sync(RoomMemberships::KNOCK).await else {
            return Vec::new();
        };
        let mut waiting: Vec<_> = stream::iter(members)
            // Wen man blockiert hat, der soll auch hier nicht mehr auftauchen.
            .filter_map(|member| async move {
                let blocked = self.client.is_user_ignored(member.user_id()).await;
                (!blocked).then(|| Waiting {
                    user_id: member.user_id().to_string(),
                    name: member.name().to_owned(),
                    reason: member
                        .event()
                        .reason()
                        .map(|r| r.trim().chars().take(MAX_REASON).collect())
                        .unwrap_or_default(),
                })
            })
            .collect()
            .await;
        waiting.sort_by(|a, b| a.user_id.cmp(&b.user_id));
        waiting
    }

    /// Traegt nach, was nur Raeume von Plugins haben. Ihre Gespraeche sind
    /// nirgends als Direktchat vermerkt, deshalb fehlt ihnen sonst das Gegenueber.
    pub(super) async fn describe_area(&self, room: &Room, summary: &mut RoomSummary) {
        summary.area = self.area_room(room).await;
        match &summary.area {
            Some(area) if area.kind == AreaKind::Chat => {}
            Some(area) if area.kind == AreaKind::Group => {
                // Wer einlaedt, soll zu erkennen und zu blockieren sein.
                if room.state() == RoomState::Invited {
                    summary.peer = peer_of(room).await.map(|peer| peer.to_string());
                }
                return;
            }
            _ => return,
        }
        let peer = peer_of(room).await;
        summary.is_direct = true;
        summary.picture = people::room_picture(room, peer.as_deref()).await;
        if let Some(peer) = peer {
            summary.name = match room.get_member_no_sync(&peer).await {
                Ok(Some(member)) => member.name().to_owned(),
                _ => peer.localpart().to_owned(),
            };
            summary.peer = Some(peer.to_string());
        }
    }

    fn know_about(&self, room_id: &str, about: &str) {
        if let Ok(id) = RoomId::parse(room_id) {
            self.abouts.set(id, about.to_owned());
            let _ = self.room_changes.send(());
        }
    }

    fn about(&self, room: &Room) -> Option<String> {
        let id = room.room_id().to_owned();
        let mut known = self.abouts.known.lock().unwrap();
        if let Some(about) = known.get(&id) {
            return about.clone();
        }
        known.insert(id.clone(), None);
        drop(known);
        let (client, abouts, changed) = (
            self.client.clone(),
            self.abouts.clone(),
            self.room_changes.clone(),
        );
        tokio::spawn(async move {
            let mut about = load_about(&client, &id).await;
            if matches!(about, Ok(None)) {
                // Vielleicht legt ein anderes eigenes Geraet den Raum gerade an.
                tokio::time::sleep(NEW_ROOM_PAUSE).await;
                about = load_about(&client, &id).await;
            }
            let about = about.ok().map(|a| a.unwrap_or_else(|| "{}".to_owned()));
            let found = about.is_some();
            abouts.loaded(id, about);
            if found {
                let _ = changed.send(());
            }
        });
        None
    }

    /// Legt eine Tafel an. `kind` ist schon beim Suchen zu sehen.
    pub async fn create_board(
        &self,
        area: &str,
        kind: Option<&str>,
        access: Access,
        name: &str,
        topic: &str,
        about: &str,
    ) -> Result<PublicForum, CoreError> {
        if name.trim().is_empty() {
            return Err(CoreError::NameMissing);
        }
        let room_type = board_type(area, access, kind)?;
        let mut state = vec![about_event(about)?];
        if access != Access::Open {
            state.push(encryption());
            state.push(if access == Access::Closed {
                readable_from_invite()
            } else {
                history_visibility(HistoryVisibility::Joined)
            });
        }
        let board = if access == Access::Closed {
            let mut levels = channel_power_levels();
            // Sonst holte jedes Mitglied Fremde herein, die alles mitlesen.
            levels["invite"] = json!(MODERATOR);
            self.create_closed_room(room_type, name, topic, state, Vec::new(), levels)
                .await?
        } else {
            let mut levels = channel_power_levels();
            if access == Access::OnRequest {
                state.push(on_request());
                // Sonst holte jedes Mitglied Leute an der Aufsicht vorbei hinein.
                levels["invite"] = json!(MODERATOR);
            }
            self.create_public_room(room_type, name, topic, state, levels)
                .await?
        };
        self.know_about(&board.id, about);
        self.quiet_board(&board.id).await;
        Ok(board)
    }

    async fn create_closed_room(
        &self,
        room_type: RoomType,
        name: &str,
        topic: &str,
        initial_state: Vec<Raw<AnyInitialStateEvent>>,
        invite: Vec<OwnedUserId>,
        levels: Value,
    ) -> Result<PublicForum, CoreError> {
        let name = name.trim();
        if name.is_empty() {
            return Err(CoreError::NameMissing);
        }
        let mut creation = CreationContent::new();
        creation.room_type = Some(room_type);
        let mut request = CreateRoomRequest::new();
        request.creation_content = Some(Raw::new(&creation).map_err(CoreError::other)?);
        request.preset = Some(RoomPreset::PrivateChat);
        request.name = Some(name.to_owned());
        request.topic = Some(topic.trim().to_owned()).filter(|t| !t.is_empty());
        request.initial_state = initial_state;
        request.invite = invite;
        request.power_level_content_override = Some(
            Raw::new(&levels)
                .map_err(CoreError::other)?
                .cast_unchecked(),
        );
        let room = self
            .client
            .create_room(request)
            .await
            .map_err(CoreError::other)?;
        Ok(PublicForum {
            id: room.room_id().to_string(),
            address: String::new(),
            is_listed: false,
        })
    }

    /// Sucht Tafeln wie [`Account::find_forums`] Foren.
    pub async fn find_boards(
        &self,
        area: &str,
        kind: Option<&str>,
        query: &str,
        server: Option<&str>,
    ) -> Result<Vec<FoundBoard>, CoreError> {
        let types = [
            board_type(area, Access::Open, kind)?,
            board_type(area, Access::Sealed, kind)?,
        ];
        let found = self.find_public_rooms(&types, query, server).await?;
        Ok(found
            .into_iter()
            // Unverschluesselt gibt es Tafeln auf Anfrage nicht.
            .filter(|(found, room)| *found != types[0] || !room.on_request)
            .map(|(found, room)| FoundBoard {
                access: match (found == types[0], room.on_request) {
                    (true, _) => Access::Open,
                    (false, false) => Access::Sealed,
                    (false, true) => Access::OnRequest,
                },
                kind: kind.map(str::to_owned),
                room,
            })
            .collect())
    }

    pub async fn join_board(&self, room_id: &str, server: Option<&str>) -> Result<(), CoreError> {
        self.join_public_room(room_id, server).await?;
        self.quiet_board(room_id).await;
        Ok(())
    }

    /// Bittet die Aufsicht einer Tafel um Einlass. `reason` ist fuer den Server
    /// und alle Mitglieder lesbar.
    pub async fn ask_to_join(
        &self,
        room_id: &str,
        server: Option<&str>,
        reason: &str,
    ) -> Result<(), CoreError> {
        let id = RoomId::parse(room_id).map_err(|_| CoreError::RoomNotFound)?;
        let reason = reason.trim();
        if reason.chars().count() > MAX_REASON {
            return Err(CoreError::InvalidCard);
        }
        self.client
            .knock(
                id.into(),
                Some(reason.to_owned()).filter(|r| !r.is_empty()),
                server_name(server)?.into_iter().collect(),
            )
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Macht aus einer verschluesselten Tafel fuer alle eine auf Anfrage. Wer
    /// schon dabei ist, bleibt.
    pub async fn require_request(&self, room_id: &str) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let sealed = room.encryption_state().is_encrypted()
            && matches!(area_of(&room), Some((_, AreaKind::Board(..))));
        if !sealed {
            return Err(CoreError::InvalidArea);
        }
        // Erst die Tuer, dann das Recht: Scheitert das zweite, kommt trotzdem
        // niemand mehr von selbst hinein.
        room.privacy_settings()
            .update_join_rule(JoinRule::Knock)
            .await
            .map_err(CoreError::other)?;
        let mut changes = RoomPowerLevelChanges::new();
        changes.invite = Some(MODERATOR);
        room.apply_power_level_changes(changes)
            .await
            .map_err(CoreError::other)
    }

    /// Laesst in einer geschlossenen Tafel oder Gruppe nur noch die Aufsicht
    /// einladen. Raeume aus der Zeit vor dieser Regel erlauben es allen.
    pub async fn restrict_invites(&self, room_id: &str) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let closed = matches!(
            area_of(&room),
            Some((_, AreaKind::Board(Access::Closed, _) | AreaKind::Group))
        );
        if !closed {
            return Err(CoreError::InvalidArea);
        }
        let levels = room.power_levels().await.map_err(CoreError::other)?;
        if i64::from(levels.invite) >= MODERATOR {
            return Ok(());
        }
        let mut changes = RoomPowerLevelChanges::new();
        changes.invite = Some(MODERATOR);
        room.apply_power_level_changes(changes)
            .await
            .map_err(CoreError::other)
    }

    /// Eine neue Anzeige ist keine Nachricht an einen selbst.
    async fn quiet_board(&self, room_id: &str) {
        let _ = self.set_notify(room_id, Notify::Nothing).await;
    }

    /// Beginnt ein verschluesseltes Gespraech im Bereich `area` oder liefert das
    /// vorhandene mit derselben Person und denselben Angaben. Das zweite
    /// Ergebnis sagt, ob es neu ist.
    ///
    /// Es ist bewusst nicht als Direktchat vermerkt. Sonst faende ein privater
    /// Chat mit derselben Person diesen Raum.
    pub async fn start_area_chat(
        &self,
        area: &str,
        user_id: &str,
        about: &str,
    ) -> Result<(String, bool), CoreError> {
        let user_id = UserId::parse(user_id.trim()).map_err(|_| CoreError::InvalidUserId)?;
        if self.client.user_id() == Some(&*user_id) {
            return Err(CoreError::InvalidUserId);
        }
        let area = checked_area(area)?;
        let about_event = about_event(about)?;
        let wanted: Value = serde_json::from_str(about).map_err(CoreError::other)?;
        for room in self.client.joined_rooms() {
            if area_of(&room) != Some((area.to_owned(), AreaKind::Chat))
                || peer_of(&room).await.as_deref() != Some(&*user_id)
            {
                continue;
            }
            let found = match self.about(&room) {
                Some(found) => found,
                None => load_about(&self.client, room.room_id())
                    .await?
                    .unwrap_or_else(|| "{}".to_owned()),
            };
            if serde_json::from_str::<Value>(&found).ok().as_ref() == Some(&wanted) {
                return Ok((room.room_id().to_string(), false));
            }
        }
        let mut creation = CreationContent::new();
        creation.room_type = Some(room_type(area, &AreaKind::Chat));
        let mut request = CreateRoomRequest::new();
        request.creation_content = Some(Raw::new(&creation).map_err(CoreError::other)?);
        request.preset = Some(RoomPreset::TrustedPrivateChat);
        request.invite = vec![user_id];
        request.initial_state = vec![encryption(), about_event];
        let room = self
            .client
            .create_room(request)
            .await
            .map_err(CoreError::other)?;
        let id = room.room_id().to_string();
        self.know_about(&id, about);
        Ok((id, true))
    }

    /// Legt ein verschluesseltes Gespraech fuer mehrere an und laedt ein.
    pub async fn create_area_group(
        &self,
        area: &str,
        name: &str,
        about: &str,
        invite: &[String],
        members_invite: bool,
    ) -> Result<String, CoreError> {
        let room_type = room_type(checked_area(area)?, &AreaKind::Group);
        let state = vec![about_event(about)?, encryption(), readable_from_invite()];
        let invite = invite
            .iter()
            .map(|id| UserId::parse(id.trim()).map_err(|_| CoreError::InvalidUserId))
            .collect::<Result<_, _>>()?;
        // Alle duerfen anrufen, umbenennen nur die Aufsicht.
        let mut levels = channel_power_levels();
        // Sonst holte jeder Gast weitere herein, und die laesen mit, etwa
        // den genauen Treffpunkt.
        if !members_invite {
            levels["invite"] = json!(50);
        }
        let group = self
            .create_closed_room(room_type, name, "", state, invite, levels)
            .await?;
        self.know_about(&group.id, about);
        Ok(group.id)
    }

    /// Laedt ein Bild fuer eine Karte in diesem Raum hoch, ohne Aufnahmeort und
    /// andere Angaben. In verschluesselten Raeumen ist auch das Bild
    /// verschluesselt.
    pub async fn upload_card_image(
        &self,
        room_id: &str,
        bytes: &[u8],
        size: Option<(u32, u32)>,
    ) -> Result<CardImage, CoreError> {
        if bytes.len() > MAX_IMAGE_BYTES {
            return Err(CoreError::ImageTooLarge);
        }
        let (mime, bytes) = photo::cleaned(bytes).ok_or(CoreError::ImageNotReadable)?;
        let state = self
            .room(room_id)?
            .latest_encryption_state()
            .await
            .map_err(CoreError::other)?;
        let source = if state.is_encrypted() {
            let file = self
                .client
                .upload_encrypted_file(&mut Cursor::new(bytes))
                .await
                .map_err(CoreError::other)?;
            MediaSource::Encrypted(Box::new(file))
        } else {
            let mime = mime.parse().map_err(CoreError::other)?;
            let media = self.client.media();
            let upload = media
                .upload(&mime, bytes, None)
                .await
                .map_err(CoreError::other)?;
            MediaSource::Plain(upload.content_uri)
        };
        Ok(CardImage {
            source: serde_json::to_string(&source).map_err(CoreError::other)?,
            width: size.map(|(w, _)| w),
            height: size.map(|(_, h)| h),
        })
    }

    /// Laedt das Bild einer Karte, mit `preview` verkleinert, wo der Server das
    /// kann.
    pub async fn card_image(&self, source: &str, preview: bool) -> Result<Vec<u8>, CoreError> {
        let source: MediaSource =
            serde_json::from_str(source).map_err(|_| CoreError::ImageNotReadable)?;
        let side = UInt::from(800u32);
        let format = match source {
            MediaSource::Plain(_) if preview => {
                MediaFormat::Thumbnail(MediaThumbnailSettings::new(side, side))
            }
            _ => MediaFormat::File,
        };
        self.client
            .media()
            .get_media_content(&MediaRequestParameters { source, format }, true)
            .await
            .map_err(CoreError::other)
    }

    /// Laedt eine Aufnahme fuer eine Karte hoch, immer verschluesselt. Wo Karten
    /// offen stehen, geht es nicht: Die Aufnahme waere dort fuer alle hoerbar.
    pub async fn upload_card_sound(
        &self,
        room_id: &str,
        bytes: &[u8],
    ) -> Result<String, CoreError> {
        if bytes.len() > MAX_SOUND_BYTES {
            return Err(CoreError::SoundTooLarge);
        }
        if !is_sound(bytes) {
            return Err(CoreError::SoundNotReadable);
        }
        let state = self
            .room(room_id)?
            .latest_encryption_state()
            .await
            .map_err(CoreError::other)?;
        if !state.is_encrypted() {
            return Err(CoreError::SoundNeedsEncryption);
        }
        let file = self
            .client
            .upload_encrypted_file(&mut Cursor::new(bytes))
            .await
            .map_err(CoreError::other)?;
        serde_json::to_string(&MediaSource::Encrypted(Box::new(file))).map_err(CoreError::other)
    }

    /// Laedt die Aufnahme einer Karte. `source` nennt der Absender: Es zaehlt nur
    /// Verschluesseltes, und heraus kommt nur, was eine Aufnahme ist.
    pub async fn card_sound(&self, source: &str) -> Result<Vec<u8>, CoreError> {
        let source: MediaSource =
            serde_json::from_str(source).map_err(|_| CoreError::SoundNotReadable)?;
        if matches!(source, MediaSource::Plain(_)) {
            return Err(CoreError::SoundNotReadable);
        }
        let format = MediaFormat::File;
        let bytes = self
            .client
            .media()
            .get_media_content(&MediaRequestParameters { source, format }, true)
            .await
            .map_err(CoreError::other)?;
        if bytes.len() > MAX_SOUND_BYTES {
            return Err(CoreError::SoundTooLarge);
        }
        if !is_sound(&bytes) {
            return Err(CoreError::SoundNotReadable);
        }
        Ok(bytes)
    }

    /// Stellt eine Karte in einen Raum ihres Bereichs. `text` lesen Clients, die
    /// das Plugin nicht kennen.
    pub async fn post_card(&self, room_id: &str, card: Card, text: &str) -> Result<(), CoreError> {
        self.own_area(room_id, &card.area).await?;
        let card = self.with_sealed_images(room_id, card).await?;
        self.send_raw_message(room_id, &content(card, text)?).await
    }

    /// Ersetzt eine eigene Karte.
    pub async fn edit_card(
        &self,
        room_id: &str,
        event_id: &str,
        card: Card,
        text: &str,
    ) -> Result<(), CoreError> {
        self.own_area(room_id, &card.area).await?;
        let timeline = self.timeline(room_id).await?;
        let card = self.with_sealed_images(room_id, card).await?;
        let content = content(card, text)?;
        let event_id = match EventId::parse(event_id) {
            Ok(id) => id,
            Err(_) => match own_item(&timeline, event_id).await {
                Some(TimelineEventItemId::EventId(id)) => id,
                Some(TimelineEventItemId::TransactionId(id)) => {
                    // Noch nicht gesendet: Dann geht gleich die neue Fassung hinaus.
                    let raw = Raw::new(&content).map_err(CoreError::other)?;
                    let handle = unsent::handle(timeline.room(), &id)
                        .await
                        .ok_or(CoreError::MessageNotFound)?;
                    let replaced = handle
                        .edit_raw(raw.cast_unchecked(), "m.room.message".to_owned())
                        .await
                        .map_err(CoreError::other)?;
                    return replaced.then_some(()).ok_or(CoreError::MessageNotFound);
                }
                None => return Err(CoreError::MessageNotFound),
            },
        };
        timeline
            .item_by_event_id(&event_id)
            .await
            .filter(|item| item.is_own())
            .ok_or(CoreError::MessageNotFound)?;
        let mut edit = content.clone();
        edit["body"] = format!("* {}", text.trim()).into();
        edit["m.new_content"] = content;
        edit["m.relates_to"] = json!({ "rel_type": "m.replace", "event_id": event_id });
        self.send_raw_message(room_id, &edit).await
    }

    /// Uebernimmt ein Plugin ein offenes Bild in einen verschluesselten Raum,
    /// kommt es dort verschluesselt an.
    async fn with_sealed_images(&self, room_id: &str, mut card: Card) -> Result<Card, CoreError> {
        if card.images.len() > MAX_IMAGES || card.images.iter().all(CardImage::is_sealed) {
            return Ok(card);
        }
        let state = self
            .room(room_id)?
            .latest_encryption_state()
            .await
            .map_err(CoreError::other)?;
        if !state.is_encrypted() {
            return Ok(card);
        }
        for image in card.images.iter_mut().filter(|i| !i.is_sealed()) {
            let bytes = self.card_image(&image.source, false).await?;
            let size = image.width.zip(image.height);
            *image = self.upload_card_image(room_id, &bytes, size).await?;
        }
        Ok(card)
    }

    async fn own_area(&self, room_id: &str, area: &str) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        // Ein eben angelegter Raum kennt seinen Typ erst nach dem Abgleich.
        for _ in 0..100 {
            if room.room_type().is_some() {
                break;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        match area_of(&room) {
            Some((found, _)) if found == area => Ok(()),
            _ => Err(CoreError::RoomNotFound),
        }
    }

    /// Schickt einer Person ein Zeichen, verschluesselt an alle ihre Geraete.
    pub async fn send_signal(
        &self,
        area: &str,
        user_id: &str,
        kind: &str,
        data: &str,
    ) -> Result<(), CoreError> {
        let user_id = UserId::parse(user_id.trim()).map_err(|_| CoreError::InvalidUserId)?;
        if !valid_name(kind, MAX_KIND) || !valid_data(data) {
            return Err(CoreError::InvalidCard);
        }
        let content = SignalContent {
            id: TransactionId::new().to_string(),
            area: checked_area(area)?.to_owned(),
            kind: kind.to_owned(),
            data: data.to_owned(),
        };
        let encryption = self.client.encryption();
        // Von Fremden sind die Geraete noch nicht bekannt.
        encryption
            .request_user_identity(&user_id)
            .await
            .map_err(CoreError::other)?;
        let devices = encryption
            .get_user_devices(&user_id)
            .await
            .map_err(CoreError::other)?;
        let devices: Vec<Device> = devices.devices().collect();
        if devices.is_empty() {
            return Err(CoreError::NotReachable);
        }
        let raw: Raw<AnyToDeviceEventContent> = Raw::new(&content)
            .map_err(CoreError::other)?
            .cast_unchecked();
        let failed = encryption
            .encrypt_and_send_raw_to_device(
                devices.iter().collect(),
                SIGNAL_EVENT,
                raw,
                CollectStrategy::AllDevices,
            )
            .await
            .map_err(CoreError::other)?;
        if failed.len() == devices.len() {
            return Err(CoreError::NotReachable);
        }
        Ok(())
    }

    /// Alle aufbewahrten Zeichen eines Bereichs, aelteste zuerst.
    pub async fn signals(&self, area: &str) -> Result<Vec<Signal>, CoreError> {
        let mut signals = read_signals(&self.client, checked_area(area)?).await?;
        // Wen man blockiert, dessen Zeichen verschwinden auch nachtraeglich.
        let blocked = self.client.subscribe_to_ignore_user_list_changes().get();
        signals.retain(|s| !blocked.iter().any(|b| b.as_str() == s.sender));
        Ok(signals)
    }

    pub async fn forget_signal(&self, area: &str, id: &str) -> Result<(), CoreError> {
        let area = checked_area(area)?;
        let _guard = self.signals.lock.lock().await;
        let mut signals = read_signals(&self.client, area).await?;
        signals.retain(|s| s.id != id);
        write_value(&self.client, &signals_key(area), &signals).await?;
        let _ = self.signals.changed.send(area.to_owned());
        Ok(())
    }

    /// Nennt den Bereich, sobald sich an seinen Zeichen etwas aendert.
    pub fn signal_updates(&self) -> impl Stream<Item = String> + use<> {
        use broadcast::error::RecvError;
        futures_util::stream::unfold(self.signals.changed.subscribe(), |mut changed| async move {
            loop {
                match changed.recv().await {
                    Ok(area) => return Some((area, changed)),
                    Err(RecvError::Lagged(_)) => continue,
                    Err(RecvError::Closed) => return None,
                }
            }
        })
    }

    /// Liest, was ein Plugin auf diesem Geraet abgelegt hat, als JSON.
    pub async fn area_value(&self, area: &str, key: &str) -> Result<Option<String>, CoreError> {
        let value = self
            .client
            .state_store()
            .get_custom_value(&value_key(checked_area(area)?, key))
            .await
            .map_err(|_| CoreError::Store)?;
        Ok(value
            .and_then(|v| String::from_utf8(v).ok())
            .filter(|v| !v.is_empty()))
    }

    pub async fn set_area_value(
        &self,
        area: &str,
        key: &str,
        value: Option<&str>,
    ) -> Result<(), CoreError> {
        let key = value_key(checked_area(area)?, key);
        let store = self.client.state_store();
        match value {
            Some(value) => store.set_custom_value_no_read(&key, value.into()).await,
            None => store.remove_custom_value(&key).await.map(|_| ()),
        }
        .map_err(|_| CoreError::Store)
    }
}

async fn load_about(
    client: &Client,
    room_id: &matrix_sdk::ruma::RoomId,
) -> Result<Option<String>, CoreError> {
    let request = StateRequest::new(
        room_id.to_owned(),
        StateEventType::from(ABOUT_EVENT),
        String::new(),
    );
    let content = match client.send(request).await {
        Ok(response) => serde_json::from_str(response.event_or_content.get()).ok(),
        Err(e) if e.client_api_error_kind() == Some(&ErrorKind::NotFound) => None,
        Err(e) => return Err(CoreError::other(e)),
    };
    Ok(content.as_ref().and_then(about_of))
}

fn signals_key(area: &str) -> Vec<u8> {
    format!("app.simul.area.signals/{area}").into_bytes()
}

/// Bereichsnamen enthalten keinen Schraegstrich, deshalb kommt kein Plugin an
/// die Ablage eines anderen.
fn value_key(area: &str, key: &str) -> Vec<u8> {
    format!("app.simul.area.value/{area}/{key}").into_bytes()
}

async fn read_signals(client: &Client, area: &str) -> Result<Vec<Signal>, CoreError> {
    let value = client
        .state_store()
        .get_custom_value(&signals_key(area))
        .await
        .map_err(|_| CoreError::Store)?;
    Ok(value
        .and_then(|v| serde_json::from_slice(&v).ok())
        .unwrap_or_default())
}

pub(super) async fn write_value(
    client: &Client,
    key: &[u8],
    value: &impl Serialize,
) -> Result<(), CoreError> {
    let value = serde_json::to_vec(value).map_err(CoreError::other)?;
    client
        .state_store()
        .set_custom_value_no_read(key, value)
        .await
        .map_err(|_| CoreError::Store)
}

/// Nimmt Zeichen an und legt sie ab.
pub(super) struct SignalInbox {
    changed: broadcast::Sender<String>,
    /// Haelt Lesen und Schreiben der Ablage zusammen.
    lock: std::sync::Arc<Mutex<()>>,
    listener: JoinHandle<()>,
}

impl SignalInbox {
    pub(super) fn start(client: &Client) -> Self {
        let (changed, _) = broadcast::channel(32);
        let lock = std::sync::Arc::new(Mutex::new(()));
        let messages = client
            .subscribe_to_custom_to_device_messages(vec![ToDeviceEventType::from(SIGNAL_EVENT)]);
        let listener = tokio::spawn({
            let (client, changed, lock) = (client.clone(), changed.clone(), lock.clone());
            async move {
                let mut messages = Box::pin(messages);
                while let Some(message) = messages.next().await {
                    let (Some(info), Ok(Some(content))) = (
                        &message.encryption_info,
                        message.raw.get_field::<SignalContent>("content"),
                    ) else {
                        continue;
                    };
                    let _guard = lock.lock().await;
                    if let Some(area) = receive(&client, info, content).await {
                        let _ = changed.send(area);
                    }
                }
            }
        });
        Self {
            changed,
            lock,
            listener,
        }
    }

    pub(super) fn stop(&self) {
        self.listener.abort();
    }
}

/// Prueft ein Zeichen und legt es ab. Liefert dann seinen Bereich.
async fn receive(client: &Client, info: &EncryptionInfo, content: SignalContent) -> Option<String> {
    let valid = valid_name(&content.area, MAX_AREA)
        && valid_name(&content.kind, MAX_KIND)
        && valid_data(&content.data)
        && content.id.len() <= 255;
    if !valid || client.is_user_ignored(&info.sender).await || !is_from_sender(client, info).await {
        return None;
    }
    let signals = read_signals(client, &content.area).await.ok()?;
    let signal = Signal {
        id: content.id,
        sender: info.sender.to_string(),
        kind: content.kind,
        data: content.data,
        received_ms: MilliSecondsSinceUnixEpoch::now().get().into(),
    };
    let signals = with_signal(signals, signal)?;
    write_value(client, &signals_key(&content.area), &signals)
        .await
        .ok()?;
    Some(content.area)
}

/// Haengt ein Zeichen an und haelt die Grenzen ein. `None`: schon bekannt.
fn with_signal(mut signals: Vec<Signal>, signal: Signal) -> Option<Vec<Signal>> {
    if signals
        .iter()
        .any(|s| s.id == signal.id && s.sender == signal.sender)
    {
        return None;
    }
    let same = |s: &Signal| s.sender == signal.sender;
    if signals.iter().filter(|s| same(s)).count() >= MAX_SIGNALS_PER_SENDER {
        let oldest = signals.iter().position(same)?;
        signals.remove(oldest);
    }
    signals.push(signal);
    let extra = signals.len().saturating_sub(MAX_SIGNALS);
    signals.drain(..extra);
    Some(signals)
}

/// Wer sendet, behauptet die Nachricht. Belegt ist nur der Schluessel, mit dem
/// sie verschluesselt ist; er muss zu einem Geraet dieser Person gehoeren.
pub(super) async fn is_from_sender(client: &Client, info: &EncryptionInfo) -> bool {
    let AlgorithmInfo::OlmV1Curve25519AesSha2 {
        curve25519_public_key_base64: key,
    } = &info.algorithm_info
    else {
        return false;
    };
    let encryption = client.encryption();
    for attempt in 0..2 {
        if attempt > 0 {
            // Das Geraet eines Fremden ist beim ersten Mal noch unbekannt.
            tokio::time::sleep(Duration::from_millis(500)).await;
            if encryption
                .request_user_identity(&info.sender)
                .await
                .is_err()
            {
                return false;
            }
        }
        let Ok(devices) = encryption.get_user_devices(&info.sender).await else {
            return false;
        };
        if devices
            .devices()
            .any(|d| d.curve25519_key().is_some_and(|k| k.to_base64() == *key))
        {
            return true;
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn angaben_eines_neuen_raums_bleiben() {
        let abouts = Abouts::default();
        let id = RoomId::parse("!a:example.org").unwrap();
        let known = || abouts.known.lock().unwrap().get(&id).cloned();
        abouts.known.lock().unwrap().insert(id.clone(), None);
        abouts.loaded(id.clone(), None);
        assert_eq!(known(), None);
        // Eine zu fruehe Antwort zaehlt nicht, egal wann sie eintrifft.
        abouts.loaded(id.clone(), Some("{}".to_owned()));
        abouts.set(id.clone(), r#"{"v":1}"#.to_owned());
        abouts.loaded(id.clone(), Some("{}".to_owned()));
        assert_eq!(known(), Some(Some(r#"{"v":1}"#.to_owned())));
    }

    fn card() -> Card {
        Card {
            area: "market".to_owned(),
            kind: "listing".to_owned(),
            data: r#"{"price":12.5}"#.to_owned(),
            images: vec![CardImage {
                source: r#"{"url":"mxc://a.org/b"}"#.to_owned(),
                width: Some(3),
                height: None,
            }],
        }
    }

    fn event(content: Value) -> Raw<Value> {
        Raw::new(&json!({ "content": content })).unwrap()
    }

    #[test]
    fn raumtypen_nennen_bereich_und_art() {
        for kind in [
            AreaKind::Board(Access::Open, None),
            AreaKind::Board(Access::Sealed, Some("ernst".to_owned())),
            AreaKind::Board(Access::Closed, None),
            AreaKind::Chat,
            AreaKind::Group,
        ] {
            let name = room_type("mein-markt2", &kind);
            assert_eq!(parse_type(name.as_str()), Some(("mein-markt2", kind)));
        }
        for odd in [
            "app.simul.forum",
            "app.simul.area.market",
            "app.simul.area.market.other",
            "app.simul.area.A.chat",
            "app.simul.area..chat",
            "app.simul.area.a.b.chat",
            "app.simul.area.a.chat.x",
            "app.simul.area.a.group.x",
            "app.simul.area.a.board.",
            "app.simul.area.a.board.x.y",
        ] {
            assert_eq!(parse_type(odd), None, "{odd}");
        }
    }

    #[test]
    fn karte_hin_und_zurueck() {
        let sent = content(card(), " Fahrrad ").unwrap();
        assert_eq!(sent["body"], "Fahrrad");
        assert_eq!(describe(&event(sent.clone()), None), Some(card()));
        let mut newer = card();
        newer.data = r#"{"price":10}"#.to_owned();
        newer.images.clear();
        let edit = event(json!({ "m.new_content": content(newer.clone(), "x").unwrap() }));
        assert_eq!(describe(&event(sent.clone()), Some(&edit)), Some(newer));
        // Ein Client ohne Karten bearbeitet nur den Text.
        let edit = event(json!({ "m.new_content": { "body": "x" } }));
        assert_eq!(describe(&event(sent), Some(&edit)), Some(card()));
    }

    #[test]
    fn fremde_und_eigene_angaben_werden_geprueft() {
        let read = |field| describe(&event(json!({ "body": "x", FIELD: field })), None);
        let good = json!({ "v": 1, "area": "a", "kind": "k", "data": "{}" });
        assert!(read(good.clone()).is_some());
        for (key, value) in [
            ("v", json!(2)),
            ("area", json!("A b")),
            ("kind", json!("")),
            ("data", json!("[]")),
            ("data", json!("kaputt")),
            ("data", json!({})),
        ] {
            let mut bad = good.clone();
            bad[key] = value;
            assert_eq!(read(bad), None, "{key}");
        }
        let mut images = good;
        images["images"] =
            json!([{ "source": { "url": 5 } }, { "source": { "url": "mxc://a/b" } }]);
        assert_eq!(read(images).unwrap().images.len(), 1);

        let mut mixed = card();
        let file = json!({ "file": {
            "v": "v2", "url": "mxc://a.org/c", "iv": "w+sE15fzSc0AAAAAAAAAAA",
            "hashes": { "sha256": "fdSLu/YkRx3Wyh3KQabP3rd6+SFiKg5lsJZQHtkSAYA" },
            "key": { "kty": "oct", "key_ops": ["encrypt", "decrypt"], "alg": "A256CTR",
                "k": "aWF6-32KGYaC3A_FEUCk1Bt0JA37zP0wrStgmdCaW-0", "ext": true },
        } });
        mixed.images.push(CardImage {
            source: file.to_string(),
            width: None,
            height: None,
        });
        mixed.only_sealed_images();
        assert_eq!(mixed.images.len(), 1);
        assert!(mixed.images[0].source.contains("mxc://a.org/c"));

        assert!(content(card(), " ").is_err());
        let mut big = card();
        big.data = format!(r#"{{"a":"{}"}}"#, "x".repeat(MAX_DATA));
        assert!(content(big, "x").is_err());
    }

    #[test]
    fn angaben_eines_raums() {
        assert_eq!(
            about_of(&about_content(r#"{"a":1}"#)).unwrap(),
            r#"{"a":1}"#
        );
        assert_eq!(about_of(&json!({ "v": 1, "data": "x" })), None);
        assert_eq!(about_of(&json!({})), None);
    }

    #[test]
    fn zeichen_verdraengen_einander_nicht() {
        let signal = |sender: &str, id: usize| Signal {
            id: id.to_string(),
            sender: sender.to_owned(),
            kind: "like".to_owned(),
            data: "{}".to_owned(),
            received_ms: 0,
        };
        let mut signals = vec![signal("anna", 0)];
        for id in 0..100 {
            signals = with_signal(signals, signal("laut", id)).unwrap();
        }
        assert_eq!(signals.len(), 1 + MAX_SIGNALS_PER_SENDER);
        assert_eq!(signals[0].sender, "anna");
        assert_eq!(signals.last().unwrap().id, "99");
        assert!(with_signal(signals, signal("laut", 99)).is_none());
        let mut many = Vec::new();
        for id in 0..=MAX_SIGNALS {
            many = with_signal(many, signal(&format!("p{id}"), id)).unwrap();
        }
        assert_eq!((many.len(), many[0].id.as_str()), (MAX_SIGNALS, "1"));
    }
}
