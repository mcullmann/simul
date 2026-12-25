//! Foren fuer die Oberflaeche.

use std::path::Path;

use super::account::MediaInfo;
use crate::core;
use crate::slots::{account, for_room};

fn text(error: core::CoreError) -> String {
    error.to_string()
}

/// Ein Beitrag eines Forums.
pub struct PostInfo {
    pub title: String,
    /// Der Text, wie er getippt wurde.
    pub text_body: String,
    pub link: Option<String>,
    /// Eines der Themen des Forums.
    pub topic: Option<String>,
    /// Verdeckt, bis man ihn sehen will.
    pub spoiler: bool,
}

/// Wie ein Forum eingerichtet ist und was das eigene Konto dort darf.
pub struct ForumInfo {
    pub about: String,
    /// Hat nur ein oeffentliches Forum.
    pub address: Option<String>,
    pub topics: Vec<String>,
    pub rules: Vec<String>,
    /// Beitraege, unter denen niemand mehr kommentieren soll.
    pub locked: Vec<String>,
    pub can_manage: bool,
    pub can_pin: bool,
    pub can_delete: bool,
}

impl From<core::Post> for PostInfo {
    fn from(post: core::Post) -> Self {
        Self {
            title: post.title,
            text_body: post.text,
            link: post.link,
            topic: post.topic,
            spoiler: post.spoiler,
        }
    }
}

impl From<PostInfo> for core::Post {
    fn from(post: PostInfo) -> Self {
        Self {
            title: post.title,
            text: post.text_body,
            link: post.link,
            topic: post.topic,
            spoiler: post.spoiler,
        }
    }
}

pub enum VoteKind {
    Up,
    Down,
    None,
}

/// Legt ein Forum an und liefert seine ID. `group_id` ist die Community selbst
/// oder eine ihrer Kategorien.
pub async fn create_forum(
    community_id: String,
    group_id: String,
    name: String,
    encrypted: bool,
) -> Result<String, String> {
    account()
        .await?
        .create_forum(&community_id, &group_id, &name, encrypted)
        .await
        .map_err(text)
}

/// Wie das Forum gerade eingerichtet ist, frisch vom Server.
pub async fn forum(room_id: String) -> Result<ForumInfo, String> {
    let forum = for_room(&room_id)
        .await?
        .forum(&room_id)
        .await
        .map_err(text)?;
    Ok(ForumInfo {
        about: forum.about,
        address: forum.address,
        topics: forum.topics,
        rules: forum.rules,
        locked: forum.locked,
        can_manage: forum.can_manage,
        can_pin: forum.can_pin,
        can_delete: forum.can_delete,
    })
}

pub async fn set_up_forum(
    room_id: String,
    about: String,
    topics: Vec<String>,
    rules: Vec<String>,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .set_up_forum(&room_id, &about, topics, rules)
        .await
        .map_err(text)
}

/// Sperrt die Kommentare unter einem Beitrag oder gibt sie wieder frei.
pub async fn lock_post(room_id: String, event_id: String, locked: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .lock_post(&room_id, &event_id, locked)
        .await
        .map_err(text)
}

/// Meldet eine Nachricht denen, die den eigenen Server betreiben.
pub async fn report_message(
    room_id: String,
    event_id: String,
    reason: String,
) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .report_message(&room_id, &event_id, &reason)
        .await
        .map_err(text)
}

/// Stellt einen Beitrag ins Forum, auf Wunsch mit dem Bild oder Video unter `path`.
pub async fn send_post(
    room_id: String,
    post: PostInfo,
    path: Option<String>,
    details: MediaInfo,
) -> Result<(), String> {
    let media = path.as_deref().map(|p| (Path::new(p), details.into()));
    for_room(&room_id)
        .await?
        .send_post(&room_id, post.into(), media)
        .await
        .map_err(text)
}

pub async fn edit_post(room_id: String, event_id: String, post: PostInfo) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .edit_post(&room_id, &event_id, post.into())
        .await
        .map_err(text)
}

/// Stimmt ab. `chat` ist das Forum oder die Unterhaltung mit den Kommentaren.
pub async fn vote_message(chat: String, event_id: String, vote: VoteKind) -> Result<(), String> {
    let vote = match vote {
        VoteKind::Up => core::Vote::Up,
        VoteKind::Down => core::Vote::Down,
        VoteKind::None => core::Vote::None,
    };
    for_room(&chat)
        .await?
        .vote_message(&chat, &event_id, vote)
        .await
        .map_err(text)
}

/// Ein gemerkter Beitrag oder Kommentar.
pub struct SavedInfo {
    pub room_id: String,
    pub event_id: String,
    /// Der Beitrag, zu dem ein Kommentar gehoert.
    pub post_id: Option<String>,
    /// Fehlt, wenn er geloescht oder hier nicht lesbar ist.
    pub title: Option<String>,
    pub room_name: Option<String>,
}

/// Ein oeffentliches Forum aus dem Verzeichnis eines Servers.
pub struct FoundForumInfo {
    pub id: String,
    pub name: String,
    pub about: String,
    pub members: u64,
    pub is_joined: bool,
    /// Ueber diesen Server geht der Beitritt.
    pub server: Option<String>,
}

/// Ein eben angelegtes oeffentliches Forum.
pub struct PublicForumInfo {
    pub id: String,
    pub address: String,
    /// Ob der Server es im Verzeichnis fuehrt.
    pub is_listed: bool,
}

/// Merkt einen Beitrag oder Kommentar fuer spaeter oder vergisst ihn.
pub async fn save_post(room_id: String, event_id: String, saved: bool) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .save_post(&room_id, &event_id, saved)
        .await
        .map_err(text)
}

/// Die Kennungen von allem, was gemerkt ist.
pub async fn saved_ids() -> Result<Vec<String>, String> {
    account().await?.saved_ids().await.map_err(text)
}

/// Alles Gemerkte mit Titel, das zuletzt Gemerkte zuerst.
pub async fn saved_posts() -> Result<Vec<SavedInfo>, String> {
    let saved = account().await?.saved_posts().await.map_err(text)?;
    Ok(saved
        .into_iter()
        .map(|s| SavedInfo {
            room_id: s.room_id,
            event_id: s.event_id,
            post_id: s.post_id,
            title: s.title,
            room_name: s.room_name,
        })
        .collect())
}

/// Legt ein Forum an, das jeder finden, lesen und betreten kann.
pub async fn create_public_forum(name: String, about: String) -> Result<PublicForumInfo, String> {
    let forum = account()
        .await?
        .create_public_forum(&name, &about)
        .await
        .map_err(text)?;
    Ok(PublicForumInfo {
        id: forum.id,
        address: forum.address,
        is_listed: forum.is_listed,
    })
}

/// Sucht oeffentliche Foren, ohne `server` beim eigenen. `query` darf auch die
/// Adresse eines Forums sein.
pub async fn find_forums(
    query: String,
    server: Option<String>,
) -> Result<Vec<FoundForumInfo>, String> {
    let found = account()
        .await?
        .find_forums(&query, server.as_deref())
        .await
        .map_err(text)?;
    Ok(found
        .into_iter()
        .map(|f| FoundForumInfo {
            id: f.id,
            name: f.name,
            about: f.about,
            members: f.members,
            is_joined: f.is_joined,
            server: f.server,
        })
        .collect())
}

/// Tritt einem oeffentlichen Forum bei, das `server` genannt hat.
pub async fn join_public_forum(room_id: String, server: Option<String>) -> Result<(), String> {
    for_room(&room_id)
        .await?
        .join_public_forum(&room_id, server.as_deref())
        .await
        .map_err(text)
}
