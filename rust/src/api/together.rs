//! Gemeinsames im Chat und offene Tueren fuer die Oberflaeche.

use std::time::Duration;

use futures_util::StreamExt;

use crate::{
    core,
    frb_generated::StreamSink,
    slots::{account, slot, Slot},
};

fn text(error: core::CoreError) -> String {
    error.to_string()
}

/// Eine Karte, an der alle im Chat gemeinsam etwas tun.
pub struct TogetherInfo {
    /// Welches Programm sie versteht.
    pub kind: String,
    pub title: String,
    /// JSON-Objekt. Fehlt, solange die Karte versiegelt ist.
    pub data: Option<String>,
    /// Vorher bleibt der Inhalt verborgen.
    pub opens_ms: Option<u64>,
}

/// Ein Zug zu einer Karte.
pub struct MoveInfo {
    pub id: String,
    pub sender: String,
    /// Zeit des Servers, vor dem Senden die dieses Geraets.
    pub at_ms: u64,
    /// JSON-Objekt. Fehlt, solange die Karte versiegelt ist.
    pub data: Option<String>,
    pub sent: bool,
}

pub struct MovesInfo {
    /// In der Reihenfolge, die fuer alle gilt, noch nicht gesendete zuletzt.
    pub moves: Vec<MoveInfo>,
    /// Der Server hat alles geliefert.
    pub complete: bool,
    /// Zuege, die dieses Geraet nicht entschluesseln kann.
    pub unreadable: u32,
}

/// Ein Brief oder eine Zeitkapsel.
pub struct LetterInfo {
    pub room_id: String,
    pub event_id: String,
    pub sender: String,
    pub is_own: bool,
    pub sent_ms: u64,
    pub card: TogetherInfo,
}

/// Die offene Tuer eines anderen.
pub struct DoorInfo {
    pub user_id: String,
    pub until_ms: u64,
    pub note: String,
}

/// Die eigene offene Tuer.
pub struct OwnDoorInfo {
    pub until_ms: u64,
    pub note: String,
    /// Wer sie sieht.
    pub users: Vec<String>,
}

pub struct DoorsInfo {
    pub own: Option<OwnDoorInfo>,
    pub others: Vec<DoorInfo>,
}

impl From<core::Together> for TogetherInfo {
    fn from(card: core::Together) -> Self {
        Self {
            kind: card.kind,
            title: card.title,
            data: card.data,
            opens_ms: card.opens_ms,
        }
    }
}

impl From<core::Moves> for MovesInfo {
    fn from(all: core::Moves) -> Self {
        Self {
            moves: all
                .moves
                .into_iter()
                .map(|m| MoveInfo {
                    id: m.id,
                    sender: m.sender,
                    at_ms: m.at_ms,
                    data: m.data,
                    sent: m.sent,
                })
                .collect(),
            complete: all.complete,
            unreadable: all.unreadable,
        }
    }
}

/// Stellt eine Karte in den Chat. `fallback` lesen Clients, die sie nicht
/// kennen.
pub async fn start_together(
    room_id: String,
    card: TogetherInfo,
    fallback: String,
) -> Result<(), String> {
    let card = core::Together {
        kind: card.kind,
        title: card.title,
        data: card.data,
        opens_ms: card.opens_ms,
    };
    account()
        .await?
        .start_together(&room_id, card, &fallback)
        .await
        .map_err(text)
}

/// Eine Karte mit dem Inhalt, der jetzt sichtbar sein darf.
pub async fn together(room_id: String, event_id: String) -> Result<TogetherInfo, String> {
    let card = account().await?.together(&room_id, &event_id).await;
    card.map(Into::into).map_err(text)
}

/// Fuegt einer Karte einen Zug hinzu und liefert seine Kennung.
pub async fn send_move(
    room_id: String,
    event_id: String,
    data: String,
    notify: Vec<String>,
    note: String,
) -> Result<String, String> {
    account()
        .await?
        .send_move(&room_id, &event_id, &data, &notify, &note)
        .await
        .map_err(text)
}

/// Die Zuege einer Karte: zuerst, was auf dem Geraet liegt, danach jede neue
/// Fassung.
pub async fn watch_moves(
    room_id: String,
    event_id: String,
    sink: StreamSink<MovesInfo>,
) -> Result<(), String> {
    let Slot {
        account,
        mut shutdown,
        ..
    } = slot(None).await?;
    let mut updates = Box::pin(account.move_updates(&room_id, &event_id).map_err(text)?);
    // Schlaegt das fehl, kommt alles vom Server.
    let _ = account.load_stored_moves(&room_id, &event_id).await;
    // Fehlt etwas, etwa ohne Netz oder ohne Schluessel, wird mit wachsendem
    // Abstand erneut gefragt.
    let mut tries = 0u32;
    let mut load = true;
    loop {
        let moves = account.moves(&room_id, &event_id).await.map_err(text)?;
        let waiting = !moves.complete || moves.unreadable > 0;
        if sink.add(moves.into()).is_err() {
            return Ok(());
        }
        if load {
            load = false;
            tries += 1;
            tokio::select! {
                _ = shutdown.changed() => return Ok(()),
                _ = account.load_moves(&room_id, &event_id) => {}
            }
            continue;
        }
        let pause = Duration::from_secs(2u64 << tries.min(7));
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            change = updates.next() => match change {
                Some(core::MoveChange::New) => {}
                Some(core::MoveChange::Missing) => {
                    load = true;
                    tries = 0;
                }
                None => return Ok(()),
            },
            _ = tokio::time::sleep(pause), if waiting => load = true,
        }
    }
}

/// Alle Briefe und Zeitkapseln, die dieses Geraet kennt. Was zuerst aufgeht,
/// zuerst.
pub async fn letters() -> Result<Vec<LetterInfo>, String> {
    let letters = account().await?.letters().await;
    Ok(letters
        .into_iter()
        .map(|l| LetterInfo {
            room_id: l.room_id,
            event_id: l.event_id,
            sender: l.sender,
            is_own: l.is_own,
            sent_ms: l.sent_ms,
            card: l.card.into(),
        })
        .collect())
}

/// Oeffnet die eigene Tuer und liefert, wer mit keinem Geraet erreichbar war.
pub async fn open_door(
    users: Vec<String>,
    until_ms: u64,
    note: String,
) -> Result<Vec<String>, String> {
    account()
        .await?
        .open_door(&users, until_ms, &note)
        .await
        .map_err(text)
}

pub async fn close_door() -> Result<(), String> {
    account().await?.close_door().await.map_err(text)
}

/// Die eigene Tuer und die der anderen, bei jeder Aenderung neu.
pub async fn watch_doors(sink: StreamSink<DoorsInfo>) -> Result<(), String> {
    let Slot {
        account,
        mut shutdown,
        ..
    } = slot(None).await?;
    let mut updates = Box::pin(account.door_updates());
    loop {
        let own = account.own_door().await.map_err(text)?;
        let others = account.doors().await.map_err(text)?;
        let next = DoorsInfo {
            own: own.map(|d| OwnDoorInfo {
                until_ms: d.until_ms,
                note: d.note,
                users: d.users,
            }),
            others: others
                .into_iter()
                .map(|d| DoorInfo {
                    user_id: d.user_id,
                    until_ms: d.until_ms,
                    note: d.note,
                })
                .collect(),
        };
        if sink.add(next).is_err() {
            return Ok(());
        }
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            update = updates.next() => if update.is_none() { return Ok(()) },
            // Tueren schliessen auch von selbst.
            _ = tokio::time::sleep(Duration::from_secs(30)) => {}
        }
    }
}
