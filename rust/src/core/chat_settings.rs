//! Was jemand fuer sich an einem Chat einstellt, und Weiterleiten. Matrix legt
//! diese Einstellungen im Konto ab: Sie gelten auf allen eigenen Geraeten, die
//! anderen im Chat erfahren nichts davon.

use matrix_sdk::{
    notification_settings::{NotificationSettings, RoomNotificationMode},
    ruma::{events::room::message::RoomMessageEventContent, EventId},
};
use matrix_sdk_base::{ComposerDraft, ComposerDraftType};
use matrix_sdk_ui::timeline::MsgLikeKind;

use super::{forum, thread::ChatId, Account, CoreError};

/// Worueber ein Chat benachrichtigt.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Notify {
    All,
    Mentions,
    Nothing,
}

impl Account {
    pub(super) async fn notification_settings(&self) -> &NotificationSettings {
        self.notification_settings
            .get_or_init(|| self.client.notification_settings())
            .await
    }

    pub async fn set_notify(&self, room_id: &str, notify: Notify) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let settings = self.notification_settings().await;
        let done = match notify {
            Notify::All => {
                settings
                    .delete_user_defined_room_rules(room.room_id())
                    .await
            }
            Notify::Mentions => {
                let mode = RoomNotificationMode::MentionsAndKeywordsOnly;
                settings
                    .set_room_notification_mode(room.room_id(), mode)
                    .await
            }
            Notify::Nothing => {
                let mode = RoomNotificationMode::Mute;
                settings
                    .set_room_notification_mode(room.room_id(), mode)
                    .await
            }
        };
        done.map_err(CoreError::other)?;
        let _ = self.room_changes.send(());
        Ok(())
    }

    /// Favoriten stehen in der Chatliste oben.
    pub async fn set_favourite(&self, room_id: &str, favourite: bool) -> Result<(), CoreError> {
        self.room(room_id)?
            .set_is_favourite(favourite, None)
            .await
            .map_err(CoreError::other)
    }

    /// Merkt den Chat als ungelesen vor, bis er wieder geoeffnet wird.
    pub async fn mark_unread(&self, room_id: &str) -> Result<(), CoreError> {
        self.room(room_id)?
            .set_unread_flag(true)
            .await
            .map_err(CoreError::other)
    }

    /// Der angefangene Text eines Chats. Liegt nur verschluesselt auf diesem
    /// Geraet.
    pub async fn draft(&self, room_id: &str) -> Result<Option<String>, CoreError> {
        let thread = ChatId::parse(room_id)?.thread;
        let room = self.room(room_id)?;
        let draft = room.load_composer_draft(thread.as_deref()).await;
        Ok(draft.map_err(CoreError::other)?.map(|d| d.plain_text))
    }

    pub async fn set_draft(&self, room_id: &str, text: &str) -> Result<(), CoreError> {
        let thread = ChatId::parse(room_id)?.thread;
        let room = self.room(room_id)?;
        let done = if text.trim().is_empty() {
            room.clear_composer_draft(thread.as_deref()).await
        } else {
            let draft = ComposerDraft {
                plain_text: text.to_owned(),
                html_text: None,
                draft_type: ComposerDraftType::NewMessage,
                attachments: Vec::new(),
            };
            room.save_composer_draft(draft, thread.as_deref()).await
        };
        done.map_err(CoreError::other)
    }

    /// Schickt den Inhalt einer Nachricht in einen anderen Chat. Anhaenge werden
    /// nicht neu hochgeladen. Absender, Zitat und Erwaehnungen gehen nicht mit.
    pub async fn forward(
        &self,
        room_id: &str,
        event_id: &str,
        target: &str,
    ) -> Result<(), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let item = self
            .timeline(room_id)
            .await?
            .item_by_event_id(&event_id)
            .await
            .ok_or(CoreError::MessageNotFound)?;
        // Ein Beitrag bleibt auch in einem anderen Chat einer.
        if let Some(post) = item.latest_json().and_then(forum::reposted) {
            return self.send_raw_message(target, &post).await;
        }
        let content = match item.content().as_msglike().map(|c| &c.kind) {
            Some(MsgLikeKind::Message(message)) => {
                RoomMessageEventContent::new(message.msgtype().clone()).into()
            }
            Some(MsgLikeKind::Sticker(sticker)) => {
                let mut content = sticker.content().clone();
                // Der Bezug gehoert zum alten Chat.
                content.relates_to = None;
                content.into()
            }
            _ => return Err(CoreError::NotForwardable),
        };
        self.timeline(target)
            .await?
            .send(content)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}
