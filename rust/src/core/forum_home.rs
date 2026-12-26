//! Was ueber ein einzelnes Forum hinausgeht: gemerkte Beitraege und
//! oeffentliche Foren.
//!
//! Gemerkt wird in den Kontodaten, damit es auf jedem Geraet da ist. Die liest
//! der Server mit, deshalb stehen dort nur Kennungen und keine Titel.

use futures_util::{stream, StreamExt};
use matrix_sdk::{
    ruma::{
        api::client::{
            directory::get_public_rooms_filtered::v3::Request as DirectoryRequest,
            room::{
                create_room::v3::{CreationContent, Request as CreateRoomRequest, RoomPreset},
                Visibility,
            },
        },
        api::error::ErrorKind,
        directory::RoomTypeFilter,
        events::{AnyInitialStateEvent, GlobalAccountDataEventType},
        room::{JoinRuleKind, JoinRuleSummary, RoomType},
        serde::Raw,
        EventId, OwnedRoomAliasId, RoomAliasId, RoomId, ServerName,
    },
    RoomState,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::{community, forum, Account, CoreError};

const SAVED: &str = "app.simul.saved";
const MAX_SAVED: usize = 500;
/// So viele Beitraege holt die Liste hoechstens gleichzeitig vom Server.
const PARALLEL: usize = 8;
const MAX_SNIPPET: usize = 200;
/// So viele Seiten des Verzeichnisses sieht eine Suche hoechstens durch.
const MAX_PAGES: usize = 5;

/// Ein gemerkter Beitrag oder Kommentar.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Saved {
    pub room_id: String,
    pub event_id: String,
    /// Der Beitrag, zu dem ein Kommentar gehoert.
    pub post_id: Option<String>,
    /// Titel oder Anfang des Textes. Fehlt, wenn er geloescht ist oder dieses
    /// Geraet ihn nicht lesen kann.
    pub title: Option<String>,
    pub room_name: Option<String>,
}

/// Ein eben angelegtes oeffentliches Forum.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PublicForum {
    pub id: String,
    /// Ueber sie kommt man auch ohne Verzeichnis hinein.
    pub address: String,
    /// Ob der Server es im Verzeichnis fuehrt.
    pub is_listed: bool,
}

/// Ein oeffentliches Forum aus dem Verzeichnis eines Servers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FoundForum {
    pub id: String,
    pub name: String,
    pub about: String,
    pub members: u64,
    pub is_joined: bool,
    /// Wer hinein will, muss anfragen.
    pub on_request: bool,
    /// Die eigene Anfrage ist noch offen.
    pub is_asked: bool,
    /// Ueber diesen Server geht der Beitritt.
    pub server: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct Mark {
    room: String,
    event: String,
}

#[derive(Default, Serialize, Deserialize)]
struct Marks {
    v: u32,
    #[serde(default)]
    posts: Vec<Mark>,
}

impl Marks {
    /// Das Neueste steht hinten; wird es zu viel, faellt das Aelteste weg.
    fn set(&mut self, mark: Mark, saved: bool) {
        self.posts.retain(|m| *m != mark);
        if saved {
            self.posts.push(mark);
        }
        let extra = self.posts.len().saturating_sub(MAX_SAVED);
        self.posts.drain(..extra);
    }
}

fn snippet(content: &Raw<Value>) -> Option<String> {
    if let Some(title) = forum::short_text_of_content(content) {
        return Some(title);
    }
    let body: String = content.get_field("body").ok()??;
    let line = body.split_whitespace().collect::<Vec<_>>().join(" ");
    (!line.is_empty()).then(|| line.chars().take(MAX_SNIPPET).collect())
}

fn thread_root(content: &Raw<Value>) -> Option<String> {
    let relation: Value = content.get_field("m.relates_to").ok()??;
    (relation["rel_type"] == "m.thread")
        .then(|| relation["event_id"].as_str().map(str::to_owned))
        .flatten()
}

pub(super) fn server_name(
    server: Option<&str>,
) -> Result<Option<matrix_sdk::ruma::OwnedServerName>, CoreError> {
    server
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| ServerName::parse(s).map_err(|_| CoreError::InvalidServer))
        .transpose()
}

/// Eine Adresse, wie sie im Verzeichnis steht oder als Link geteilt wird.
fn alias_in(text: &str) -> Option<OwnedRoomAliasId> {
    let text = text.trim();
    let text = text.strip_prefix("https://matrix.to/#/").unwrap_or(text);
    RoomAliasId::parse(text.replace("%23", "#").replace("%3A", ":")).ok()
}

