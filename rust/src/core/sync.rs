//! Der Abgleich mit dem Server. Kann der Server Sliding Sync (MSC4186), kommt
//! zuerst das Neueste, unabhaengig davon, wie viele Raeume das Konto hat.
//! Sonst laeuft der urspruengliche Abgleich.

use std::{
    collections::BTreeSet,
    sync::{Arc, Mutex},
    time::Duration,
};

use matrix_sdk::{
    config::{RequestConfig, SyncSettings},
    ruma::{OwnedRoomId, RoomId},
    Client, LoopCtrl, SessionChange,
};
use matrix_sdk_ui::sync_service::{State, SyncService};
use tokio::{
    sync::{
        broadcast::{error::RecvError, Receiver},
        watch,
    },
    task::JoinHandle,
};

use super::{erased::Shared as Erased, Connection, SyncMode};

/// Pause, bevor nach einem Fehler neu verbunden wird.
const RETRY_DELAY: Duration = Duration::from_secs(3);

/// Pause, bevor eine stehen gebliebene Sende-Warteschlange weitermacht. Sie
/// waechst mit jedem Fehler bis zum zweiten Wert.
const SEND_DELAY: Duration = Duration::from_secs(5);
const MAX_SEND_DELAY: Duration = Duration::from_secs(60);

pub(super) struct Syncer {
    client: Client,
    erased: Arc<Erased>,
    shared: Arc<Shared>,
    task: Mutex<Option<JoinHandle<()>>>,
}

#[derive(Default)]
struct Shared {
    mode: Mutex<Option<SyncMode>>,
    service: tokio::sync::Mutex<Option<Arc<SyncService>>>,
    /// Geoeffnete Chats. Fuer sie holt Sliding Sync mehr als die letzte Nachricht.
    open_rooms: Mutex<BTreeSet<OwnedRoomId>>,
    connection: watch::Sender<Connection>,
}

impl Shared {
    fn set(&self, connection: Connection) {
        self.connection.send_if_modified(|now| {
            let changed = *now != connection;
            *now = connection;
            changed
        });
    }
}

impl Syncer {
    pub(super) fn new(client: Client, erased: Arc<Erased>) -> Self {
        Self {
            client,
            erased,
            shared: Arc::default(),
            task: Mutex::new(None),
        }
    }

    /// Startet den Abgleich im Hintergrund. `mode` erzwingt eine Art; ohne
    /// Angabe entscheidet, was der Server kann.
    pub(super) fn start(&self, mode: Option<SyncMode>) {
        let mut task = self.task.lock().unwrap();
        if task.is_some() {
            return;
        }
        let client = self.client.clone();
        let shared = self.shared.clone();
        let erased = self.erased.clone();
        *task = Some(tokio::spawn(async move {
            let ended = signed_out(client.subscribe_to_session_changes());
            tokio::select! {
                () = run(&client, &shared, mode) => {}
                () = resume_sending(&client, &erased, shared.connection.subscribe()) => {}
                // Neu verbinden hilft dann nicht mehr, nur neu anmelden.
                () = ended => {}
            }
            let service = shared.service.lock().await.take();
            if let Some(service) = service {
                service.stop().await;
            }
            shared.set(Connection::SignedOut);
        }));
    }

    /// Wie es um die Verbindung steht, und jede Aenderung daran.
    pub(super) fn connection(&self) -> watch::Receiver<Connection> {
        self.shared.connection.subscribe()
    }

    pub(super) async fn stop(&self) {
        let task = self.task.lock().unwrap().take();
        if let Some(task) = task {
            task.abort();
            // Erst wenn die Aufgabe wirklich beendet ist, kann sie keinen
            // neuen Dienst mehr anlegen.
            let _ = task.await;
        }
        let service = self.shared.service.lock().await.take();
        if let Some(service) = service {
            service.stop().await;
        }
    }

    pub(super) fn mode(&self) -> Option<SyncMode> {
        *self.shared.mode.lock().unwrap()
    }

