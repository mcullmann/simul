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
}

impl From<core::Post> for PostInfo {
    fn from(post: core::Post) -> Self {
        Self {
            title: post.title,
            text_body: post.text,
            link: post.link,
        }
    }
}

impl From<PostInfo> for core::Post {
    fn from(post: PostInfo) -> Self {
        Self {
            title: post.title,
            text: post.text_body,
            link: post.link,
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
