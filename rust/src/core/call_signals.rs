//! Zeichen im Anruf: Hand heben und kurze Reaktionen, in der Form von
//! Element Call, damit beide Seiten sie verstehen.
//!
//! Beide beziehen sich auf das Teilnahme-Ereignis des Absenders. Die Hand ist
//! eine gewoehnliche Reaktion darauf und bleibt oben, bis sie geloescht wird
//! oder die Teilnahme endet. Matrix verschluesselt Reaktionen nicht: Der
//! Server sieht, wer sich meldet. Die kurzen Reaktionen sind verschluesselt.

use std::{collections::HashMap, sync::Mutex};

use futures_util::{Stream, StreamExt};
use matrix_sdk::{
    event_handler::RawEvent,
    room::{IncludeRelations, RelationsOptions},
    ruma::{
        api::Direction,
        events::{
            call::member::CallMemberEventContent, reaction::ReactionEventContent,
            relation::Annotation, relation::RelationType, AnySyncMessageLikeEvent,
            TimelineEventType,
        },
        MilliSecondsSinceUnixEpoch, OwnedEventId, OwnedRoomId, OwnedUserId, RoomId, UInt,
    },
    Client, Room,
};
use matrix_sdk_base::deserialized_responses::RawSyncOrStrippedState;
use serde::Deserialize;
use serde_json::json;
use tokio::sync::broadcast;

use super::{Account, CoreError};

const REACTION_EVENT: &str = "io.element.call.reaction";
const HAND: &str = "🖐️";
/// Aeltere Reaktionen kommen aus einem Nachholen und sind nicht mehr aktuell.
const MAX_REACTION_AGE_MS: u64 = 15_000;
/// Laenger ist kein einzelnes Emoji.
const MAX_EMOJI_BYTES: usize = 64;

#[derive(Debug, Clone, PartialEq, Eq)]
struct Hand {
    user: OwnedUserId,
    /// Die Teilnahme, zu der die Hand gehoert.
    membership: OwnedEventId,
    reaction: OwnedEventId,
    raised_ms: u64,
}

/// Eine kurze Reaktion im laufenden Anruf.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallReaction {
    pub room_id: String,
    pub user_id: String,
    pub emoji: String,
}

pub(super) struct CallSignals {
    hands: std::sync::Arc<Mutex<HashMap<OwnedRoomId, Vec<Hand>>>>,
    hand_changes: broadcast::Sender<()>,
    reactions: broadcast::Sender<CallReaction>,
}

#[derive(Deserialize)]
struct Incoming {
    #[serde(rename = "type")]
    kind: String,
    event_id: OwnedEventId,
    sender: OwnedUserId,
    origin_server_ts: UInt,
    /// Bis Raumversion 10 steht das Ziel einer Loeschung hier, danach im Inhalt.
    redacts: Option<OwnedEventId>,
    #[serde(default)]
    content: Content,
}

#[derive(Default, Deserialize)]
struct Content {
    #[serde(rename = "m.relates_to")]
    relates_to: Option<Relation>,
    emoji: Option<String>,
    redacts: Option<OwnedEventId>,
}

#[derive(Deserialize)]
struct Relation {
    event_id: Option<OwnedEventId>,
    key: Option<String>,
}

impl Incoming {
    fn hand(&self) -> Option<Hand> {
        let relation = self.content.relates_to.as_ref()?;
        (self.kind == "m.reaction" && relation.key.as_deref() == Some(HAND)).then_some(())?;
        Some(Hand {
            user: self.sender.clone(),
            membership: relation.event_id.clone()?,
            reaction: self.event_id.clone(),
            raised_ms: self.origin_server_ts.into(),
        })
    }
}