    /// Ein Chat wurde geoeffnet: ab jetzt mehr von ihm abgleichen.
    pub(super) async fn open_room(&self, room_id: &RoomId) {
        let new = self
            .shared
            .open_rooms
            .lock()
            .unwrap()
            .insert(room_id.to_owned());
        if new {
            if let Some(service) = &*self.shared.service.lock().await {
                subscribe(service, &self.shared).await;
            }
        }
    }

    /// Haelt die letzte Nachricht eines Raums fuer die Chatliste aktuell.
    /// Mehrfach aufrufen schadet nicht.
    pub(super) async fn watch_latest_message(&self, room_id: &RoomId) {
        if let Some(latest) = self.client.latest_events().await {
            // Scheitert das, fehlt nur die Vorschau.
            let _ = latest.listen_to_room(room_id).await;
        }
    }
}

impl Drop for Syncer {
    fn drop(&mut self) {
        if let Some(task) = self.task.lock().unwrap().take() {
            task.abort();
        }
        // Der Dienst laeuft in eigenen Aufgaben und endet nicht von selbst.
        let service = self
            .shared
            .service
            .try_lock()
            .ok()
            .and_then(|mut service| service.take());
        if let (Some(service), Ok(runtime)) = (service, tokio::runtime::Handle::try_current()) {
            runtime.spawn(async move { service.stop().await });
        }
    }
}

/// Gleicht ab und verbindet nach jedem Fehler neu.
async fn run(client: &Client, shared: &Shared, mode: Option<SyncMode>) {
    loop {
        let mode = match mode {
            Some(mode) => Some(mode),
            None => detect(client).await,
        };
        *shared.mode.lock().unwrap() = mode;
        match mode {
            Some(SyncMode::Sliding) => sliding(client, shared).await,
            Some(SyncMode::Classic) => {
                // Kehrt nur im Fehlerfall zurueck.
                let _ = client
                    .sync_with_callback(classic_settings(), |_| async {
                        shared.set(Connection::Online);
                        LoopCtrl::Continue
                    })
                    .await;
            }
            // Server nicht erreichbar, noch nichts ueber ihn bekannt.
            None => {}
        }
        shared.set(Connection::Offline);
        tokio::time::sleep(RETRY_DELAY).await;
    }
}

/// Kehrt zurueck, sobald der Server die Anmeldung nicht mehr annimmt, etwa
/// weil das Geraet woanders abgemeldet wurde.
async fn signed_out(mut changes: Receiver<SessionChange>) {
    loop {
        match changes.recv().await {
            Ok(SessionChange::UnknownToken(_)) => return,
            Ok(_) | Err(RecvError::Lagged(_)) => {}
            Err(RecvError::Closed) => std::future::pending().await,
        }
    }
}

/// Nach einem Netzfehler haelt das SDK die Sende-Warteschlange eines Chats an.
/// Das hier laesst sie von selbst weiterlaufen.
async fn resume_sending(
    client: &Client,
    erased: &Erased,
    mut connection: watch::Receiver<Connection>,
) {
    let mut errors = client.send_queue().subscribe_errors();
    let mut delay = SEND_DELAY;
    loop {
        tokio::select! {
            error = errors.recv() => match error {
                Ok(error) if !error.is_recoverable => continue,
                Ok(_) | Err(RecvError::Lagged(_)) => {
                    tokio::time::sleep(delay).await;
                    delay = (delay * 2).min(MAX_SEND_DELAY);
                }
                Err(RecvError::Closed) => std::future::pending().await,
            },
            changed = connection.changed() => {
                if changed.is_err() {
                    std::future::pending().await
                }
                if *connection.borrow_and_update() != Connection::Online {
                    continue;
                }
                delay = SEND_DELAY;
            }
        }
        erased.settle().await;
    }
}

/// Fragt, was der Server kann. `None`, wenn er gerade nicht erreichbar ist.
async fn detect(client: &Client) -> Option<SyncMode> {
    client.supported_versions().await.ok()?;
    let versions = client.available_sliding_sync_versions().await;
    let Some(version) = versions.into_iter().next() else {
        return Some(SyncMode::Classic);
    };
    if hides_invites(client).await? {
        return Some(SyncMode::Classic);
    }
    client.set_sliding_sync_version(version);
    Some(SyncMode::Sliding)
}

