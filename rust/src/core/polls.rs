//! Umfragen nach MSC3381, unter den vorlaeufigen Namen, die auch Element
//! benutzt. In verschluesselten Chats sind Frage und Stimmen verschluesselt.

use matrix_sdk::ruma::{
    events::poll::{
        start::PollKind,
        unstable_end::UnstablePollEndEventContent,
        unstable_response::UnstablePollResponseEventContent,
        unstable_start::{
            NewUnstablePollStartEventContent, UnstablePollAnswer, UnstablePollAnswers,
            UnstablePollStartContentBlock, UnstablePollStartEventContent,
        },
    },
    EventId, OwnedEventId, UInt,
};
use matrix_sdk_ui::timeline::{MsgLikeKind, PollState};

use super::{Account, CoreError};

/// Eine Umfrage und ihr Stand.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Poll {
    pub question: String,
    pub answers: Vec<PollAnswer>,
    /// So viele Antworten darf jeder waehlen.
    pub max_selections: u32,
    /// Die Stimmen sollen erst am Ende zu sehen sein. Sie stehen trotzdem
    /// hier; verbergen muss sie die Oberflaeche.
    pub hidden: bool,
    pub ended: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PollAnswer {
    pub id: String,
    pub text: String,
    /// Matrix-IDs derer, die so gestimmt haben.
    pub voters: Vec<String>,
}

pub(super) fn to_poll(state: &PollState) -> Poll {
    let mut result = state.results();
    let answers = result
        .answers
        .into_iter()
        .map(|answer| PollAnswer {
            voters: result
                .votes
                .remove(&answer.id)
                .unwrap_or_default()
                .iter()
                .map(ToString::to_string)
                .collect(),
            id: answer.id,
            text: answer.text,
        })
        .collect();
    Poll {
        question: result.question,
        answers,
        max_selections: u32::try_from(result.max_selections).unwrap_or(u32::MAX),
        hidden: result.kind != PollKind::Disclosed,
        ended: result.end_time.is_some(),
    }
}

impl Account {
    /// Stellt eine Frage mit zwei bis zwanzig Antworten.
    pub async fn create_poll(
        &self,
        room_id: &str,
        question: &str,
        answers: &[String],
        multiple: bool,
        hidden: bool,
    ) -> Result<(), CoreError> {
        let question = question.trim();
        let texts: Vec<&str> = answers
            .iter()
            .map(|a| a.trim())
            .filter(|a| !a.is_empty())
            .collect();
        let options: Vec<_> = texts
            .iter()
            .enumerate()
            .map(|(i, text)| UnstablePollAnswer::new(i.to_string(), *text))
            .collect();
        let count = options.len();
        let options = UnstablePollAnswers::try_from(options)
            .ok()
            .filter(|_| count >= 2 && !question.is_empty())
            .ok_or(CoreError::InvalidPoll)?;
        let mut block = UnstablePollStartContentBlock::new(question, options);
        block.kind = if hidden {
            PollKind::Undisclosed
        } else {
            PollKind::Disclosed
        };
        if multiple {
            block.max_selections = UInt::try_from(count).map_err(CoreError::other)?;
        }
        // Fuer Clients ohne Umfragen.
        let mut fallback = question.to_owned();
        for (i, text) in texts.iter().enumerate() {
            fallback.push_str(&format!("\n{}. {text}", i + 1));
        }
        let content = NewUnstablePollStartEventContent::plain_text(fallback, block);
        self.timeline(room_id)
            .await?
            .send(UnstablePollStartEventContent::from(content).into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Stimmt ab. Die neue Auswahl ersetzt die vorige, eine leere nimmt die
    /// Stimme zurueck.
    pub async fn vote(
        &self,
        room_id: &str,
        event_id: &str,
        answers: Vec<String>,
    ) -> Result<(), CoreError> {
        let (poll_id, poll, _) = self.poll(room_id, event_id).await?;
        if poll.ended {
            return Err(CoreError::PollEnded);
        }
        let content = UnstablePollResponseEventContent::new(answers, poll_id);
        self.timeline(room_id)
            .await?
            .send(content.into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Beendet eine eigene Umfrage.
    pub async fn end_poll(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let (poll_id, poll, own) = self.poll(room_id, event_id).await?;
        if poll.ended || !own {
            return Err(CoreError::PollEnded);
        }
        let content = UnstablePollEndEventContent::new("Die Umfrage ist beendet.", poll_id);
        self.timeline(room_id)
            .await?
            .send(content.into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    async fn poll(
        &self,
        room_id: &str,
        event_id: &str,
    ) -> Result<(OwnedEventId, Poll, bool), CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let item = self
            .timeline(room_id)
            .await?
            .item_by_event_id(&event_id)
            .await
            .ok_or(CoreError::MessageNotFound)?;
        let kind = item.content().as_msglike().map(|content| &content.kind);
        match kind {
            Some(MsgLikeKind::Poll(state)) => Ok((event_id, to_poll(state), item.is_own())),
            _ => Err(CoreError::MessageNotFound),
        }
    }
}