impl CallSignals {
    pub(super) fn start(client: &Client) -> Self {
        let signals = Self {
            hands: Default::default(),
            hand_changes: broadcast::channel(16).0,
            reactions: broadcast::channel(64).0,
        };
        let hands = signals.hands.clone();
        let hand_changes = signals.hand_changes.clone();
        let reactions = signals.reactions.clone();
        client.add_event_handler(
            // Alle Nachrichten-Ereignisse: Die Reaktionen haben keinen eigenen
            // Typ im SDK.
            move |_: AnySyncMessageLikeEvent, raw: RawEvent, room: Room| {
                let hands = hands.clone();
                let hand_changes = hand_changes.clone();
                let reactions = reactions.clone();
                async move {
                    let Ok(event) = serde_json::from_str::<Incoming>(raw.get()) else {
                        return;
                    };
                    if let Some(hand) = event.hand() {
                        add_hand(&hands, room.room_id(), hand);
                        let _ = hand_changes.send(());
                    } else if event.kind == "m.room.redaction" {
                        let gone = event.redacts.or(event.content.redacts);
                        let removed = gone.is_some_and(|id| remove_hand(&hands, &room, &id));
                        if removed {
                            let _ = hand_changes.send(());
                        }
                    } else if event.kind == REACTION_EVENT {
                        if let Some(reaction) = to_reaction(event, &room).await {
                            let _ = reactions.send(reaction);
                        }
                    }
                }
            },
        );
        signals
    }
}

fn add_hand(hands: &Mutex<HashMap<OwnedRoomId, Vec<Hand>>>, room_id: &RoomId, hand: Hand) {
    let mut hands = hands.lock().unwrap();
    let hands = hands.entry(room_id.to_owned()).or_default();
    if !hands.iter().any(|h| h.reaction == hand.reaction) {
        hands.push(hand);
        hands.sort_by_key(|h| h.raised_ms);
    }
}

fn remove_hand(
    hands: &Mutex<HashMap<OwnedRoomId, Vec<Hand>>>,
    room: &Room,
    reaction: &OwnedEventId,
) -> bool {
    let mut hands = hands.lock().unwrap();
    let Some(hands) = hands.get_mut(room.room_id()) else {
        return false;
    };
    let before = hands.len();
    hands.retain(|h| h.reaction != *reaction);
    hands.len() != before
}

async fn to_reaction(event: Incoming, room: &Room) -> Option<CallReaction> {
    let sent: u64 = event.origin_server_ts.into();
    let now: u64 = MilliSecondsSinceUnixEpoch::now().get().into();
    let emoji = event.content.emoji.filter(|e| {
        !e.is_empty() && e.len() <= MAX_EMOJI_BYTES && !e.contains(char::is_whitespace)
    })?;
    let target = event.content.relates_to?.event_id?;
    let valid = now.saturating_sub(sent) <= MAX_REACTION_AGE_MS
        && memberships(room).await.get(&target) == Some(&event.sender);
    valid.then(|| CallReaction {
        room_id: room.room_id().to_string(),
        user_id: event.sender.to_string(),
        emoji,
    })
}

/// Die laufenden Teilnahmen am Anruf und wem sie gehoeren.
async fn memberships(room: &Room) -> HashMap<OwnedEventId, OwnedUserId> {
    let active = room.active_room_call_participants();
    let events = room
        .get_state_events_static::<CallMemberEventContent>()
        .await
        .unwrap_or_default();
    events
        .into_iter()
        .filter_map(|raw| match raw {
            RawSyncOrStrippedState::Sync(raw) => raw.deserialize().ok(),
            RawSyncOrStrippedState::Stripped(_) => None,
        })
        .filter_map(|event| event.as_original().cloned())
        .filter(|event| {
            !event
                .content
                .active_memberships(Some(event.origin_server_ts))
                .is_empty()
                && active.contains(&event.sender)
        })
        .map(|event| (event.event_id, event.sender))
        .collect()
}

/// Wer sich schon gemeldet hatte, bevor man dazukam.
async fn earlier_hands(room: &Room) -> Vec<Hand> {
    let mut hands = Vec::new();
    for (membership, user) in memberships(room).await {
        let options = RelationsOptions {
            dir: Direction::Backward,
            limit: Some(UInt::from(20u8)),
            include_relations: IncludeRelations::RelationsOfTypeAndEventType(
                RelationType::Annotation,
                TimelineEventType::Reaction,
            ),
            ..Default::default()
        };
        let Ok(relations) = room.relations(membership, options).await else {
            continue;
        };
        hands.extend(
            relations
                .chunk
                .iter()
                .filter_map(|event| serde_json::from_str::<Incoming>(event.raw().json().get()).ok())
                .filter_map(|event| event.hand())
                .filter(|hand| hand.user == user),
        );
    }
    hands
}