/// Conduit meldet Sliding Sync, liefert darueber aber keine Einladungen: Neue
/// Chats blieben unsichtbar. `None`, wenn der Server nicht erreichbar ist.
///
/// Im Zweifel ist der urspruengliche Abgleich nur langsamer, nie falsch.
async fn hides_invites(client: &Client) -> Option<bool> {
    let quick = Duration::from_secs(5);
    let answer = async {
        let url = client
            .homeserver()
            .join("/_matrix/federation/v1/version")
            .ok()?;
        let request = client.http_client().raw().get(url).timeout(quick);
        request.send().await.ok()?.text().await.ok()
    };
    if let Some(answer) = answer.await {
        return Some(is_conduit(&answer));
    }
    // Viele Server geben diese Auskunft nicht. Dann zaehlt nur, ob sie da sind.
    let config = RequestConfig::short_retry().timeout(quick);
    client
        .fetch_server_versions(Some(config))
        .await
        .ok()
        .map(|_| false)
}

/// Erkennt Conduit an seiner Auskunft ueber Name und Version, oder an der
/// Absage, die es bei abgeschalteter Foederation gibt.
fn is_conduit(answer: &str) -> bool {
    let Ok(json) = serde_json::from_str::<serde_json::Value>(answer) else {
        return false;
    };
    json["server"]["name"]
        .as_str()
        .is_some_and(|name| name.eq_ignore_ascii_case("conduit"))
        || json["error"] == "Federation is disabled."
}

/// Gleicht ueber Sliding Sync ab, bis ein Fehler auftritt, der sich nicht
/// durch Warten auf die Verbindung loest.
async fn sliding(client: &Client, shared: &Shared) {
    let Ok(service) = SyncService::builder(client.clone())
        .with_offline_mode()
        .build()
        .await
    else {
        return;
    };
    let service = Arc::new(service);
    let mut state = service.state();
    *shared.service.lock().await = Some(service.clone());
    subscribe(&service, shared).await;
    service.start().await;
    loop {
        match state.get() {
            State::Error(_) | State::Terminated => break,
            State::Running => shared.set(Connection::Online),
            State::Offline => shared.set(Connection::Offline),
            State::Idle => {}
        }
        if state.next().await.is_none() {
            break;
        }
    }
    shared.service.lock().await.take();
}

async fn subscribe(service: &SyncService, shared: &Shared) {
    let rooms: Vec<_> = shared.open_rooms.lock().unwrap().iter().cloned().collect();
    let rooms: Vec<&RoomId> = rooms.iter().map(AsRef::as_ref).collect();
    service
        .room_list_service()
        .set_room_subscriptions(&rooms)
        .await;
}

/// Einstellungen fuer den urspruenglichen Abgleich: Mitglieder werden erst bei
/// Bedarf geladen. Das spart bei grossen Raeumen viel Zeit, und nur so liefert
/// Synapse die Mitgliederzahlen eines Raums mit.
pub(super) fn classic_settings() -> SyncSettings {
    use matrix_sdk::ruma::api::client::filter::{FilterDefinition, LazyLoadOptions};
    let mut filter = FilterDefinition::default();
    let lazy = LazyLoadOptions::Enabled {
        include_redundant_members: false,
    };
    filter.room.state.lazy_load_options = lazy;
    filter.room.timeline.lazy_load_options = lazy;
    SyncSettings::default().filter(filter.into())
}

#[cfg(test)]
mod tests {
    use super::is_conduit;

    #[test]
    fn nur_conduit_wird_als_conduit_erkannt() {
        assert!(is_conduit(
            r#"{"server":{"name":"Conduit","version":"0.10.0"}}"#
        ));
        assert!(is_conduit(
            r#"{"errcode":"M_UNKNOWN","error":"Federation is disabled."}"#
        ));
        assert!(!is_conduit(
            r#"{"server":{"name":"Synapse","version":"1.167.1"}}"#
        ));
        assert!(!is_conduit(
            r#"{"errcode":"M_UNRECOGNIZED","error":"Unrecognized request"}"#
        ));
        assert!(!is_conduit("<html>404</html>"));
    }
}
