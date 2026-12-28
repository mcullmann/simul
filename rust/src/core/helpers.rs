//! Helferlisten: Aufgaben, fuer die sich Leute eintragen, etwa bei einem Fest.
//! Aufgebaut wie eine Besprechung: eine gewoehnliche Nachricht mit einem eigenen
//! Feld. Wer eine Aufgabe uebernimmt, reagiert mit ihrem Zeichen. Das geht auch
//! aus Clients, die Helferlisten nicht kennen, denn der Text nennt die Zeichen.
//! Der Server sieht die Zeichen, in verschluesselten Chats aber nicht, wofuer
//! sie stehen.

use matrix_sdk::ruma::serde::Raw;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::{Account, CoreError};

const FIELD: &str = "app.simul.helpers";
const MAX_TITLE: usize = 120;
const MAX_NOTE: usize = 1000;
const MAX_NAME: usize = 100;
const MAX_WANTED: u32 = 99;

/// Die Zeichen der Aufgaben, in dieser Reihenfolge. So viele Aufgaben gehen.
const KEYS: [&str; 20] = [
    "1️⃣", "2️⃣", "3️⃣", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟", "🇦", "🇧", "🇨", "🇩", "🇪", "🇫", "🇬",
    "🇭", "🇮", "🇯",
];

/// Eine Aufgabe oder Schicht.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HelperTask {
    pub name: String,
    /// So viele Leute werden gebraucht.
    pub wanted: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HelperList {
    pub title: String,
    #[serde(default)]
    pub note: String,
    pub tasks: Vec<HelperTask>,
}

#[derive(Serialize, Deserialize)]
struct Envelope {
    v: u32,
    #[serde(flatten)]
    list: HelperList,
}

fn one_line(text: &str, max: usize) -> String {
    let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
    line.chars().take(max).collect()
}

impl HelperList {
    /// Kuerzt Texte. `None`: unbrauchbar. Aufgaben fallen nie einzeln weg, sonst
    /// verschoeben sich die Zeichen der uebrigen.
    fn cleaned(mut self) -> Option<Self> {
        self.title = one_line(&self.title, MAX_TITLE);
        self.note = self.note.trim().chars().take(MAX_NOTE).collect();
        for task in &mut self.tasks {
            task.name = one_line(&task.name, MAX_NAME);
        }
        let valid = !self.title.is_empty()
            && (1..=KEYS.len()).contains(&self.tasks.len())
            && self
                .tasks
                .iter()
                .all(|t| !t.name.is_empty() && (1..=MAX_WANTED).contains(&t.wanted));
        valid.then_some(self)
    }

    /// Jede Aufgabe mit dem Zeichen, das fuer sie steht.
    pub fn keyed(&self) -> impl Iterator<Item = (&'static str, &HelperTask)> {
        KEYS.into_iter().zip(&self.tasks)
    }

    fn short(&self) -> String {
        format!("Helferliste: {}", self.title)
    }

    /// Der Text fuer Clients, die Helferlisten nicht kennen.
    fn fallback(&self) -> String {
        let mut body = self.short();
        if !self.note.is_empty() {
            body.push('\n');
            body.push_str(&self.note);
        }
        for (key, task) in self.keyed() {
            body.push_str(&format!("\n{key} {} ({} gesucht)", task.name, task.wanted));
        }
        body.push_str("\nZum Eintragen mit dem Zeichen der Aufgabe reagieren.");
        body
    }
}

fn parse<T>(content: &Raw<T>) -> Option<HelperList> {
    let envelope: Envelope = content.get_field(FIELD).ok()??;
    (envelope.v == 1).then_some(envelope.list)?.cleaned()
}

/// Die Helferliste in einem Ereignis, dazu ihr Kurztext.
pub(super) fn describe<T>(event: &Raw<T>) -> Option<(String, HelperList)> {
    let list = parse(&event.get_field::<Raw<Value>>("content").ok()??)?;
    Some((list.short(), list))
}

pub(super) fn short_text<T>(event: &Raw<T>) -> Option<String> {
    describe(event).map(|(text, _)| text)
}

/// Wie [`short_text`], fuer den Inhalt einer noch nicht gesendeten Nachricht.
pub(super) fn short_text_of_content<T>(content: &Raw<T>) -> Option<String> {
    parse(content).map(|list| list.short())
}

impl Account {
    /// Stellt eine Helferliste in den Chat.
    pub async fn send_helper_list(&self, room_id: &str, list: HelperList) -> Result<(), CoreError> {
        let list = list.cleaned().ok_or(CoreError::InvalidHelperList)?;
        let body = list.fallback();
        let envelope = Envelope { v: 1, list };
        let raw = Raw::new(&json!({ "msgtype": "m.text", "body": body, FIELD: envelope }))
            .map_err(CoreError::other)?;
        self.room(room_id)?
            .send_queue()
            .send_raw(raw.cast_unchecked(), "m.room.message".to_owned())
            .await
            .map_err(CoreError::other)?;
        Ok(())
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
        let good = json!({ "v": 1, "title": " Sommer\nfest ",
            "tasks": [{ "name": "Grill\n14 Uhr", "wanted": 2 }] });
        let list = parse(&raw(good.clone())).unwrap();
        assert_eq!(list.title, "Sommer fest");
        assert_eq!(list.tasks[0].name, "Grill 14 Uhr");
        let task = json!({ "name": "x", "wanted": 1 });
        for (key, value) in [
            ("v", json!(2)),
            ("title", json!(" ")),
            ("tasks", json!([])),
            ("tasks", json!(vec![task.clone(); 21])),
            ("tasks", json!([task, { "name": " ", "wanted": 1 }])),
            ("tasks", json!([{ "name": "x", "wanted": 0 }])),
            ("tasks", json!([{ "name": "x", "wanted": 100 }])),
            ("tasks", json!([{ "name": "x", "wanted": -1 }])),
        ] {
            let mut bad = good.clone();
            bad[key] = value;
            assert_eq!(parse(&raw(bad)), None, "{key}");
        }
    }

    #[test]
    fn der_ersatztext_nennt_die_zeichen() {
        let task = |name: &str, wanted| HelperTask {
            name: name.to_owned(),
            wanted,
        };
        let list = HelperList {
            title: "Sommerfest".to_owned(),
            note: "Samstag ab 14 Uhr".to_owned(),
            tasks: vec![task("Grill", 2), task("Kuchen", 3)],
        };
        assert_eq!(
            list.fallback(),
            "Helferliste: Sommerfest\nSamstag ab 14 Uhr\n1️⃣ Grill (2 gesucht)\n\
             2️⃣ Kuchen (3 gesucht)\nZum Eintragen mit dem Zeichen der Aufgabe reagieren."
        );
    }
}