/// Der vordere Teil der Adresse, aus dem Namen gebildet.
fn address_from(name: &str) -> String {
    let mut address = String::new();
    for c in name.to_lowercase().chars() {
        match c {
            'ä' => address.push_str("ae"),
            'ö' => address.push_str("oe"),
            'ü' => address.push_str("ue"),
            'ß' => address.push_str("ss"),
            c if c.is_ascii_alphanumeric() => address.push(c),
            _ if address.is_empty() || address.ends_with('-') => {}
            _ => address.push('-'),
        }
        if address.len() >= 60 {
            break;
        }
    }
    match address.trim_end_matches('-') {
        "" => "forum".to_owned(),
        address => address.to_owned(),
    }
}

impl Account {
    /// Frisch vom Server, sonst ueberschriebe ein Geraet, was ein anderes
    /// gerade gemerkt hat.
    async fn marks(&self) -> Result<Marks, CoreError> {
        let raw = self
            .client
            .account()
            .fetch_account_data(GlobalAccountDataEventType::from(SAVED))
            .await
            .map_err(CoreError::other)?;
        Ok(raw
            .and_then(|raw| raw.deserialize_as_unchecked::<Marks>().ok())
            .unwrap_or_default())
    }

    /// Merkt einen Beitrag oder Kommentar fuer spaeter oder vergisst ihn.
    pub async fn save_post(
        &self,
        room_id: &str,
        event_id: &str,
        saved: bool,
    ) -> Result<(), CoreError> {
        RoomId::parse(room_id).map_err(|_| CoreError::RoomNotFound)?;
        EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let mut marks = self.marks().await?;
        marks.v = 1;
        marks.set(
            Mark {
                room: room_id.to_owned(),
                event: event_id.to_owned(),
            },
            saved,
        );
        self.client
            .account()
            .set_account_data_raw(
                GlobalAccountDataEventType::from(SAVED),
                Raw::new(&marks).map_err(CoreError::other)?.cast_unchecked(),
            )
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Die Kennungen von allem, was gemerkt ist.
    pub async fn saved_ids(&self) -> Result<Vec<String>, CoreError> {
        let marks = self.marks().await?.posts;
        Ok(marks.into_iter().map(|m| m.event).collect())
    }

    /// Alles Gemerkte mit Titel, das zuletzt Gemerkte zuerst.
    pub async fn saved_posts(&self) -> Result<Vec<Saved>, CoreError> {
        let marks = self.marks().await?.posts;
        Ok(stream::iter(marks.into_iter().rev())
            .map(|mark| self.resolve(mark))
            .buffered(PARALLEL)
            .collect()
            .await)
    }

    async fn resolve(&self, mark: Mark) -> Saved {
        let mut saved = Saved {
            room_id: mark.room,
            event_id: mark.event,
            post_id: None,
            title: None,
            room_name: None,
        };
        let (Ok(room), Ok(id)) = (self.room(&saved.room_id), EventId::parse(&saved.event_id))
        else {
            return saved;
        };
        saved.room_name = Some(super::people::room_name(&room).await);
        if let Ok(event) = room.load_or_fetch_event(&id, None).await {
            if let Ok(Some(content)) = event.raw().get_field::<Raw<Value>>("content") {
                saved.title = snippet(&content);
                saved.post_id = thread_root(&content);
            }
        }
        saved
    }

    /// Legt ein Forum an, das jeder finden, lesen und betreten kann. Es ist
    /// nicht verschluesselt, denn geheim waere hier nichts.
    pub async fn create_public_forum(
        &self,
        name: &str,
        about: &str,
    ) -> Result<PublicForum, CoreError> {
        let forum = self
            .create_public_room(
                RoomType::from(forum::ROOM_TYPE),
                name,
                about,
                Vec::new(),
                community::channel_power_levels(),
            )
            .await?;
        self.quiet_forum(&forum.id).await;
        Ok(forum)
    }

    /// Legt einen Raum mit Adresse an, den jeder finden und betreten kann.
    pub(super) async fn create_public_room(
        &self,
        room_type: RoomType,
        name: &str,
        about: &str,
        initial_state: Vec<Raw<AnyInitialStateEvent>>,
        power_levels: Value,
    ) -> Result<PublicForum, CoreError> {
        let mut creation = CreationContent::new();
        creation.room_type = Some(room_type);
        let mut request = CreateRoomRequest::new();
        request.creation_content = Some(Raw::new(&creation).map_err(CoreError::other)?);
        request.name = Some(name.trim().to_owned());
        request.topic = Some(about.trim().to_owned()).filter(|a| !a.is_empty());
        request.preset = Some(RoomPreset::PublicChat);
        request.visibility = Visibility::Public;
        request.initial_state = initial_state;
        request.power_level_content_override = Some(
            Raw::new(&power_levels)
                .map_err(CoreError::other)?
                .cast_unchecked(),
        );
        let address = address_from(name);
        let mut tries = 1;
        let room = loop {
            request.room_alias_name = Some(match tries {
                1 => address.clone(),
                n => format!("{address}-{n}"),
            });
            match self.client.create_room(request.clone()).await {
                Ok(room) => break room,
                Err(e)
                    if tries < 20 && e.client_api_error_kind() == Some(&ErrorKind::RoomInUse) =>
                {
                    tries += 1;
                }
                Err(e) => return Err(CoreError::other(e)),
            }
        };
        let id = room.room_id().to_string();
        // Manche Server legen den Raum an, fuehren ihn aber stillschweigend
        // nicht im Verzeichnis.
        let visibility = room.privacy_settings().get_room_visibility().await;
        Ok(PublicForum {
            address: format!(
                "#{}:{}",
                request.room_alias_name.unwrap_or_default(),
                self.client
                    .user_id()
                    .ok_or(CoreError::InvalidSession)?
                    .server_name()
            ),
            is_listed: matches!(visibility, Ok(Visibility::Public)),
            id,
        })
    }

    /// Der Raum hinter einer Adresse, falls dort einer der gesuchten Art ist.
    async fn room_at(
        &self,
        alias: &RoomAliasId,
        room_types: &[RoomType],
    ) -> Result<Option<(RoomType, FoundForum)>, CoreError> {
        let server = alias.server_name().to_owned();
        let preview = match self
            .client
            .get_room_preview(alias.into(), vec![server.clone()])
            .await
        {
            Ok(preview) => preview,
            Err(e) if e.client_api_error_kind() == Some(&ErrorKind::NotFound) => return Ok(None),
            Err(e) => return Err(CoreError::other(e)),
        };
        let Some(room_type) = preview.room_type.filter(|t| room_types.contains(t)) else {
            return Ok(None);
        };
        let found = FoundForum {
            id: preview.room_id.to_string(),
            name: preview.name.unwrap_or_else(|| alias.to_string()),
            about: preview.topic.unwrap_or_default(),
            members: preview.num_joined_members,
            is_joined: preview.state == Some(RoomState::Joined),
            on_request: matches!(preview.join_rule, Some(JoinRuleSummary::Knock)),
            is_asked: preview.state == Some(RoomState::Knocked),
            server: Some(server.to_string()),
        };
        Ok(Some((room_type, found)))
    }

    /// Sucht oeffentliche Foren im Verzeichnis von `server`, ohne Angabe in dem
    /// des eigenen. Leeres `query` listet alle, eine Adresse wie
    /// `#garten:example.org` fuehrt direkt zum Forum.
    pub async fn find_forums(
        &self,
        query: &str,
        server: Option<&str>,
    ) -> Result<Vec<FoundForum>, CoreError> {
        let types = [RoomType::from(forum::ROOM_TYPE)];
        let found = self.find_public_rooms(&types, query, server).await?;
        Ok(found
            .into_iter()
            .map(|(_, forum)| forum)
            .filter(|forum| !forum.on_request)
            .collect())
    }

    /// Sucht Raeume der genannten Arten, die jeder betreten oder bei denen jeder
    /// anfragen darf.
    pub(super) async fn find_public_rooms(
        &self,
        room_types: &[RoomType],
        query: &str,
        server: Option<&str>,
    ) -> Result<Vec<(RoomType, FoundForum)>, CoreError> {
        if let Some(alias) = alias_in(query) {
            let found = self.room_at(&alias, room_types).await?;
            return Ok(found.into_iter().collect());
        }
        let mut request = DirectoryRequest::new();
        request.server = server_name(server)?;
        let via = request.server.as_ref().map(ToString::to_string);
        request.limit = Some(50u32.into());
        request.filter.generic_search_term =
            Some(query.trim().to_owned()).filter(|q| !q.is_empty());
        request.filter.room_types = room_types
            .iter()
            .map(|t| RoomTypeFilter::from(Some(t.as_str())))
            .collect();
        let mut found = Vec::new();
        for _ in 0..MAX_PAGES {
            let response = self
                .client
                .public_rooms_filtered(request.clone())
                .await
                .map_err(CoreError::other)?;
            for room in response.chunk {
                // Ein alter Server uebergeht den Filter und nennt alles.
                let Some(room_type) = room.room_type.filter(|t| room_types.contains(t)) else {
                    continue;
                };
                let on_request = room.join_rule == JoinRuleKind::Knock;
                if !on_request && room.join_rule != JoinRuleKind::Public {
                    continue;
                }
                let state = self.client.get_room(&room.room_id).map(|r| r.state());
                let entry = FoundForum {
                    is_joined: state == Some(RoomState::Joined),
                    on_request,
                    is_asked: state == Some(RoomState::Knocked),
                    name: room
                        .name
                        .or(room.canonical_alias.map(|a| a.to_string()))
                        .unwrap_or_else(|| room.room_id.to_string()),
                    id: room.room_id.to_string(),
                    about: room.topic.unwrap_or_default(),
                    members: room.num_joined_members.into(),
                    server: via.clone(),
                };
                found.push((room_type, entry));
            }
            request.since = response.next_batch;
            if request.since.is_none() {
                break;
            }
        }
        found.sort_by_key(|(_, f)| std::cmp::Reverse(f.members));
        Ok(found)
    }

    /// Tritt einem oeffentlichen Forum bei, das [`Account::find_forums`] bei
    /// `server` gefunden hat.
    pub async fn join_public_forum(
        &self,
        room_id: &str,
        server: Option<&str>,
    ) -> Result<(), CoreError> {
        self.join_public_room(room_id, server).await?;
        self.quiet_forum(room_id).await;
        Ok(())
    }

    pub(super) async fn join_public_room(
        &self,
        room_id: &str,
        server: Option<&str>,
    ) -> Result<(), CoreError> {
        let id = RoomId::parse(room_id).map_err(|_| CoreError::RoomNotFound)?;
        let via: Vec<_> = server_name(server)?.into_iter().collect();
        self.client
            .join_room_by_id_or_alias((&*id).into(), &via)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn mark(event: usize) -> Mark {
        Mark {
            room: "!r:x".to_owned(),
            event: format!("${event}"),
        }
    }

    #[test]
    fn gemerktes_steht_einmal_da_und_hat_eine_grenze() {
        let mut marks = Marks::default();
        for i in 0..=MAX_SAVED {
            marks.set(mark(i), true);
        }
        assert_eq!(marks.posts.len(), MAX_SAVED);
        assert_eq!(marks.posts[0], mark(1));
        marks.set(mark(1), true);
        assert_eq!(marks.posts.last(), Some(&mark(1)));
        marks.set(mark(1), false);
        assert!(!marks.posts.contains(&mark(1)));
    }

    #[test]
    fn ein_kommentar_kennt_seinen_beitrag() {
        let raw = |value: Value| Raw::new(&value).unwrap();
        let comment = raw(json!({
            "body": "Sehr\n gut",
            "m.relates_to": { "rel_type": "m.thread", "event_id": "$post" },
        }));
        assert_eq!(thread_root(&comment).as_deref(), Some("$post"));
        assert_eq!(snippet(&comment).as_deref(), Some("Sehr gut"));
        let deleted = raw(json!({}));
        assert_eq!(thread_root(&deleted), None);
        assert_eq!(snippet(&deleted), None);
    }

    #[test]
    fn adressen_werden_gebildet_und_erkannt() {
        assert_eq!(address_from("  Gärten & Öfen! "), "gaerten-oefen");
        assert_eq!(address_from("🌻"), "forum");
        let alias = alias_in(" #garten:a.org ").unwrap();
        assert_eq!(alias, "#garten:a.org");
        assert_eq!(
            alias_in("https://matrix.to/#/%23garten%3Aa.org"),
            Some(alias)
        );
        assert_eq!(alias_in("garten"), None);
    }

    #[test]
    fn nur_echte_servernamen_gehen_durch() {
        assert_eq!(server_name(Some("  ")).unwrap(), None);
        assert_eq!(server_name(Some(" a.org ")).unwrap().unwrap(), "a.org");
        assert!(server_name(Some("https://a.org/x")).is_err());
    }
}
