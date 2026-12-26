//! Loeschen ohne Netz. Die Loeschung selbst wartet in der Sende-Warteschlange
//! des SDK. Bearbeitungen kennt aber vielleicht nur der Server, etwa wenn sie
//! von einem anderen eigenen Geraet stammen, und dort blieben sie lesbar.
//! Deshalb fragt Simul nach, sobald das Netz wieder da ist, auch nach einem
//! Neustart.

use std::{sync::Arc, time::Duration};

use matrix_sdk::{
    ruma::{OwnedEventId, OwnedRoomId},
    Client, HttpError,
};
use tokio::{
    sync::{Mutex, Notify},
    task::JoinHandle,
};

use super::{account::edits_of, CoreError};

const KEY: &[u8] = b"app.simul.erased";

/// Pause bis zum naechsten Versuch, solange das Netz fehlt.
const PAUSE: Duration = Duration::from_secs(5);
const MAX_PAUSE: Duration = Duration::from_secs(300);

type Entry = (OwnedRoomId, OwnedEventId);

pub(super) struct Erased {
    shared: Arc<Shared>,
    task: JoinHandle<()>,
}

struct Shared {
    client: Client,
    lock: Mutex<()>,
    added: Notify,
}

impl Erased {
    pub(super) fn start(client: &Client) -> Self {
        let shared = Arc::new(Shared {
            client: client.clone(),
            lock: Mutex::default(),
            added: Notify::new(),
        });
        let task = tokio::spawn(run(shared.clone()));
        Self { shared, task }
    }

    /// Merkt vor, die Bearbeitungen der Nachricht nachzuloeschen.
    pub(super) async fn remember(&self, entry: Entry) -> Result<(), CoreError> {
        self.shared
            .change(|all| {
                if !all.contains(&entry) {
                    all.push(entry);
                }
            })
            .await?;
        self.shared.added.notify_one();
        Ok(())
    }

    pub(super) fn stop(&self) {
        self.task.abort();
    }
}

impl Drop for Erased {
    fn drop(&mut self) {
        self.task.abort();
    }
}

impl Shared {
    async fn load(&self) -> Result<Vec<Entry>, CoreError> {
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

    async fn change(&self, change: impl FnOnce(&mut Vec<Entry>)) -> Result<(), CoreError> {
        let _guard = self.lock.lock().await;
        let mut all = self.load().await?;
        change(&mut all);
        let json = serde_json::to_vec(&all).map_err(CoreError::other)?;
        self.client
            .state_store()
            .set_custom_value(KEY, json)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    async fn erase(&self, (room, event): &Entry) -> matrix_sdk::Result<()> {
        // Wer den Raum verlassen hat, kann dort nichts mehr loeschen.
        let Some(room) = self.client.get_room(room) else {
            return Ok(());
        };
        for edit in edits_of(&room, event).await? {
            room.redact(&edit, None, None).await?;
        }
        Ok(())
    }
}

/// Ob der Server gar nicht zu erreichen war.
pub(super) fn is_offline(error: &matrix_sdk::Error) -> bool {
    matches!(error, matrix_sdk::Error::Http(e) if matches!(**e, HttpError::Reqwest(_)))
}

/// Ob es spaeter gelingen kann.
fn is_passing(error: &matrix_sdk::Error) -> bool {
    let status = error.as_client_api_error().map(|e| e.status_code.as_u16());
    is_offline(error) || status.is_some_and(|s| s == 429 || s >= 500)
}

async fn run(shared: Arc<Shared>) {
    let mut pause = PAUSE;
    loop {
        let waiting = shared.load().await.unwrap_or_default();
        let mut open = false;
        for entry in &waiting {
            match shared.erase(entry).await {
                Err(e) if is_passing(&e) => open = true,
                _ => {
                    // Nach einem Netzfehler steht die Warteschlange, und mit ihr
                    // die Loeschung selbst.
                    shared.client.send_queue().set_enabled(true).await;
                    // Scheitert das Merken, wird nur noch einmal nachgesehen.
                    let _ = shared.change(|all| all.retain(|e| e != entry)).await;
                }
            }
        }
        if open {
            tokio::select! {
                () = tokio::time::sleep(pause) => pause = (pause * 2).min(MAX_PAUSE),
                () = shared.added.notified() => pause = PAUSE,
            }
        } else {
            pause = PAUSE;
            shared.added.notified().await;
        }
    }
}
