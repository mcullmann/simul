//! Nachrichten, die erst spaeter hinausgehen sollen. Sie warten verschluesselt
//! auf diesem Geraet: Server bieten das bisher kaum an, und so erfaehrt der
//! Server auch nichts davon. Dafuer muss Simul zur gewaehlten Zeit laufen.

use serde::{Deserialize, Serialize};

use super::{Account, CoreError, Mention};

const KEY: &[u8] = b"app.simul.scheduled";

/// Ein Text, der auf seine Zeit wartet.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScheduledText {
    pub id: u64,
    /// Kennung des Chats oder der Unterhaltung.
    pub chat: String,
    pub text: String,
    pub mentions: Vec<Mention>,
    pub at_ms: u64,
}

impl Account {
    /// Merkt einen Text fuer den Zeitpunkt `at_ms` vor.
    pub async fn schedule_text(
        &self,
        chat: &str,
        text: &str,
        mentions: Vec<Mention>,
        at_ms: u64,
    ) -> Result<(), CoreError> {
        self.room(chat)?;
        let _guard = self.scheduled.lock().await;
        let mut all = self.load_scheduled().await?;
        all.push(ScheduledText {
            id: all.iter().map(|s| s.id).max().unwrap_or(0) + 1,
            chat: chat.to_owned(),
            text: text.to_owned(),
            mentions,
            at_ms,
        });
        self.store_scheduled(&all).await
    }

    /// Was noch wartet, das Naechste zuerst.
    pub async fn scheduled_texts(&self) -> Result<Vec<ScheduledText>, CoreError> {
        let _guard = self.scheduled.lock().await;
        let mut all = self.load_scheduled().await?;
        all.sort_by_key(|s| s.at_ms);
        Ok(all)
    }

    pub async fn cancel_scheduled(&self, id: u64) -> Result<(), CoreError> {
        let _guard = self.scheduled.lock().await;
        let mut all = self.load_scheduled().await?;
        all.retain(|s| s.id != id);
        self.store_scheduled(&all).await
    }

    /// Schickt ab, was bis `now_ms` hinaus soll. Liefert die Anzahl. Fehlt die
    /// Verbindung, uebernimmt die Sende-Warteschlange des SDK.
    pub async fn send_scheduled(&self, now_ms: u64) -> Result<u32, CoreError> {
        let _guard = self.scheduled.lock().await;
        let mut waiting = self.load_scheduled().await?;
        let mut due: Vec<_> = waiting
            .iter()
            .filter(|s| s.at_ms <= now_ms)
            .cloned()
            .collect();
        due.sort_by_key(|s| s.at_ms);
        let mut sent = 0;
        for item in due {
            // Geht es nicht, etwa weil der Chat verlassen ist, bleibt der Text
            // liegen, statt still zu verschwinden.
            let done = self.send_text(&item.chat, &item.text, &item.mentions).await;
            if done.is_err() {
                continue;
            }
            waiting.retain(|s| s.id != item.id);
            self.store_scheduled(&waiting).await?;
            sent += 1;
        }
        Ok(sent)
    }

    async fn load_scheduled(&self) -> Result<Vec<ScheduledText>, CoreError> {
        let stored = self
            .client
            .state_store()
            .get_custom_value(KEY)
            .await
            .map_err(CoreError::other)?;
        match stored {
            Some(json) => serde_json::from_slice(&json).map_err(CoreError::other),
            None => Ok(Vec::new()),
        }
    }

    async fn store_scheduled(&self, all: &[ScheduledText]) -> Result<(), CoreError> {
        let json = serde_json::to_vec(all).map_err(CoreError::other)?;
        self.client
            .state_store()
            .set_custom_value(KEY, json)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}
