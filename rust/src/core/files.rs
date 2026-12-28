//! Die Dateien eines Chats auf einen Blick. Wie die Suche kennt die Uebersicht
//! nur, was dieses Geraet schon geladen und entschluesselt hat.

use matrix_sdk::ruma::events::{
    room::message::Relation, AnySyncMessageLikeEvent, AnySyncTimelineEvent, SyncMessageLikeEvent,
};

use super::{account::shared_file, Account, Attachment, CoreError, MessageKind};

/// Eine Datei aus dem Verlauf eines Chats.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SharedFile {
    pub event_id: String,
    pub kind: MessageKind,
    pub sender: String,
    pub sender_name: Option<String>,
    pub timestamp_ms: u64,
    pub attachment: Attachment,
}

impl Account {
    /// Bilder und Dateien eines Chats, neueste zuerst. Sprachnachrichten
    /// gehoeren nicht dazu, ihr Name sagt nichts.
    pub async fn shared_files(&self, room_id: &str) -> Result<Vec<SharedFile>, CoreError> {
        let room = self.room(room_id)?;
        let mut files = Vec::new();
        for raw in self.stored_events(&room).await? {
            let Ok(AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomMessage(
                SyncMessageLikeEvent::Original(event),
            ))) = raw.deserialize()
            else {
                continue;
            };
            // Bearbeiten laesst sich nur die Bildunterschrift.
            if matches!(event.content.relates_to, Some(Relation::Replacement(_))) {
                continue;
            }
            let Some((kind, attachment)) = shared_file(&event.content.msgtype) else {
                continue;
            };
            let member = room.get_member_no_sync(&event.sender).await.ok().flatten();
            files.push(SharedFile {
                event_id: event.event_id.to_string(),
                kind,
                sender: event.sender.to_string(),
                sender_name: member.and_then(|m| m.display_name().map(ToOwned::to_owned)),
                timestamp_ms: event.origin_server_ts.0.into(),
                attachment,
            });
        }
        files.sort_by_key(|f| std::cmp::Reverse(f.timestamp_ms));
        Ok(files)
    }
}
