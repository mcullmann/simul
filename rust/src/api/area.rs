//! Bereiche der Plugins fuer die Oberflaeche.

use std::time::Duration;

use futures_util::StreamExt;

use crate::slots::{for_area, for_room, slot_for_area};
use crate::{core, frb_generated::StreamSink};

fn text(error: core::CoreError) -> String {
    error.to_string()
}

/// Wer eine Tafel finden und lesen kann.
pub enum BoardAccessInfo {
    Open,
    Sealed,
    OnRequest,
    Closed,
}

/// Wozu ein Raum im Bereich eines Plugins dient.
pub struct AreaRoomInfo {
    /// Name des Plugins.
    pub area: String,
    /// Nur bei Tafeln. Fehlt sie, ist es ein Gespraech.
    pub access: Option<BoardAccessInfo>,
    /// Ein Gespraech fuer mehrere.
    pub is_group: bool,
    /// Die Art, die das Plugin einer Tafel gibt.
    pub board_kind: Option<String>,
    pub topic: String,
    pub address: Option<String>,
    pub members: u64,
    /// Wer den Raum angelegt hat, vom Server geprueft.
    pub creator: Option<String>,
    pub can_moderate: bool,
    /// Das eigene Konto hat den Raum angelegt.
    pub is_founder: bool,
    /// JSON vom Anlegen. Fehlt, solange es nicht geladen ist.
    pub about: Option<String>,
    /// Wer hinein will. Nur fuer die Aufsicht.
    pub waiting: Vec<WaitingInfo>,
}

/// Jemand, der bei einer Tafel angefragt hat.
pub struct WaitingInfo {
    pub user_id: String,
    pub name: String,
    pub reason: String,
}

pub struct BoardInfo {
    pub id: String,
    pub name: String,
    pub topic: String,
    pub members: u64,
    pub is_joined: bool,
    /// Die eigene Anfrage ist noch offen.
    pub is_asked: bool,
    pub access: BoardAccessInfo,
    pub kind: Option<String>,
    /// Ueber diesen Server geht der Beitritt.
    pub server: Option<String>,
}

pub struct NewBoardInfo {
    pub id: String,
    /// Leer bei geschlossenen Tafeln.
    pub address: String,
    /// Ob der Server sie im Verzeichnis fuehrt.
    pub is_listed: bool,
}

pub struct AreaChatInfo {
    pub id: String,
    /// Eben angelegt statt schon vorhanden.
    pub is_new: bool,
}

pub struct CardImageInfo {
    pub source: String,
    pub width: Option<u32>,
    pub height: Option<u32>,
}

/// Eine Karte eines Plugins.
pub struct CardInfo {
    pub area: String,
    pub kind: String,
    /// JSON-Objekt.
    pub data: String,
    pub images: Vec<CardImageInfo>,
}

pub struct SignalInfo {
    pub id: String,
    pub sender: String,
    pub kind: String,
    /// JSON-Objekt.
    pub data: String,
    pub received_ms: u64,
}

pub struct PlaceInfo {
    pub postcode: String,
    pub name: String,
    pub region: Option<String>,
    pub country: String,
    pub lat: f64,
    pub lon: f64,
}

impl From<core::Access> for BoardAccessInfo {
    fn from(access: core::Access) -> Self {
        match access {
            core::Access::Open => Self::Open,
            core::Access::Sealed => Self::Sealed,
            core::Access::OnRequest => Self::OnRequest,
            core::Access::Closed => Self::Closed,
        }
    }
}

impl From<BoardAccessInfo> for core::Access {
    fn from(access: BoardAccessInfo) -> Self {
        match access {
            BoardAccessInfo::Open => Self::Open,
            BoardAccessInfo::Sealed => Self::Sealed,
            BoardAccessInfo::OnRequest => Self::OnRequest,
            BoardAccessInfo::Closed => Self::Closed,
        }
    }
}

