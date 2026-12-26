//! Eigene Bearbeitungen, bis der Server sie zurueckschickt. Die Zeitleiste des
//! SDK kennt so lange nur den neuen Text, nicht den ganzen Inhalt. Ohne ihn
//! faende sich in einer Karte wieder der alte Stand.

use std::{collections::HashMap, sync::Mutex};

use matrix_sdk::{
    ruma::{events::AnySyncTimelineEvent, serde::Raw, OwnedEventId},
    send_queue::LocalEchoContent,
    Room,
};
use serde::Deserialize;
use serde_json::{json, value::RawValue};

type Event = Raw<AnySyncTimelineEvent>;

/// Die juengste eigene Bearbeitung je Nachricht, nur im Arbeitsspeicher.
#[derive(Default)]
pub(super) struct Edits(Mutex<HashMap<OwnedEventId, Event>>);

impl Edits {
    /// Merkt sich `content`, falls es eine Bearbeitung ist.
    pub(super) fn remember(&self, content: &RawValue) {
        #[derive(Deserialize)]
        struct Content {
            #[serde(rename = "m.relates_to")]
            relation: Relation,
        }
        #[derive(Deserialize)]
        struct Relation {
            rel_type: String,
            event_id: OwnedEventId,
        }
        let Ok(Content { relation }) = serde_json::from_str(content.get()) else {
            return;
        };
        if relation.rel_type != "m.replace" {
            return;
        }
        if let Ok(event) = Raw::new(&json!({ "content": content })) {
            let event = event.cast_unchecked();
            let mut edits = self.0.lock().unwrap_or_else(|e| e.into_inner());
            edits.insert(relation.event_id, event);
        }
    }

    /// Holt nach, was vor einem Neustart nicht mehr hinausging.
    pub(super) async fn load(&self, room: &Room) {
        let Ok((waiting, _)) = room.send_queue().subscribe().await else {
            return;
        };
        for echo in waiting {
            if let LocalEchoContent::Event {
                serialized_event, ..
            } = echo.content
            {
                self.remember(serialized_event.raw().0.json());
            }
        }
    }

    pub(super) fn of(&self, id: &OwnedEventId) -> Option<Event> {
        let edits = self.0.lock().unwrap_or_else(|e| e.into_inner());
        edits.get(id).cloned()
    }
}

#[cfg(test)]
mod tests {
    use matrix_sdk::ruma::owned_event_id;
    use serde_json::Value;

    use super::*;

    #[test]
    fn nur_bearbeitungen_und_die_juengste() {
        let edits = Edits::default();
        let put = |value: Value| edits.remember(&serde_json::value::to_raw_value(&value).unwrap());
        let edit = |n: u8, kind: &str| json!({ "body": n, "m.relates_to": { "rel_type": kind, "event_id": "$a" } });
        put(json!({ "body": "x" }));
        put(edit(1, "m.thread"));
        assert!(edits.of(&owned_event_id!("$a")).is_none());
        put(edit(2, "m.replace"));
        put(edit(3, "m.replace"));
        let last = edits.of(&owned_event_id!("$a")).unwrap();
        let content: Value = last.get_field("content").unwrap().unwrap();
        assert_eq!(content["body"], 3);
    }
}
