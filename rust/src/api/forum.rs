//! Foren fuer die Oberflaeche.

use std::path::Path;

use super::account::account;
use crate::core;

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
    let forum = account().await?.forum(&room_id).await.map_err(text)?;
    Ok(ForumInfo {
        about: forum.about,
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
    account()
        .await?
        .set_up_forum(&room_id, &about, topics, rules)
        .await
        .map_err(text)
}

/// Sperrt die Kommentare unter einem Beitrag oder gibt sie wieder frei.
pub async fn lock_post(room_id: String, event_id: String, locked: bool) -> Result<(), String> {
    account()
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
    account()
        .await?
        .report_message(&room_id, &event_id, &reason)
        .await
        .map_err(text)
}

/// Stellt einen Beitrag ins Forum, auf Wunsch mit dem Bild unter `image`.
pub async fn send_post(
    room_id: String,
    post: PostInfo,
    image: Option<String>,
    width: Option<u32>,
    height: Option<u32>,
) -> Result<(), String> {
    let image = image.as_deref().map(|p| (Path::new(p), width.zip(height)));
    account()
        .await?
        .send_post(&room_id, post.into(), image)
        .await
        .map_err(text)
}

pub async fn edit_post(room_id: String, event_id: String, post: PostInfo) -> Result<(), String> {
    account()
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
    account()
        .await?
        .vote_message(&chat, &event_id, vote)
        .await
        .map_err(text)
}
