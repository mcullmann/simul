//! Unterhaltungen zu einer Nachricht (Threads).
//!
//! Eine Unterhaltung hat dieselben Funktionen wie ihr Chat. Deshalb nimmt der
//! Kern ueberall, wo er eine Chat-Kennung erwartet, auch die Kennung einer
//! Unterhaltung: die des Raums, dann `|`, dann die der ersten Nachricht. In
//! Raum-Kennungen, wie Server sie vergeben, kommt `|` nicht vor.

use matrix_sdk::ruma::{EventId, OwnedEventId, OwnedRoomId, RoomId};

use super::CoreError;

const SEPARATOR: char = '|';

/// Ein Chat oder eine Unterhaltung darin.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub(super) struct ChatId {
    pub room: OwnedRoomId,
    /// Die Nachricht, mit der die Unterhaltung beginnt.
    pub thread: Option<OwnedEventId>,
}

impl ChatId {
    pub fn parse(id: &str) -> Result<Self, CoreError> {
        let (room, thread) = match id.split_once(SEPARATOR) {
            Some((room, thread)) => (room, Some(thread)),
            None => (id, None),
        };
        Ok(Self {
            room: RoomId::parse(room).map_err(|_| CoreError::RoomNotFound)?,
            thread: thread
                .map(EventId::parse)
                .transpose()
                .map_err(|_| CoreError::MessageNotFound)?,
        })
    }
}

/// Die Kennung der Unterhaltung, die mit der Nachricht `event_id` beginnt.
pub fn thread_id(room_id: &str, event_id: &str) -> String {
    format!("{room_id}{SEPARATOR}{event_id}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kennung_hin_und_zurueck() {
        let chat = ChatId::parse("!a:matrix.test").unwrap();
        assert_eq!((chat.room.as_str(), chat.thread), ("!a:matrix.test", None));
        let id = thread_id("!a:matrix.test", "$b");
        let chat = ChatId::parse(&id).unwrap();
        assert_eq!(chat.room, "!a:matrix.test");
        assert_eq!(chat.thread.unwrap(), "$b");
        assert!(ChatId::parse("a|$b").is_err());
        assert!(ChatId::parse("!a:matrix.test|b").is_err());
    }
}