impl From<core::AreaRoom> for AreaRoomInfo {
    fn from(room: core::AreaRoom) -> Self {
        let is_group = room.kind == core::AreaKind::Group;
        let (access, board_kind) = match room.kind {
            core::AreaKind::Board(access, kind) => (Some(access.into()), kind),
            core::AreaKind::Chat | core::AreaKind::Group => (None, None),
        };
        Self {
            area: room.area,
            access,
            is_group,
            board_kind,
            topic: room.topic,
            address: room.address,
            members: room.members,
            creator: room.creator,
            can_moderate: room.can_moderate,
            is_founder: room.is_founder,
            about: room.about,
            waiting: room
                .waiting
                .into_iter()
                .map(|w| WaitingInfo {
                    user_id: w.user_id,
                    name: w.name,
                    reason: w.reason,
                })
                .collect(),
        }
    }
}

impl From<core::FoundBoard> for BoardInfo {
    fn from(board: core::FoundBoard) -> Self {
        Self {
            id: board.room.id,
            name: board.room.name,
            topic: board.room.about,
            members: board.room.members,
            is_joined: board.room.is_joined,
            is_asked: board.room.is_asked,
            access: board.access.into(),
            kind: board.kind,
            server: board.room.server,
        }
    }
}

impl From<core::CardImage> for CardImageInfo {
    fn from(image: core::CardImage) -> Self {
        Self {
            source: image.source,
            width: image.width,
            height: image.height,
        }
    }
}

