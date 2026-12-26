//! Der eigene Status („Urlaub“) nach MSC4426, wie ihn auch Element benutzt. Er
//! steht im Profil: Sehen kann ihn jeder, der die Matrix-ID kennt, und der
//! Server.

use matrix_sdk::{
    ruma::{
        api::error::ErrorKind,
        profile::{ProfileFieldName, ProfileFieldValue},
        UserId,
    },
    Error,
};

use super::{Account, CoreError};

/// Grenzen aus MSC4426, in Bytes.
const MAX_TEXT: usize = 256;
const MAX_EMOJI: usize = 32;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Status {
    pub emoji: String,
    pub text: String,
}

impl Account {
    /// Der Status eines Kontos. `None`, wenn es keinen hat oder der Server das
    /// nicht kennt.
    pub async fn status(&self, user_id: &str) -> Result<Option<Status>, CoreError> {
        let user_id = UserId::parse(user_id).map_err(|_| CoreError::InvalidUserId)?;
        let field = self
            .client
            .account()
            .fetch_profile_field_of(user_id, ProfileFieldName::Status)
            .await;
        match field {
            Ok(Some(ProfileFieldValue::Status(field))) => {
                let status = Status {
                    emoji: cut(field.emoji.trim(), MAX_EMOJI),
                    text: cut(&one_line(&field.text), MAX_TEXT),
                };
                let empty = status.emoji.is_empty() && status.text.is_empty();
                Ok((!empty).then_some(status))
            }
            Ok(_) => Ok(None),
            Err(error) if unsupported(&error) => Ok(None),
            Err(error) => Err(CoreError::other(error)),
        }
    }

    /// Setzt den eigenen Status, beide Felder leer entfernen ihn.
    pub async fn set_status(&self, emoji: &str, text: &str) -> Result<(), CoreError> {
        let emoji = cut(emoji.trim(), MAX_EMOJI);
        let text = cut(&one_line(text), MAX_TEXT);
        let account = self.client.account();
        let done = if emoji.is_empty() && text.is_empty() {
            account.clear_status().await
        } else {
            account.set_status(emoji, text).await
        };
        done.map_err(|error| match unsupported(&error) {
            true => CoreError::StatusUnsupported,
            false => CoreError::other(error),
        })
    }
}

/// Der Server kennt das Feld nicht, oder es ist nicht gesetzt.
fn unsupported(error: &Error) -> bool {
    matches!(
        error.client_api_error_kind(),
        Some(ErrorKind::NotFound | ErrorKind::Unrecognized)
    )
}

fn one_line(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Kuerzt auf hoechstens `max` Bytes, ohne ein Zeichen zu zerschneiden.
fn cut(text: &str, max: usize) -> String {
    let end = (0..=max.min(text.len()))
        .rev()
        .find(|&i| text.is_char_boundary(i));
    text[..end.unwrap_or(0)].to_owned()
}

#[cfg(test)]
mod tests {
    use super::cut;

    #[test]
    fn kuerzen_zerschneidet_kein_zeichen() {
        assert_eq!(cut("Grün", 3), "Gr");
        assert_eq!(cut("Grün", 4), "Grü");
        assert_eq!(cut("🌴", 32), "🌴");
    }
}
