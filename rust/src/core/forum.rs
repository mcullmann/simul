//! Foren: Beitraege mit Titel, ueber die abgestimmt und die kommentiert wird.
//!
//! Ein Forum ist ein Kanal einer Community mit eigenem Raumtyp. Ein Beitrag ist
//! eine gewoehnliche Nachricht mit einem eigenen Feld, seine Kommentare sind
//! die Unterhaltung dazu, und Stimmen sind Reaktionen mit zwei festen Zeichen.
//! So laesst sich ein Forum auch mit Clients lesen, die Foren nicht kennen. Wer
//! wie gestimmt hat, sehen alle im Forum und der Server.

use std::{path::Path, time::Duration};

use matrix_sdk::{
    ruma::{
        api::{
            client::state::get_state_event_for_key::v3::Request as StateRequest, error::ErrorKind,
        },
        events::{
            room::{message::VideoInfo, MediaSource, ThumbnailInfo},
            StateEventType,
        },
        serde::Raw,
        EventId, UInt,
    },
    Room,
};
use matrix_sdk_ui::timeline::TimelineEventItemId;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::{compose, Account, CoreError, MediaDetails};

/// Der Raumtyp eines Forums.
pub(super) const ROOM_TYPE: &str = "app.simul.forum";
const FIELD: &str = "app.simul.post";
const MAX_TITLE: usize = 300;
/// Ein Matrix-Ereignis fasst 64 KB, verschluesselt um ein Drittel weniger.
const MAX_TEXT: usize = 10_000;
const MAX_LINK: usize = 2000;
const MAX_TOPICS: usize = 20;
const MAX_TOPIC: usize = 40;
const MAX_RULES: usize = 15;
const MAX_RULE: usize = 300;
const MAX_ABOUT: usize = 1000;
const MAX_LOCKED: usize = 500;

pub const UP: &str = "⬆️";
pub const DOWN: &str = "⬇️";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Vote {
    Up,
    Down,
    /// Nimmt die eigene Stimme zurueck.
    None,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Post {
    pub title: String,
    pub text: String,
    pub link: Option<String>,
    /// Eines der Themen des Forums.
    pub topic: Option<String>,
    /// Text und Bild bleiben verdeckt, bis man sie sehen will.
    pub spoiler: bool,
}

/// Wie ein Forum eingerichtet ist und was das eigene Konto dort darf. Ausser
/// den Rechten ist das fuer den Server lesbar.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Forum {
    pub about: String,
    /// Hat ein oeffentliches Forum, etwa `#garten:example.org`.
    pub address: Option<String>,
    pub topics: Vec<String>,
    pub rules: Vec<String>,
    /// Beitraege, unter denen niemand mehr kommentieren soll.
    pub locked: Vec<String>,
    /// Darf das alles aendern.
    pub can_manage: bool,
    pub can_pin: bool,
    /// Darf loeschen, was andere geschrieben haben.
    pub can_delete: bool,
}

/// Das Zustandsereignis eines Forums, sein Typ ist [`ROOM_TYPE`].
#[derive(Serialize, Deserialize)]
struct Setup {
    v: u32,
    #[serde(default)]
    topics: Vec<String>,
    #[serde(default)]
    rules: Vec<String>,
    #[serde(default)]
    locked: Vec<String>,
}

impl Setup {
    fn cleaned(mut self) -> Self {
        self.topics = short_lines(self.topics, MAX_TOPICS, MAX_TOPIC);
        self.rules = short_lines(self.rules, MAX_RULES, MAX_RULE);
        // Wird es zu viel, faellt das Aelteste weg.
        let extra = self.locked.len().saturating_sub(MAX_LOCKED);
        self.locked.drain(..extra);
        self
    }
}

/// Kuerzt jede Zeile, laesst leere und doppelte weg.
fn short_lines(lines: Vec<String>, count: usize, length: usize) -> Vec<String> {
    let mut kept: Vec<String> = Vec::new();
    for line in lines {
        let Some(line) = one_line(&line, length) else {
            continue;
        };
        if !kept.contains(&line) && kept.len() < count {
            kept.push(line);
        }
    }
    kept
}

