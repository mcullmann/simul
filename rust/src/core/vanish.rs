//! Verschwindende Nachrichten nach MSC1763 (`m.room.retention`). Die Dauer gilt
//! fuer den ganzen Raum und auch fuer aeltere Nachrichten.
//!
//! Nur manche Server loeschen danach selbst. Simul blendet Abgelaufenes deshalb
//! aus und zieht die eigenen Nachrichten beim Server zurueck, sobald es laeuft.
//! Eintraege der Gruppenkasse bleiben, sonst stimmte ihr Stand nicht mehr.

use std::{
    collections::HashMap,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use matrix_sdk::{
    room::MessagesOptions,
    ruma::{
        api::error::ErrorKind,
        events::{
            room::retention::RoomRetentionEventContent, AnySyncMessageLikeEvent,
            AnySyncTimelineEvent, StateEventType,
        },
        serde::Raw,
        OwnedEventId, OwnedRoomId, UInt, UserId,
    },
    Room,
};
use serde::{Deserialize, Serialize};

use super::{payment, Account, CoreError};

const DAY_MS: u64 = 24 * 60 * 60 * 1000;
const YEAR_MS: u64 = 365 * DAY_MS;
/// Unter diesem Namen lesen Server die Dauer, solange der Vorschlag nicht
/// verabschiedet ist. Clients benutzen den Namen aus dem Vorschlag.
const SERVER_EVENT: &str = "m.room.retention";
/// Server bremsen, wer zu schnell loescht. Der Rest folgt beim naechsten Mal.
const MAX_REDACTIONS: usize = 20;
const MAX_PAGES: usize = 10;

pub(super) fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

/// So lange bleiben Nachrichten in diesem Raum. `None`: fuer immer.
pub(super) fn lifetime(room: &Room) -> Option<u64> {
    room.retention().and_then(|r| lifetime_of(&r))
}

pub(super) fn lifetime_of(content: &RoomRetentionEventContent) -> Option<u64> {
    let max = content.max_lifetime()?.as_millis();
    // Null hiesse: Alles verschwindet sofort. Das ist ein Fehler oder Unfug.
    u64::try_from(max).ok().filter(|ms| *ms > 0)
}

pub(super) fn expired(timestamp_ms: u64, lifetime: Option<u64>, now: u64) -> bool {
    lifetime.is_some_and(|lifetime| timestamp_ms.saturating_add(lifetime) <= now)
}

/// Was die Durchsicht des Verlaufs beim Server schon erledigt hat.
#[derive(Debug, Default, Serialize, Deserialize)]
struct Progress {
    /// Bis hierher ist alles Eigene weg.
    done_until_ms: u64,
    /// Der laufende Durchgang: wo es weitergeht und bis wann er loescht.
    from: Option<String>,
    cutoff_ms: Option<u64>,
    /// Vorher lohnt kein neuer Durchgang.
    next_ms: u64,
}

/// Wann in einem Raum das Naechste ansteht.
#[derive(Debug, Clone, Copy, Default)]
pub(super) struct Due {
    lifetime: u64,
    next_ms: u64,
    /// Die letzte Nachricht, die in der Chatliste schon ausgeblendet ist.
    hidden_latest_ms: u64,
}

impl Account {
    /// Stellt ein, nach wie vielen Millisekunden Nachrichten verschwinden.
    /// `None` schaltet es aus. Was weg ist, kommt nicht wieder.
    pub async fn set_vanishing(
        &self,
        room_id: &str,
        lifetime_ms: Option<u64>,
    ) -> Result<(), CoreError> {
        let content = match lifetime_ms {
            None => Some(RoomRetentionEventContent::new()),
            Some(ms @ 1000..=YEAR_MS) => {
                RoomRetentionEventContent::new().at_most(Duration::from_millis(ms))
            }
            Some(_) => None,
        }
        .ok_or(CoreError::InvalidLifetime)?;
        let room = self.room(room_id)?;
        let raw = serde_json::to_value(&content).map_err(CoreError::other)?;
        room.send_state_event_raw(SERVER_EVENT, "", raw)
            .await
            .map_err(forbidden)?;
        room.privacy_settings()
            .update_room_retention(content)
            .await
            .map_err(forbidden)
    }

    /// Zieht eigene abgelaufene Nachrichten beim Server zurueck. Liefert, wie
    /// viele es waren. Ist gerade nichts faellig, kostet der Aufruf fast nichts.
    pub async fn sweep_vanished(&self) -> Result<u32, CoreError> {
        let own = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        // Zwei Durchgaenge zugleich schickten alles doppelt.
        let mut dues = self.vanishing.lock().await;
        let mut count = 0;
        let mut changed = false;
        for room in self.client.joined_rooms() {
            let Some(lifetime) = lifetime(&room) else {
                dues.remove(room.room_id());
                continue;
            };
            let now = now_ms();
            let due = dues.entry(room.room_id().to_owned()).or_default();
            if due.lifetime != lifetime {
                *due = Due {
                    lifetime,
                    ..Due::default()
                };
            }
            let latest = room.latest_event_timestamp().map_or(0, |ts| ts.0.into());
            if latest != due.hidden_latest_ms && expired(latest, Some(lifetime), now) {
                due.hidden_latest_ms = latest;
                changed = true;
            }
            // Ein Raum, in dem es nicht geht, haelt die anderen nicht auf.
            if due.next_ms <= now {
                let (removed, next_ms) = self
                    .sweep_stored(&room, own, lifetime, now)
                    .await
                    .unwrap_or((0, now + 60_000));
                due.next_ms = next_ms;
                count += removed;
            }
            count += self
                .sweep_server(&room, own, lifetime, now)
                .await
                .unwrap_or(0);
        }
        if changed || count > 0 {
            let _ = self.room_changes.send(());
        }
        Ok(count)
    }

    /// Loescht, was auf diesem Geraet liegt, und sagt, wann das Naechste ablaeuft.
    async fn sweep_stored(
        &self,
        room: &Room,
        own: &UserId,
        lifetime: u64,
        now: u64,
    ) -> Result<(u32, u64), CoreError> {
        // Was ab jetzt dazukommt, laeuft fruehestens dann ab.
        let mut next = now + lifetime;
        let mut waiting = Vec::new();
        for (id, timestamp) in self
            .stored_events(room)
            .await?
            .iter()
            .filter_map(|raw| own_message(raw, own))
        {
            if expired(timestamp, Some(lifetime), now) {
                waiting.push(id);
            } else {
                next = next.min(timestamp + lifetime);
            }
        }
        let count = redact(room, &waiting, MAX_REDACTIONS).await;
        if count < waiting.len() {
            next = now;
        }
        Ok((count as u32, next))
    }

    /// Geht hoechstens einmal am Tag den Verlauf beim Server durch: Dort liegen
    /// auch Nachrichten, die dieses Geraet nie geladen hat.
    async fn sweep_server(
        &self,
        room: &Room,
        own: &UserId,
        lifetime: u64,
        now: u64,
    ) -> Result<u32, CoreError> {
        let mut progress = self.vanish_progress(room).await?;
        if progress.from.is_none() && progress.next_ms > now {
            return Ok(0);
        }
        let cutoff = *progress
            .cutoff_ms
            .get_or_insert(now.saturating_sub(lifetime));
        let mut budget = MAX_REDACTIONS;
        for _ in 0..MAX_PAGES {
            let mut options = MessagesOptions::backward();
            options.from = progress.from.clone();
            options.limit = UInt::from(100u32);
            let page = room.messages(options).await.map_err(CoreError::other)?;
            let mut reached = false;
            let mut waiting = Vec::new();
            for event in &page.chunk {
                if let Some(ts) = event.timestamp() {
                    reached |= u64::from(ts.0) < progress.done_until_ms;
                }
                if let Some((id, timestamp)) = own_message(event.raw(), own) {
                    if timestamp <= cutoff {
                        waiting.push(id);
                    }
                }
            }
            let count = redact(room, &waiting, budget).await;
            budget -= count;
            if count < waiting.len() {
                // Diese Seite kommt noch einmal dran.
                break;
            }
            match page.end.filter(|_| !reached) {
                Some(end) => progress.from = Some(end),
                None => {
                    progress = Progress {
                        done_until_ms: cutoff,
                        next_ms: now + DAY_MS,
                        ..Progress::default()
                    };
                    break;
                }
            }
        }
        self.store_vanish_progress(room, &progress).await?;
        Ok((MAX_REDACTIONS - budget) as u32)
    }

    async fn vanish_progress(&self, room: &Room) -> Result<Progress, CoreError> {
        let stored = self
            .client
            .state_store()
            .get_custom_value(&progress_key(room))
            .await
            .map_err(CoreError::other)?;
        Ok(stored
            .and_then(|json| serde_json::from_slice(&json).ok())
            .unwrap_or_default())
    }

    async fn store_vanish_progress(
        &self,
        room: &Room,
        progress: &Progress,
    ) -> Result<(), CoreError> {
        let json = serde_json::to_vec(progress).map_err(CoreError::other)?;
        self.client
            .state_store()
            .set_custom_value(&progress_key(room), json)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}

pub(super) type Dues = tokio::sync::Mutex<HashMap<OwnedRoomId, Due>>;

fn progress_key(room: &Room) -> Vec<u8> {
    format!("app.simul.vanish|{}", room.room_id()).into_bytes()
}

/// Loescht der Reihe nach, hoechstens `limit`. Hoert beim ersten Fehler auf,
/// denn dann fehlt meist die Verbindung oder der Server bremst.
async fn redact(room: &Room, events: &[OwnedEventId], limit: usize) -> usize {
    for (i, id) in events.iter().take(limit).enumerate() {
        if room.redact(id, None, None).await.is_err() {
            return i;
        }
    }
    events.len().min(limit)
}

/// Kennung und Zeit, wenn es eine eigene Nachricht mit Inhalt ist, auch eine
/// Bearbeitung oder eine, die sich hier nicht entschluesseln laesst.
fn own_message(raw: &Raw<AnySyncTimelineEvent>, own: &UserId) -> Option<(OwnedEventId, u64)> {
    let AnySyncTimelineEvent::MessageLike(event) = raw.deserialize().ok()? else {
        return None;
    };
    let has_content = matches!(
        event,
        AnySyncMessageLikeEvent::RoomMessage(_)
            | AnySyncMessageLikeEvent::RoomEncrypted(_)
            | AnySyncMessageLikeEvent::Sticker(_)
            | AnySyncMessageLikeEvent::UnstablePollStart(_)
    );
    let keep = !has_content
        || event.is_redacted()
        || event.sender() != own
        || payment::short_text(raw).is_some();
    (!keep).then(|| {
        (
            event.event_id().to_owned(),
            event.origin_server_ts().0.into(),
        )
    })
}

fn forbidden(error: matrix_sdk::Error) -> CoreError {
    match error.client_api_error_kind() {
        Some(ErrorKind::Forbidden) => CoreError::VanishingForbidden,
        _ => CoreError::other(error),
    }
}

/// Wer dieses Ereignis senden darf, darf die Dauer aendern.
pub(super) const STATE: StateEventType = StateEventType::RoomRetention;

#[cfg(test)]
mod tests {
    use matrix_sdk::ruma::user_id;
    use serde_json::{json, Value};

    use super::*;

    #[test]
    fn ablauf() {
        assert!(!expired(100, None, u64::MAX));
        assert!(!expired(100, Some(50), 149));
        assert!(expired(100, Some(50), 150));
        assert!(!expired(u64::MAX, Some(50), 150));
        let content = |value: Value| serde_json::from_value(value).unwrap();
        assert_eq!(lifetime_of(&content(json!({}))), None);
        assert_eq!(lifetime_of(&content(json!({ "max_lifetime": 0 }))), None);
        assert_eq!(lifetime_of(&content(json!({ "max_lifetime": 5 }))), Some(5));
    }

    #[test]
    fn nur_eigene_nachrichten_mit_inhalt() {
        let own = user_id!("@anna:x");
        let event = |kind: &str, sender: &str, content: Value| {
            let raw = Raw::new(&json!({
                "type": kind, "sender": sender, "event_id": "$1",
                "origin_server_ts": 7, "content": content,
            }));
            own_message(&raw.unwrap().cast_unchecked(), own).map(|(_, ts)| ts)
        };
        let text = json!({ "msgtype": "m.text", "body": "x" });
        assert_eq!(event("m.room.message", "@anna:x", text.clone()), Some(7));
        assert_eq!(event("m.room.message", "@bert:x", text), None);
        // Schon geloescht.
        assert_eq!(event("m.room.message", "@anna:x", json!({})), None);
        let reaction = json!({ "m.relates_to":
            { "rel_type": "m.annotation", "event_id": "$0", "key": "x" } });
        assert_eq!(event("m.reaction", "@anna:x", reaction), None);
    }
}
