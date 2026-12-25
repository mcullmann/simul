//! Geplante Besprechungen. Eine Besprechung ist eine gewoehnliche Nachricht im
//! Chat, die Angaben stehen in einem eigenen Feld daneben. In verschluesselten
//! Chats kennt der Server weder Titel noch Zeit. Andere Clients zeigen den
//! Ersatztext. Zu- und Absagen sind Reaktionen, abgesagt wird durch Loeschen.

use std::collections::HashSet;

use matrix_sdk::ruma::{
    events::{
        room::message::Relation, AnySyncMessageLikeEvent, AnySyncTimelineEvent,
        SyncMessageLikeEvent,
    },
    serde::Raw,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::{Account, CoreError};

const FIELD: &str = "app.simul.meeting";
/// Diese Reaktion heisst: Ich komme nicht.
const DECLINE: &str = "❌";
const MAX_TITLE: usize = 120;
const MAX_NOTE: usize = 1000;
/// Eine Besprechung dauert hoechstens einen Tag.
const MAX_MINUTES: u32 = 24 * 60;
/// Das Jahr 2100 in Millisekunden. Spaeteres ist ein Fehler oder Unfug.
const MAX_START: u64 = 4_102_444_800_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Repeat {
    Never,
    Daily,
    Weekly,
}

/// Eine geplante Besprechung.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Meeting {
    pub title: String,
    /// Beginn, bei Wiederholung der des ersten Termins.
    pub start_ms: u64,
    pub minutes: u32,
    pub repeat: Repeat,
    #[serde(default)]
    pub note: String,
}

/// Eine Besprechung mit dem Ort, an dem sie steht.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannedMeeting {
    pub room_id: String,
    pub event_id: String,
    pub meeting: Meeting,
    /// Das eigene Konto hat abgesagt.
    pub declined: bool,
}

#[derive(Serialize, Deserialize)]
struct Envelope {
    v: u32,
    #[serde(flatten)]
    meeting: Meeting,
}

impl Meeting {
    /// Kuerzt Texte und entfernt Umbrueche im Titel. `None`: unbrauchbar.
    fn cleaned(mut self) -> Option<Self> {
        let title = self.title.split_whitespace().collect::<Vec<_>>().join(" ");
        self.title = title.chars().take(MAX_TITLE).collect();
        self.note = self.note.trim().chars().take(MAX_NOTE).collect();
        let valid = !self.title.is_empty()
            && (1..=MAX_MINUTES).contains(&self.minutes)
            && (1..=MAX_START).contains(&self.start_ms);
        valid.then_some(self)
    }

    fn short(&self) -> String {
        format!("Besprechung: {}", self.title)
    }
}

fn parse<T>(content: &Raw<T>) -> Option<Meeting> {
    let envelope: Envelope = content.get_field(FIELD).ok()??;
    (envelope.v == 1).then_some(envelope.meeting)?.cleaned()
}

/// Die Besprechung in einem Ereignis, dazu ihr Kurztext.
pub(super) fn describe<T>(event: &Raw<T>) -> Option<(String, Meeting)> {
    let meeting = parse(&event.get_field::<Raw<Value>>("content").ok()??)?;
    Some((meeting.short(), meeting))
}

pub(super) fn short_text<T>(event: &Raw<T>) -> Option<String> {
    describe(event).map(|(text, _)| text)
}

/// Wie [`short_text`], fuer den Inhalt einer noch nicht gesendeten Nachricht.
pub(super) fn short_text_of_content<T>(content: &Raw<T>) -> Option<String> {
    parse(content).map(|meeting| meeting.short())
}

impl Account {
    /// Stellt eine Besprechung in den Chat. `when` ist die Zeit in Worten, fuer
    /// Clients, die Besprechungen nicht kennen.
    pub async fn plan_meeting(
        &self,
        room_id: &str,
        meeting: Meeting,
        when: &str,
    ) -> Result<(), CoreError> {
        let meeting = meeting.cleaned().ok_or(CoreError::InvalidMeeting)?;
        let mut body = format!("{}\n{when}", meeting.short());
        if !meeting.note.is_empty() {
            body.push('\n');
            body.push_str(&meeting.note);
        }
        let envelope = Envelope { v: 1, meeting };
        let raw = Raw::new(&json!({ "msgtype": "m.text", "body": body, FIELD: envelope }))
            .map_err(CoreError::other)?;
        self.room(room_id)?
            .send_queue()
            .send_raw(raw.cast_unchecked(), "m.room.message".to_owned())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Alle Besprechungen in den Nachrichten, die dieses Geraet geladen hat,
    /// auch vergangene.
    pub async fn meetings(&self) -> Vec<PlannedMeeting> {
        let mut found = Vec::new();
        for room in self.client.joined_rooms() {
            if room.is_space() || super::area::is_area(&room) {
                continue;
            }
            // Ein unlesbarer Raum soll die uebrigen nicht kosten.
            let Ok(events) = self.stored_events(&room).await else {
                continue;
            };
            let mut declined = HashSet::new();
            let mut meetings = Vec::new();
            for raw in &events {
                let Ok(AnySyncTimelineEvent::MessageLike(event)) = raw.deserialize() else {
                    continue;
                };
                match event {
                    AnySyncMessageLikeEvent::Reaction(SyncMessageLikeEvent::Original(event)) => {
                        let relation = event.content.relates_to;
                        if self.client.user_id() == Some(&event.sender) && relation.key == DECLINE {
                            declined.insert(relation.event_id.to_string());
                        }
                    }
                    AnySyncMessageLikeEvent::RoomMessage(SyncMessageLikeEvent::Original(event))
                        if !matches!(event.content.relates_to, Some(Relation::Replacement(_))) =>
                    {
                        if let Some((_, meeting)) = describe(raw) {
                            meetings.push((event.event_id.to_string(), meeting));
                        }
                    }
                    _ => {}
                }
            }
            found.extend(
                meetings
                    .into_iter()
                    .map(|(event_id, meeting)| PlannedMeeting {
                        room_id: room.room_id().to_string(),
                        declined: declined.contains(&event_id),
                        event_id,
                        meeting,
                    }),
            );
        }
        found.sort_by_key(|m| m.meeting.start_ms);
        found
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw(field: Value) -> Raw<Value> {
        Raw::new(&json!({ "msgtype": "m.text", "body": "x", FIELD: field })).unwrap()
    }

    #[test]
    fn fremde_angaben_werden_geprueft() {
        let good = json!({ "v": 1, "title": " Team\nrunde ", "start_ms": 1_800_000_000_000_u64,
            "minutes": 30, "repeat": "weekly" });
        let meeting = parse(&raw(good.clone())).unwrap();
        assert_eq!(meeting.title, "Team runde");
        assert_eq!(meeting.repeat, Repeat::Weekly);
        for (key, value) in [
            ("v", json!(2)),
            ("title", json!("  ")),
            ("minutes", json!(0)),
            ("minutes", json!(100_000)),
            ("start_ms", json!(u64::MAX)),
            ("start_ms", json!(-5)),
            ("repeat", json!("yearly")),
        ] {
            let mut bad = good.clone();
            bad[key] = value;
            assert_eq!(parse(&raw(bad)), None, "{key}");
        }
    }
}