impl Account {
    /// Wer im Anruf die Hand gehoben hat, die erste Meldung zuerst.
    pub async fn call_hands(&self, room_id: &str) -> Vec<String> {
        let Some(room) = RoomId::parse(room_id)
            .ok()
            .and_then(|id| self.client.get_room(&id))
        else {
            return Vec::new();
        };
        let raised = {
            let hands = self.call_signals.hands.lock().unwrap();
            hands.get(room.room_id()).cloned().unwrap_or_default()
        };
        if raised.is_empty() {
            return Vec::new();
        }
        let memberships = memberships(&room).await;
        let mut users: Vec<String> = Vec::new();
        for hand in raised {
            let user = hand.user.to_string();
            if memberships.get(&hand.membership) == Some(&hand.user) && !users.contains(&user) {
                users.push(user);
            }
        }
        users
    }

    /// Meldet sich, wenn jemand die Hand hebt oder senkt.
    pub fn call_hand_updates(&self) -> impl Stream<Item = ()> + use<> {
        updates(self.call_signals.hand_changes.subscribe())
    }

    /// Kurze Reaktionen aus allen Anrufen, auch die eigenen.
    pub fn call_reactions(&self) -> impl Stream<Item = CallReaction> + use<> {
        updates(self.call_signals.reactions.subscribe())
    }

    /// Hebt oder senkt die eigene Hand im laufenden Anruf.
    pub async fn set_call_hand(&self, room_id: &str, raised: bool) -> Result<(), CoreError> {
        let (room, membership) = self.own_membership(room_id).await?;
        let own = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        let mine: Vec<Hand> = {
            let hands = self.call_signals.hands.lock().unwrap();
            let hands = hands.get(room.room_id()).into_iter().flatten();
            hands
                .filter(|h| h.user == own && h.membership == membership)
                .cloned()
                .collect()
        };
        if raised && mine.is_empty() {
            let content =
                ReactionEventContent::new(Annotation::new(membership.clone(), HAND.to_owned()));
            let sent = room.send(content).await.map_err(CoreError::other)?;
            add_hand(
                &self.call_signals.hands,
                room.room_id(),
                Hand {
                    user: own.to_owned(),
                    membership,
                    reaction: sent.response.event_id,
                    raised_ms: MilliSecondsSinceUnixEpoch::now().get().into(),
                },
            );
        } else if !raised {
            for hand in mine {
                room.redact(&hand.reaction, None, None)
                    .await
                    .map_err(CoreError::other)?;
                remove_hand(&self.call_signals.hands, &room, &hand.reaction);
            }
        }
        let _ = self.call_signals.hand_changes.send(());
        Ok(())
    }

    /// Zeigt den anderen im Anruf kurz ein Emoji.
    pub async fn send_call_reaction(&self, room_id: &str, emoji: &str) -> Result<(), CoreError> {
        let (room, membership) = self.own_membership(room_id).await?;
        let content = json!({
            "m.relates_to": { "rel_type": "m.reference", "event_id": membership },
            "emoji": emoji,
            // Element Call sucht dazu einen Klang und nimmt sonst einen allgemeinen.
            "name": "generic",
        });
        room.send_raw(REACTION_EVENT, content)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Holt nach, wer sich vor dem eigenen Beitritt gemeldet hat.
    pub(super) fn load_call_hands(&self, room: Room) {
        let hands = self.call_signals.hands.clone();
        let changes = self.call_signals.hand_changes.clone();
        tokio::spawn(async move {
            for hand in earlier_hands(&room).await {
                add_hand(&hands, room.room_id(), hand);
            }
            let _ = changes.send(());
        });
    }

    async fn own_membership(&self, room_id: &str) -> Result<(Room, OwnedEventId), CoreError> {
        let room = self.joined_room(room_id)?;
        let calls = self.calls.lock().await;
        let call = calls.get(room.room_id()).ok_or(CoreError::NotInCall)?;
        Ok((room, call.membership.event_id()))
    }
}

fn updates<T: Clone + Send + 'static>(
    receiver: broadcast::Receiver<T>,
) -> impl Stream<Item = T> + use<T> {
    use broadcast::error::RecvError;
    futures_util::stream::unfold(receiver, |mut receiver| async move {
        loop {
            match receiver.recv().await {
                Ok(value) => return Some((value, receiver)),
                Err(RecvError::Lagged(_)) => continue,
                Err(RecvError::Closed) => return None,
            }
        }
    })
    .boxed()
}