/// Was im eigenen Feld steht. Der Text steht nur im `body`, damit er nicht
/// doppelt zaehlt.
#[derive(Serialize, Deserialize)]
struct Envelope {
    v: u32,
    title: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    link: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    topic: Option<String>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    spoiler: bool,
}

fn one_line(text: &str, max: usize) -> Option<String> {
    let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
    let line: String = line.chars().take(max).collect();
    (!line.is_empty()).then_some(line)
}

fn valid_link(link: &str) -> Option<String> {
    let link = link.trim();
    let web = ["https://", "http://"].iter().any(|scheme| {
        link.strip_prefix(scheme)
            .is_some_and(|rest| !rest.is_empty())
    });
    let clean = !link.contains(|c: char| c.is_whitespace() || c.is_control());
    (web && clean && link.len() <= MAX_LINK).then(|| link.to_owned())
}

impl Post {
    /// Prueft eigene Eingaben.
    fn checked(self) -> Result<Self, CoreError> {
        let text = self.text.trim().to_owned();
        if text.chars().count() > MAX_TEXT {
            return Err(CoreError::PostTooLong);
        }
        let link = self.link.filter(|l| !l.trim().is_empty());
        Ok(Self {
            title: one_line(&self.title, MAX_TITLE).ok_or(CoreError::PostTitleMissing)?,
            text,
            link: link
                .map(|l| valid_link(&l).ok_or(CoreError::InvalidLink))
                .transpose()?,
            topic: self.topic.and_then(|t| one_line(&t, MAX_TOPIC)),
            spoiler: self.spoiler,
        })
    }

    /// Der ganze Beitrag als Text, auch fuer Clients, die Foren nicht kennen.
    fn body(&self) -> String {
        let mut body = self.title.clone();
        for part in [Some(&self.text), self.link.as_ref()].into_iter().flatten() {
            if !part.is_empty() {
                body.push_str("\n\n");
                body.push_str(part);
            }
        }
        body
    }

    fn field(&self) -> Envelope {
        Envelope {
            v: 1,
            title: self.title.clone(),
            link: self.link.clone(),
            topic: self.topic.clone(),
            spoiler: self.spoiler,
        }
    }

    /// Der Text als HTML, falls er Formatierung enthaelt.
    pub(super) fn formatted(&self) -> Option<String> {
        compose::to_html(&self.text, &[])
    }
}

fn envelope<T>(content: &Raw<T>) -> Option<Envelope> {
    let mut found: Envelope = content.get_field(FIELD).ok()??;
    if found.v != 1 {
        return None;
    }
    found.title = one_line(&found.title, MAX_TITLE)?;
    found.topic = found.topic.and_then(|t| one_line(&t, MAX_TOPIC));
    found.link = found.link.as_deref().and_then(valid_link);
    Some(found)
}

fn content_of<T>(event: &Raw<T>) -> Option<Raw<Value>> {
    event.get_field("content").ok()?
}

/// Der Beitrag in einem Ereignis. `edit` ist dessen juengste Bearbeitung,
/// `body` der Text, der jetzt gilt.
pub(super) fn describe<T>(event: &Raw<T>, edit: Option<&Raw<T>>, body: &str) -> Option<Post> {
    let original = envelope(&content_of(event)?)?;
    // Andere Clients kennen das Feld nicht und lassen es beim Bearbeiten weg.
    let current = edit
        .and_then(content_of)
        .and_then(|content| content.get_field::<Raw<Value>>("m.new_content").ok()?)
        .and_then(|content| envelope(&content))
        .unwrap_or(original);
    let text = body.strip_prefix(&current.title).unwrap_or(body).trim();
    let text = match &current.link {
        Some(link) => text.strip_suffix(link.as_str()).unwrap_or(text).trim_end(),
        None => text,
    };
    Some(Post {
        text: text.to_owned(),
        title: current.title,
        link: current.link,
        topic: current.topic,
        spoiler: current.spoiler,
    })
}

/// Der Titel, falls das Ereignis ein Beitrag ist.
pub(super) fn short_text<T>(event: &Raw<T>) -> Option<String> {
    short_text_of_content(&content_of(event)?)
}

/// Wie [`short_text`], fuer den Inhalt einer noch nicht gesendeten Nachricht.
pub(super) fn short_text_of_content<T>(content: &Raw<T>) -> Option<String> {
    envelope(content).map(|post| post.title)
}

