//! Gemeinsame Helfer fuer Integrationstests gegen den lokalen Wegwerf-Testserver.
#![allow(dead_code)]

use std::{
    sync::atomic::{AtomicU64, Ordering},
    time::Duration,
};

use matrix_sdk::{
    ruma::api::client::{account::register::v3::Request as RegisterRequest, uiaa},
    Client,
};
use rust_lib_messenger::core::Account;

static HOMESERVER_ENV: std::sync::OnceLock<(&'static str, &'static str)> =
    std::sync::OnceLock::new();

/// Stellt die Tests dieser Datei auf die Anruf-Testumgebung (Synapse) um.
pub fn use_call_homeserver() {
    let _ = HOMESERVER_ENV.set(("MESSENGER_CALLTEST_HOMESERVER", "http://127.0.0.1:6168"));
}

pub fn homeserver() -> String {
    let (variable, fallback) = HOMESERVER_ENV
        .get()
        .copied()
        .unwrap_or(("MESSENGER_TEST_HOMESERVER", "http://127.0.0.1:6167"));
    let url = std::env::var(variable).unwrap_or_else(|_| fallback.to_owned());
    assert!(
        url.starts_with("http://127.0.0.1:") || url.starts_with("http://localhost:"),
        "Tests laufen nur gegen einen lokalen Testserver, nicht gegen {url}"
    );
    url
}

/// Die Uhr allein genuegt nicht: Tests laufen nebeneinander, und zwei mit
/// demselben Namen teilten sich eine Datenbank.
pub fn unique(prefix: &str) -> String {
    static COUNT: AtomicU64 = AtomicU64::new(0);
    let count = COUNT.fetch_add(1, Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    format!("{prefix}{nanos}x{count}")
}

/// Legt einen Wegwerf-Testbenutzer auf dem Testserver an.
///
/// Verlangt der Testserver ein Registrierungstoken, kommt es aus der
/// Umgebungsvariable `MESSENGER_TEST_REGISTRATION_TOKEN` und wird nie ausgegeben.
pub async fn register_test_user(username: &str, password: &str) {
    let client = Client::builder()
        .homeserver_url(homeserver())
        .build()
        .await
        .expect("Testserver nicht erreichbar");
    let request = |auth: Option<uiaa::AuthData>| {
        let mut request = RegisterRequest::new();
        request.username = Some(username.to_owned());
        request.password = Some(password.to_owned());
        request.auth = auth;
        request
    };

    // Erster Schritt ohne Auth: Der Server antwortet mit der UIAA-Sitzung.
    let session = match client.matrix_auth().register(request(None)).await {
        Ok(_) => return,
        Err(e) => e
            .as_uiaa_response()
            .and_then(|info| info.session.clone())
            .expect("Testserver lieferte keine UIAA-Sitzung"),
    };

    let auth = match std::env::var("MESSENGER_TEST_REGISTRATION_TOKEN") {
        Ok(token) if !token.is_empty() => {
            let mut data = uiaa::RegistrationToken::new(token);
            data.session = Some(session);
            uiaa::AuthData::RegistrationToken(data)
        }
        _ => {
            let mut data = uiaa::Dummy::new();
            data.session = Some(session);
            uiaa::AuthData::Dummy(data)
        }
    };
    if client
        .matrix_auth()
        .register(request(Some(auth)))
        .await
        .is_err()
    {
        // Fehlertext bewusst nicht ausgeben: Er koennte das Token enthalten.
        panic!("Registrierung am Testserver fehlgeschlagen");
    }
}

/// Ein leeres Wegwerf-Verzeichnis fuer die lokale Datenbank eines Tests.
pub fn temp_dir(prefix: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(unique(&format!("messenger-test-{prefix}-")));
    std::fs::create_dir(&dir).expect("Verzeichnis sollte neu sein");
    dir
}

pub const PASSPHRASE: &str = "nur-ein-testwert";

pub async fn new_account(prefix: &str) -> (Account, String, String, std::path::PathBuf) {
    let username = unique(prefix);
    let password = unique("pw-");
    register_test_user(&username, &password).await;
    let dir = temp_dir(prefix);
    let (account, session_json) =
        Account::login(&homeserver(), &username, &password, &dir, PASSPHRASE)
            .await
            .expect("Anmeldung sollte gelingen");
    account.start_sync();
    (account, session_json, username, dir)
}

/// Wartet, bis `check` etwas liefert, hoechstens 60 Sekunden.
pub async fn eventually<T, F, Fut>(what: &str, mut check: F) -> T
where
    F: FnMut() -> Fut,
    Fut: std::future::Future<Output = Option<T>>,
{
    for _ in 0..600 {
        if let Some(value) = check().await {
            return value;
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    panic!("Zeit abgelaufen: {what}");
}

/// Zwei frische Konten in einem gemeinsamen, verschluesselten Direktchat.
pub async fn pair() -> (Account, Account, String) {
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let room_id = anna
        .start_direct_chat(&format!("@{bert_name}:matrix.test"))
        .await
        .expect("Direktchat anlegen");
    eventually("Einladung bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.is_invite)
    })
    .await;
    bert.join(&room_id).await.expect("Beitreten");
    eventually("Bert im Raum aus Annas Sicht", || async {
        (anna.joined_member_count(&room_id).await == Some(2)).then_some(())
    })
    .await;
    eventually("verschluesselter Raum bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && !r.is_invite && r.is_encrypted)
    })
    .await;
    (anna, bert, room_id)
}

/// Anna mit einer neuen Community, der Bert auf Einladung beigetreten ist.
pub async fn community_with_guest() -> (Account, Account, String) {
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let id = anna.create_community("Verein").await.unwrap();
    anna.invite(&id, &format!("@{bert_name}:matrix.test"))
        .await
        .expect("Einladen");
    eventually("Einladung in die Community", || async {
        let all = bert.communities().await;
        all.into_iter()
            .find(|c| c.id == id && c.is_invite && c.name == "Verein")
    })
    .await;
    bert.join(&id).await.expect("Community beitreten");
    eventually("Bert in der Community", || async {
        let all = bert.communities().await;
        all.into_iter().find(|c| c.id == id && !c.is_invite)
    })
    .await;
    (anna, bert, id)
}

/// Pfad zu einem Programm aus `rust/examples`. Je nach Cargo-Version liegen die
/// Tests unterschiedlich tief unter `target/debug`, die Beispiele immer in
/// `target/debug/examples`.
pub fn example(name: &str) -> std::path::PathBuf {
    let test = std::env::current_exe().unwrap();
    test.ancestors()
        .map(|dir| dir.join("examples").join(name))
        .find(|path| path.is_file())
        .unwrap_or_else(|| panic!("{name} fehlt: cargo build --examples"))
}

/// Leitet zum Testserver weiter und haelt Antworten auf Beitritte zurueck. So
/// erfaehrt der Client vom Beitritt zuerst ueber den Abgleich.
pub fn slow_join_proxy(delay: Duration) -> String {
    use std::io::{Read, Write};
    use std::net::{Shutdown, TcpListener, TcpStream};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;

    let target = homeserver();
    let target = target
        .trim_start_matches("http://")
        .trim_end_matches('/')
        .to_owned();
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());

    fn copy(mut from: TcpStream, mut to: TcpStream, mut on_data: impl FnMut(&[u8])) {
        let mut buffer = [0; 16 * 1024];
        while let Ok(length @ 1..) = from.read(&mut buffer) {
            on_data(&buffer[..length]);
            if to.write_all(&buffer[..length]).is_err() {
                break;
            }
        }
        let _ = to.shutdown(Shutdown::Write);
    }

    std::thread::spawn(move || {
        for client in listener.incoming().flatten() {
            let Ok(server) = TcpStream::connect(&target) else {
                continue;
            };
            let joining = Arc::new(AtomicBool::new(false));
            let (to_server, from_server) = (server.try_clone().unwrap(), server);
            let (from_client, to_client) = (client.try_clone().unwrap(), client);
            let flag = joining.clone();
            std::thread::spawn(move || {
                copy(from_client, to_server, |data| {
                    let line = data.split(|b| *b == b'\r').next().unwrap_or_default();
                    let line = String::from_utf8_lossy(line);
                    if line.starts_with("POST ") && line.contains("/join") {
                        flag.store(true, Ordering::SeqCst);
                    }
                });
            });
            std::thread::spawn(move || {
                copy(from_server, to_client, |_| {
                    if joining.swap(false, Ordering::SeqCst) {
                        std::thread::sleep(delay);
                    }
                });
            });
        }
    });
    url
}