impl From<core::Card> for CardInfo {
    fn from(card: core::Card) -> Self {
        Self {
            area: card.area,
            kind: card.kind,
            data: card.data,
            images: card.images.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<CardInfo> for core::Card {
    fn from(card: CardInfo) -> Self {
        let image = |i: CardImageInfo| core::CardImage {
            source: i.source,
            width: i.width,
            height: i.height,
        };
        Self {
            area: card.area,
            kind: card.kind,
            data: card.data,
            images: card.images.into_iter().map(image).collect(),
        }
    }
}

impl From<core::Signal> for SignalInfo {
    fn from(signal: core::Signal) -> Self {
        Self {
            id: signal.id,
            sender: signal.sender,
            kind: signal.kind,
            data: signal.data,
            received_ms: signal.received_ms,
        }
    }
}

impl From<core::Place> for PlaceInfo {
    fn from(place: core::Place) -> Self {
        Self {
            postcode: place.postcode,
            name: place.name,
            region: place.region,
            country: place.country,
            lat: place.lat,
            lon: place.lon,
        }
    }
}

pub async fn create_board(
    area: String,
    kind: Option<String>,
    access: BoardAccessInfo,
    name: String,
    topic: String,
    about: String,
) -> Result<NewBoardInfo, String> {
    let board = for_area(&area)
        .await?
        .create_board(&area, kind.as_deref(), access.into(), &name, &topic, &about)
        .await
        .map_err(text)?;
    Ok(NewBoardInfo {
        id: board.id,
        address: board.address,
        is_listed: board.is_listed,
    })
}

pub async fn find_boards(
    area: String,
    kind: Option<String>,
    query: String,
    server: Option<String>,
) -> Result<Vec<BoardInfo>, String> {
    let found = for_area(&area)
        .await?
        .find_boards(&area, kind.as_deref(), &query, server.as_deref())
        .await
        .map_err(text)?;
    Ok(found.into_iter().map(Into::into).collect())
}

pub async fn join_board(
    area: String,
    room_id: String,
    server: Option<String>,
) -> Result<(), String> {
    for_area(&area)
        .await?
        .join_board(&room_id, server.as_deref())
        .await
        .map_err(text)
}

/// Bittet um Einlass auf eine Tafel.
pub async fn ask_to_join(
    area: String,
    room_id: String,
    server: Option<String>,
    reason: String,
) -> Result<(), String> {
    for_area(&area)
        .await?
        .ask_to_join(&room_id, server.as_deref(), &reason)
        .await
        .map_err(text)
}

/// Laesst auf eine Tafel nur noch, wer angefragt hat.
pub async fn require_request(room_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .require_request(&room_id)
        .await
        .map_err(text)
}

/// Laesst in eine geschlossene Tafel oder Gruppe nur noch die Aufsicht einladen.
pub async fn restrict_invites(room_id: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .restrict_invites(&room_id)
        .await
        .map_err(text)
}

pub async fn start_area_chat(
    area: String,
    user_id: String,
    about: String,
) -> Result<AreaChatInfo, String> {
    let (id, is_new) = for_area(&area)
        .await?
        .start_area_chat(&area, &user_id, &about)
        .await
        .map_err(text)?;
    Ok(AreaChatInfo { id, is_new })
}

pub async fn create_area_group(
    area: String,
    name: String,
    about: String,
    invite: Vec<String>,
    members_invite: bool,
) -> Result<String, String> {
    for_area(&area)
        .await?
        .create_area_group(&area, &name, &about, &invite, members_invite)
        .await
        .map_err(text)
}

pub async fn upload_card_image(
    room_id: String,
    bytes: Vec<u8>,
    width: Option<u32>,
    height: Option<u32>,
) -> Result<CardImageInfo, String> {
    for_room(&room_id)
        .await?
        .upload_card_image(&room_id, &bytes, width.zip(height))
        .await
        .map(Into::into)
        .map_err(text)
}

pub async fn card_image(area: String, source: String, preview: bool) -> Result<Vec<u8>, String> {
    for_area(&area)
        .await?
        .card_image(&source, preview)
        .await
        .map_err(text)
}

pub async fn upload_card_sound(room_id: String, bytes: Vec<u8>) -> Result<String, String> {
    for_room(&room_id)
        .await?
        .upload_card_sound(&room_id, &bytes)
        .await
        .map_err(text)
}

pub async fn card_sound(area: String, source: String) -> Result<Vec<u8>, String> {
    for_area(&area)
        .await?
        .card_sound(&source)
        .await
        .map_err(text)
}

pub async fn post_card(room_id: String, card: CardInfo, body: String) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .post_card(&room_id, card.into(), &body)
        .await
        .map_err(text)
}

pub async fn edit_card(
    room_id: String,
    event_id: String,
    card: CardInfo,
    body: String,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .edit_card(&room_id, &event_id, card.into(), &body)
        .await
        .map_err(text)
}

pub async fn send_signal(
    area: String,
    user_id: String,
    kind: String,
    data: String,
) -> Result<(), String> {
    for_area(&area)
        .await?
        .send_signal(&area, &user_id, &kind, &data)
        .await
        .map_err(text)
}

pub async fn forget_signal(area: String, id: String) -> Result<(), String> {
    for_area(&area)
        .await?
        .forget_signal(&area, &id)
        .await
        .map_err(text)
}

/// Die Zeichen eines Bereichs, bei jeder Aenderung neu.
pub async fn watch_signals(area: String, sink: StreamSink<Vec<SignalInfo>>) -> Result<(), String> {
    let slot = slot_for_area(&area).await?;
    let (account, mut shutdown) = (slot.account.clone(), slot.shutdown.clone());
    let mut updates = Box::pin(account.signal_updates());
    loop {
        let signals = account.signals(&area).await.map_err(text)?;
        if sink
            .add(signals.into_iter().map(Into::into).collect())
            .is_err()
        {
            return Ok(());
        }
        loop {
            tokio::select! {
                _ = shutdown.changed() => return Ok(()),
                update = updates.next() => match update {
                    Some(changed) if changed == area => break,
                    Some(_) => {}
                    None => return Ok(()),
                },
                // Wer inzwischen blockiert ist, soll nicht stehen bleiben.
                _ = tokio::time::sleep(Duration::from_secs(60)) => break,
            }
        }
    }
}

pub async fn area_value(area: String, key: String) -> Result<Option<String>, String> {
    for_area(&area)
        .await?
        .area_value(&area, &key)
        .await
        .map_err(text)
}

pub async fn set_area_value(
    area: String,
    key: String,
    value: Option<String>,
) -> Result<(), String> {
    for_area(&area)
        .await?
        .set_area_value(&area, &key, value.as_deref())
        .await
        .map_err(text)
}

/// Orte zu einem Namen oder einer Postleitzahl, ohne Netz.
pub fn places(query: String) -> Vec<PlaceInfo> {
    core::places(&query).into_iter().map(Into::into).collect()
}