/// Der Inhalt eines Beitrags, wie er in einem anderen Chat steht. `event` ist
/// seine juengste Fassung.
pub(super) fn reposted<T>(event: &Raw<T>) -> Option<Value> {
    let content = content_of(event)?;
    let content = match content.get_field::<Raw<Value>>("m.new_content") {
        Ok(Some(edited)) => edited,
        _ => content,
    };
    envelope(&content)?;
    let mut content = content.deserialize_as::<Value>().ok()?;
    // Der Bezug gehoert zum alten Chat.
    content.as_object_mut()?.remove("m.relates_to");
    Some(content)
}

impl Account {
    /// Stellt einen Beitrag ins Forum, auf Wunsch mit einem Bild oder Video.
    pub async fn send_post(
        &self,
        room_id: &str,
        post: Post,
        media: Option<(&Path, MediaDetails)>,
    ) -> Result<(), CoreError> {
        let post = post.checked()?;
        let mut content = match media {
            Some((path, details)) => self.media_content(room_id, path, details).await?,
            None => json!({ "msgtype": "m.text" }),
        };
        content["body"] = post.body().into();
        content[FIELD] = serde_json::to_value(post.field()).map_err(CoreError::other)?;
        self.send_raw_message(room_id, &content).await
    }

    /// Ersetzt Titel, Text und Link eines eigenen Beitrags. Ein Bild bleibt.
    pub async fn edit_post(
        &self,
        room_id: &str,
        event_id: &str,
        post: Post,
    ) -> Result<(), CoreError> {
        let post = post.checked()?;
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let item = self
            .timeline(room_id)
            .await?
            .item_by_event_id(&event_id)
            .await
            .filter(|item| item.is_own())
            .ok_or(CoreError::MessageNotFound)?;
        let mut content: Value = item
            .original_json()
            .filter(|raw| short_text(raw).is_some())
            .and_then(|raw| raw.get_field("content").ok()?)
            .ok_or(CoreError::MessageNotFound)?;
        content["body"] = post.body().into();
        content[FIELD] = serde_json::to_value(post.field()).map_err(CoreError::other)?;
        let mut edit = content.clone();
        edit["body"] = format!("* {}", post.body()).into();
        edit["m.new_content"] = content;
        edit["m.relates_to"] = json!({ "rel_type": "m.replace", "event_id": event_id });
        self.send_raw_message(room_id, &edit).await
    }

    /// Stimmt ueber einen Beitrag oder Kommentar ab. Jeder hat eine Stimme.
    pub async fn vote_message(
        &self,
        chat: &str,
        event_id: &str,
        vote: Vote,
    ) -> Result<(), CoreError> {
        let id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let me = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        let timeline = self.timeline(chat).await?;
        let item = timeline
            .item_by_event_id(&id)
            .await
            .ok_or(CoreError::MessageNotFound)?;
        let id = TimelineEventItemId::EventId(id);
        for (key, wanted) in [(UP, vote == Vote::Up), (DOWN, vote == Vote::Down)] {
            let given = item
                .reactions()
                .get(key)
                .is_some_and(|by_sender| by_sender.contains_key(me));
            if given != wanted {
                timeline
                    .toggle_reaction(&id, key)
                    .await
                    .map_err(CoreError::other)?;
            }
        }
        Ok(())
    }

    /// Wie das Forum gerade eingerichtet ist, frisch vom Server.
    pub async fn forum(&self, room_id: &str) -> Result<Forum, CoreError> {
        let room = self.room(room_id)?;
        let setup = self.forum_setup(&room).await?;
        let me = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        // In einem eben angelegten Forum kommen die Rechte kurz nach dem Raum an.
        let mut tries = 0;
        let levels = loop {
            match room.power_levels().await {
                Ok(levels) => break levels,
                Err(_) if tries < 50 => tries += 1,
                Err(e) => return Err(CoreError::other(e)),
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        };
        Ok(Forum {
            about: room.topic().unwrap_or_default(),
            address: room.canonical_alias().map(|a| a.to_string()),
            topics: setup.topics,
            rules: setup.rules,
            locked: setup.locked,
            can_manage: levels.user_can_send_state(me, StateEventType::from(ROOM_TYPE)),
            can_pin: levels.user_can_send_state(me, StateEventType::RoomPinnedEvents),
            can_delete: levels.user_can_redact_event_of_other(me),
        })
    }

    /// Aendert Beschreibung, Themen und Regeln.
    pub async fn set_up_forum(
        &self,
        room_id: &str,
        about: &str,
        topics: Vec<String>,
        rules: Vec<String>,
    ) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let mut setup = self.forum_setup(&room).await?;
        setup.topics = topics;
        setup.rules = rules;
        send_setup(&room, setup).await?;
        let about: String = about.trim().chars().take(MAX_ABOUT).collect();
        if room.topic().unwrap_or_default() != about {
            room.set_room_topic(&about).await.map_err(forbidden)?;
        }
        Ok(())
    }

