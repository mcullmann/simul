//! Loeschen ohne Netz. Die Loeschung selbst wartet in der Sende-Warteschlange
//! des SDK. Bearbeitungen kennt aber vielleicht nur der Server, etwa wenn sie
//! von einem anderen eigenen Geraet stammen, und dort blieben sie lesbar.
//! Deshalb fragt Simul nach, sobald das Netz wieder da ist, auch nach einem
//! Neustart. Bis dahin haelt sie die Loeschung auf: Ist eine Nachricht weg,
//! nennt der Server ihre Bearbeitungen nicht mehr.

use std::{collections::HashSet, sync::Arc, time::Duration};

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

pub(super) struct Shared {
    client: Client,
    lock: Mutex<()>,
    settling: Mutex<()>,
    added: Notify,
}

impl Erased {
    pub(super) async fn start(client: &Client) -> Self {
        let shared = Arc::new(Shared {
            client: client.clone(),
            lock: Mutex::default(),
            settling: Mutex::default(),
            added: Notify::new(),
        });
        if !shared.load().await.unwrap_or_default().is_empty() {
            client.send_queue().set_enabled(false).await;
        }
        let task = tokio::spawn(run(shared.clone()));
        Self { shared, task }
    }

    /// Merkt vor, die Bearbeitungen der Nachricht nachzuloeschen.
    pub(super) async fn remember(&self, entry: Entry) -> Result<(), CoreError> {
        let room = self.shared.client.get_room(&entry.0);
        self.shared
            .change(|all| {
                if !all.contains(&entry) {
                    all.push(entry);
                }
                if let Some(room) = room {
                    room.send_queue().set_enabled(false);
                }
            })
            .await?;
        self.shared.added.notify_one();
        Ok(())
    }

    pub(super) fn shared(&self) -> Arc<Shared> {
        self.shared.clone()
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
        self.save(&all).await
    }

    async fn save(&self, all: &[Entry]) -> Result<(), CoreError> {
        let json = serde_json::to_vec(all).map_err(CoreError::other)?;
        self.client
            .state_store()
            .set_custom_value(KEY, json)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Loescht, was vorgemerkt ist, und laesst danach die Warteschlangen
    /// weitersenden, die nach einem Netzfehler stehen. Raeume, in denen noch
    /// etwas offen ist, warten weiter. Sagt, ob alles erledigt ist.
    pub(super) async fn settle(&self) -> bool {
        let _guard = self.settling.lock().await;
        for entry in self.load().await.unwrap_or_default() {
            match self.erase(&entry).await {
                Err(e) if is_passing(&e) => {}
                // Scheitert das Merken, wird nur noch einmal nachgesehen.
                _ => {
                    let _ = self.change(|all| all.retain(|e| *e != entry)).await;
                }
            }
        }
        // Inzwischen kann etwas dazugekommen sein. Mit der Sperre kommt bis
        // zum Schluss nichts mehr.
        let _guard = self.lock.lock().await;
        let open: HashSet<_> = match self.load().await {
            Ok(all) => all.into_iter().map(|(room, _)| room).collect(),
            Err(_) => return false,
        };
        if open.is_empty() {
            self.client.send_queue().set_enabled(true).await;
            return true;
        }
        let store = self.client.state_store();
        for id in store
            .load_rooms_with_unsent_requests()
            .await
            .unwrap_or_default()
        {
            if let Some(room) = self.client.get_room(&id).filter(|_| !open.contains(&id)) {
                room.send_queue().set_enabled(true);
            }
        }
        false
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

/// Ob es spaeter gelingen kann: Der Server ist nicht zu erreichen oder gerade
/// gestoert.
pub(super) fn is_passing(error: &matrix_sdk::Error) -> bool {
    let offline =
        matches!(error, matrix_sdk::Error::Http(e) if matches!(**e, HttpError::Reqwest(_)));
    let status = error.as_client_api_error().map(|e| e.status_code.as_u16());
    offline || status.is_some_and(|s| s == 429 || s >= 500)
}

async fn run(shared: Arc<Shared>) {
    let mut pause = PAUSE;
    loop {
        if shared.settle().await {
            pause = PAUSE;
            shared.added.notified().await;
        } else {
            tokio::select! {
                () = tokio::time::sleep(pause) => pause = (pause * 2).min(MAX_PAUSE),
                () = shared.added.notified() => pause = PAUSE,
            }
        }
    }
}