/// Eine Leitung zum Testserver, die sich trennen laesst.
pub struct Line {
    pub url: String,
    up: std::sync::Arc<std::sync::atomic::AtomicBool>,
    open: std::sync::Arc<std::sync::Mutex<Vec<std::net::TcpStream>>>,
    mute: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl Line {
    pub fn new() -> Self {
        use std::io::{Read, Write};
        use std::net::{Shutdown, TcpListener, TcpStream};
        use std::sync::atomic::Ordering;

        let target = homeserver();
        let target = target
            .trim_start_matches("http://")
            .trim_end_matches('/')
            .to_owned();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let line = Self {
            url: format!("http://{}", listener.local_addr().unwrap()),
            up: std::sync::Arc::new(true.into()),
            open: std::sync::Arc::default(),
            mute: std::sync::Arc::default(),
        };
        let (up, open, mute) = (line.up.clone(), line.open.clone(), line.mute.clone());
        std::thread::spawn(move || {
            for client in listener.incoming().flatten() {
                if !up.load(Ordering::SeqCst) {
                    continue;
                }
                if mute.load(Ordering::SeqCst) {
                    open.lock().unwrap().push(client);
                    continue;
                }
                let Ok(server) = TcpStream::connect(&target) else {
                    continue;
                };
                for (from, to) in [(&client, &server), (&server, &client)] {
                    let (mut from, mut to) = (from.try_clone().unwrap(), to.try_clone().unwrap());
                    let mute = mute.clone();
                    std::thread::spawn(move || {
                        let mut buffer = [0; 8192];
                        while let Ok(read @ 1..) = from.read(&mut buffer) {
                            // Stumm heisst: Es kommt an und verschwindet.
                            if !mute.load(Ordering::SeqCst)
                                && to.write_all(&buffer[..read]).is_err()
                            {
                                break;
                            }
                        }
                        let _ = to.shutdown(Shutdown::Both);
                    });
                }
                open.lock().unwrap().extend([client, server]);
            }
        });
        line
    }

    pub fn cut(&self) {
        self.up.store(false, std::sync::atomic::Ordering::SeqCst);
        for stream in self.open.lock().unwrap().drain(..) {
            let _ = stream.shutdown(std::net::Shutdown::Both);
        }
    }

    /// Laesst Verbindungen bestehen und nimmt neue an, antwortet aber nicht mehr.
    pub fn mute(&self) {
        self.mute.store(true, std::sync::atomic::Ordering::SeqCst);
    }

    pub fn mend(&self) {
        self.up.store(true, std::sync::atomic::Ordering::SeqCst);
    }
}