    /// Sperrt die Kommentare unter einem Beitrag oder gibt sie wieder frei.
    /// Daran halten sich nur Clients, die Foren kennen.
    pub async fn lock_post(
        &self,
        room_id: &str,
        event_id: &str,
        locked: bool,
    ) -> Result<(), CoreError> {
        EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let room = self.room(room_id)?;
        let mut setup = self.forum_setup(&room).await?;
        setup.locked.retain(|id| id != event_id);
        if locked {
            setup.locked.push(event_id.to_owned());
        }
        send_setup(&room, setup).await
    }

    /// Meldet eine Nachricht denen, die den eigenen Server betreiben. Den Inhalt
    /// koennen sie in verschluesselten Raeumen nicht lesen.
    pub async fn report_message(
        &self,
        room_id: &str,
        event_id: &str,
        reason: &str,
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        self.room(room_id)?
            .report_content(event_id, Some(reason.trim().to_owned()))
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Der Abgleich liefert eigene Zustandsereignisse nicht mit, deshalb wird
    /// gefragt.
    async fn forum_setup(&self, room: &Room) -> Result<Setup, CoreError> {
        let request = StateRequest::new(
            room.room_id().to_owned(),
            StateEventType::from(ROOM_TYPE),
            String::new(),
        );
        let setup = match self.client.send(request).await {
            Ok(response) => {
                let content: Value = serde_json::from_str(response.event_or_content.get())
                    .map_err(CoreError::other)?;
                serde_json::from_value::<Setup>(content)
                    .ok()
                    .filter(|setup| setup.v == 1)
            }
            Err(e) if e.client_api_error_kind() == Some(&ErrorKind::NotFound) => None,
            Err(e) => return Err(CoreError::other(e)),
        };
        Ok(setup.map(Setup::cleaned).unwrap_or(Setup {
            v: 1,
            topics: Vec::new(),
            rules: Vec::new(),
            locked: Vec::new(),
        }))
    }

    /// Sendet den fertigen Inhalt einer Nachricht.
    pub(super) async fn send_raw_message(
        &self,
        room_id: &str,
        content: &Value,
    ) -> Result<(), CoreError> {
        let raw = Raw::new(content).map_err(CoreError::other)?;
        self.edits.remember(raw.json());
        self.room(room_id)?
            .send_queue()
            .send_raw(raw.cast_unchecked(), "m.room.message".to_owned())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Laedt ein Bild oder Video hoch und beschreibt es, noch ohne Text.
    async fn media_content(
        &self,
        room_id: &str,
        path: &Path,
        details: MediaDetails,
    ) -> Result<Value, CoreError> {
        let room = self.room(room_id)?;
        let mime = mime_guess::from_path(path).first_or_octet_stream();
        let (source, kind, info) = if mime.type_() == mime_guess::mime::VIDEO {
            let (source, info) = self.upload_video(&room, path, &mime, details).await?;
            (source, "m.video", serde_json::to_value(info))
        } else {
            let (source, info) = self.upload_image(&room, path, details.size).await?;
            (source, "m.image", serde_json::to_value(info))
        };
        let mut content = serde_json::to_value(source).map_err(CoreError::other)?;
        content["msgtype"] = kind.into();
        content["info"] = info.map_err(CoreError::other)?;
        content["filename"] = path
            .file_name()
            .map_or("Bild".into(), |name| name.to_string_lossy().into());
        Ok(content)
    }

    async fn upload_video(
        &self,
        room: &Room,
        path: &Path,
        mime: &mime_guess::Mime,
        details: MediaDetails,
    ) -> Result<(MediaSource, VideoInfo), CoreError> {
        let bytes = tokio::fs::read(path)
            .await
            .map_err(|_| CoreError::FileNotReadable)?;
        let mut info = VideoInfo::new();
        info.mimetype = Some(mime.to_string());
        info.size = UInt::new(bytes.len() as u64);
        info.width = details.size.map(|(w, _)| w.into());
        info.height = details.size.map(|(_, h)| h.into());
        info.duration = details.duration_ms.map(Duration::from_millis);
        if let Some(preview) = details.preview {
            let jpeg = mime_guess::mime::IMAGE_JPEG;
            let mut thumbnail = ThumbnailInfo::new();
            thumbnail.mimetype = Some(jpeg.to_string());
            thumbnail.size = UInt::new(preview.jpeg.len() as u64);
            thumbnail.width = Some(preview.width.into());
            thumbnail.height = Some(preview.height.into());
            info.thumbnail_info = Some(Box::new(thumbnail));
            info.thumbnail_source = Some(self.upload(room, &jpeg, preview.jpeg).await?);
        }
        Ok((self.upload(room, mime, bytes).await?, info))
    }
}

async fn send_setup(room: &Room, setup: Setup) -> Result<(), CoreError> {
    let content = serde_json::to_value(setup.cleaned()).map_err(CoreError::other)?;
    room.send_state_event_raw(ROOM_TYPE, "", content)
        .await
        .map(|_| ())
        .map_err(forbidden)
}

fn forbidden(error: matrix_sdk::Error) -> CoreError {
    match error.client_api_error_kind() {
        Some(ErrorKind::Forbidden) => CoreError::ForumForbidden,
        _ => CoreError::other(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event(body: &str, field: Value) -> Raw<Value> {
        let content = json!({ "msgtype": "m.text", "body": body, FIELD: field });
        Raw::new(&json!({ "content": content })).unwrap()
    }

    #[test]
    fn text_und_link_stehen_nur_einmal_im_ereignis() {
        for (text, link) in [
            ("", None),
            ("Zwei\n\nAbsätze", None),
            ("", Some("https://a.de/x")),
            ("Text", Some("https://a.de/x")),
        ] {
            let post = Post {
                title: "Titel".to_owned(),
                text: text.to_owned(),
                link: link.map(ToOwned::to_owned),
                topic: Some("Rezepte".to_owned()),
                spoiler: true,
            };
            let body = post.body();
            let raw = event(&body, serde_json::to_value(post.field()).unwrap());
            assert_eq!(describe(&raw, None, &body), Some(post));
        }
    }

    #[test]
    fn fremde_angaben_werden_geprueft() {
        let read = |field| describe(&event("x", field), None, "x");
        assert_eq!(read(json!({ "v": 2, "title": "T" })), None);
        assert_eq!(read(json!({ "v": 1, "title": " \n" })), None);
        let odd = read(json!({ "v": 1, "title": "A\nB", "link": "javascript:alert(1)" })).unwrap();
        assert_eq!((odd.title.as_str(), odd.link), ("A B", None));
    }

    #[test]
    fn eine_fremde_bearbeitung_aendert_nur_den_text() {
        let original = event("Titel\n\nAlt", json!({ "v": 1, "title": "Titel" }));
        let edit = Raw::new(&json!({ "content": {
            "body": "* Neu", "m.new_content": { "body": "Neu" } } }))
        .unwrap();
        let post = describe(&original, Some(&edit), "Neu").unwrap();
        assert_eq!((post.title.as_str(), post.text.as_str()), ("Titel", "Neu"));
    }

    #[test]
    fn eigene_eingaben_werden_geprueft() {
        let post = |title: &str, link: &str| Post {
            title: title.to_owned(),
            text: String::new(),
            link: Some(link.to_owned()),
            topic: None,
            spoiler: false,
        };
        assert!(post(" ", "").checked().is_err());
        assert!(post("T", "a b").checked().is_err());
        assert!(post("T", "https://").checked().is_err());
        assert_eq!(post("T", " ").checked().unwrap().link, None);
    }
}
