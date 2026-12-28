//! Notfall-Betrieb: Der Server faellt aus, die Nachricht kommt trotzdem an.

// Die verschachtelten Futures des SDK sprengen sonst die Grenze des Compilers.
#![recursion_limit = "256"]

mod common;

use std::sync::Arc;

use common::*;
use rust_lib_messenger::core::{
    emergency::{EmergencyConfig, Urgency, Way, Ways},
    Account, Message, SendState,
};
use tokio::{
    io::copy_bidirectional,
    net::{TcpListener, TcpStream},
    sync::watch,
};

/// Eine Leitung zum Testserver, die sich kappen laesst.
struct Line {
    url: String,
    up: Arc<watch::Sender<bool>>,
}

impl Line {
    async fn new() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let server = homeserver()
            .replace("http://", "")
            .replace("localhost", "127.0.0.1");
        let up = Arc::new(watch::channel(true).0);
        let state = up.clone();
        tokio::spawn(async move {
            while let Ok((mut client, _)) = listener.accept().await {
                let mut state = state.subscribe();
                if !*state.borrow_and_update() {
                    continue;
                }
                let server = server.clone();
                tokio::spawn(async move {
                    let Ok(mut server) = TcpStream::connect(server).await else {
                        return;
                    };
                    tokio::select! {
                        _ = copy_bidirectional(&mut client, &mut server) => {}
                        _ = state.changed() => {}
                    }
                });
            }
        });
        Self { url, up }
    }

    fn set(&self, up: bool) {
        self.up.send_replace(up);
    }
}

async fn account_on(line: &Line, name: &str) -> (Account, String) {
    let username = unique(name);
    let password = unique("pw-");
    register_test_user(&username, &password).await;
    let dir = temp_dir(name);
    let (account, _) = Account::login(&line.url, &username, &password, &dir, PASSPHRASE)
        .await
        .expect("Anmelden");
    account.start_sync();
    (account, format!("@{username}:matrix.test"))
}

/// Zwei Konten in einem Chat, jedes an seiner eigenen Leitung.
async fn pair_on_lines() -> [(Account, Line, String); 2] {
    let (one, two) = (Line::new().await, Line::new().await);
    let (anna, anna_id) = account_on(&one, "anna").await;
    let (bert, bert_id) = account_on(&two, "bert").await;
    [(anna, one, anna_id), (bert, two, bert_id)]
}

async fn befriend(anna: &Account, bert: &Account, bert_id: &str) -> String {
    let room_id = anna.start_direct_chat(bert_id).await.expect("Direktchat");
    eventually("Einladung", || async {
        let rooms = bert.rooms().await;
        rooms.into_iter().find(|r| r.id == room_id && r.is_invite)
    })
    .await;
    bert.join(&room_id).await.expect("Beitreten");
    for account in [anna, bert] {
        eventually("verschluesselter Chat zu zweit", || async {
            let rooms = account.rooms().await;
            let ready = rooms.iter().any(|r| r.id == room_id && r.is_encrypted);
            (ready && account.joined_member_count(&room_id).await == Some(2)).then_some(())
        })
        .await;
    }
    room_id
}

fn lan() -> EmergencyConfig {
    EmergencyConfig {
        enabled: true,
        always: false,
        ways: Ways {
            lan: true,
            relay: true,
            ..Default::default()
        },
    }
}

async fn find(account: &Account, room_id: &str, body: &str) -> Vec<Message> {
    let messages = account.messages(room_id).await.unwrap_or_default();
    messages.into_iter().filter(|m| m.body == body).collect()
}

async fn ready(account: &Account, room_id: &str, other: &str) -> bool {
    let status = account.emergency_status().await;
    status
        .rooms
        .iter()
        .any(|r| r.room_id == room_id && r.ready == [other] && r.people == 1)
}

#[tokio::test(flavor = "multi_thread")]
async fn ohne_server_kommt_die_nachricht_im_wlan_an_und_spaeter_nicht_doppelt() {
    let [(anna, anna_line, anna_id), (bert, bert_line, bert_id)] = pair_on_lines().await;
    let room_id = befriend(&anna, &bert, &bert_id).await;

    // Nur Anna hat ihn eingeschaltet: Bert ist nicht erreichbar, und das ist zu
    // sehen.
    anna.configure_emergency(lan()).await;
    eventually("Annas Server gefunden", || async {
        (anna.emergency_status().await.online == Some(true)).then_some(())
    })
    .await;
    assert!(!ready(&anna, &room_id, &bert_id).await);
    bert.configure_emergency(lan()).await;
    eventually("beide vorbereitet", || async {
        (ready(&anna, &room_id, &bert_id).await && ready(&bert, &room_id, &anna_id).await)
            .then_some(())
    })
    .await;
    // Solange der Server da ist, bleiben die Wege aus.
    assert!(!anna.emergency_status().await.net.running);

    anna_line.set(false);
    bert_line.set(false);
    eventually("im WLAN verbunden", || async {
        let linked = |s: Vec<(Way, u32)>| s.contains(&(Way::Lan, 1));
        (linked(anna.emergency_status().await.net.links)
            && linked(bert.emergency_status().await.net.links))
        .then_some(())
    })
    .await;

    anna.send_text(&room_id, "Der Strom ist weg", &[])
        .await
        .unwrap();
    let message = eventually("Nachricht ohne Server", || async {
        find(&bert, &room_id, "Der Strom ist weg").await.pop()
    })
    .await;
    assert_eq!(message.sender, anna_id);
    assert!(!message.is_own);
    let mark = message.emergency.expect("Herkunft");
    assert_eq!((mark.way, mark.pending), (Some(Way::Lan), true));
    let summary = bert
        .rooms()
        .await
        .into_iter()
        .find(|r| r.id == room_id)
        .unwrap();
    assert_eq!(summary.unread, 1);
    assert_eq!(summary.preview.unwrap().text, "Der Strom ist weg");

    // Anna sieht, dass sie angekommen ist, obwohl der Server fehlt.
    let own = eventually("Bestaetigung", || async {
        let own = find(&anna, &room_id, "Der Strom ist weg").await.pop()?;
        let reached = own.emergency.as_ref()?.received_by == [bert_id.as_str()];
        reached.then_some(own)
    })
    .await;
    assert_ne!(own.send_state, SendState::Sent);
    assert!(own.emergency.unwrap().pending);

    bert.send_urgent(&room_id, "Mir geht es gut", Urgency::Alive)
        .await
        .unwrap();
    let alive = eventually("Lebenszeichen", || async {
        find(&anna, &room_id, "Mir geht es gut").await.pop()
    })
    .await;
    assert_eq!(alive.emergency.unwrap().urgency, Urgency::Alive);

    // Der Server ist zurueck: Beide Nachrichten stehen einmal da, jetzt vom
    // Server.
    anna_line.set(true);
    bert_line.set(true);
    for (account, body) in [(&bert, "Der Strom ist weg"), (&anna, "Mir geht es gut")] {
        eventually("Fassung vom Server", || async {
            let found = find(account, &room_id, body).await;
            let done = found.len() == 1 && found[0].event_id.is_some();
            done.then_some(())
        })
        .await;
    }
    let mark = find(&bert, &room_id, "Der Strom ist weg")
        .await
        .pop()
        .unwrap()
        .emergency;
    let mark = mark.unwrap();
    assert_eq!((mark.way, mark.pending), (Some(Way::Lan), false));

    // Abschalten sagt es den anderen.
    bert.configure_emergency(EmergencyConfig::default()).await;
    eventually("Bert ist nicht mehr erreichbar", || async {
        (!ready(&anna, &room_id, &bert_id).await).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn eine_datei_traegt_die_nachricht_wenn_kein_weg_bleibt() {
    let [(anna, anna_line, anna_id), (bert, bert_line, bert_id)] = pair_on_lines().await;
    let room_id = befriend(&anna, &bert, &bert_id).await;
    let config = EmergencyConfig {
        enabled: true,
        always: true,
        ways: Ways::default(),
    };
    anna.configure_emergency(config.clone()).await;
    bert.configure_emergency(config).await;
    eventually("beide vorbereitet", || async {
        (ready(&anna, &room_id, &bert_id).await && ready(&bert, &room_id, &anna_id).await)
            .then_some(())
    })
    .await;
    anna_line.set(false);
    bert_line.set(false);
    anna.send_text(&room_id, "Auf dem Stick", &[])
        .await
        .unwrap();
    let (file, count) = anna.emergency_net().export();
    assert_eq!(count, 1);
    // Weder Text noch Namen stehen lesbar darin.
    let readable = String::from_utf8_lossy(&file);
    assert!(!readable.contains("Stick") && !readable.contains("anna"));
    assert_eq!(bert.emergency_net().import(&file), Some(1));
    let message = eventually("vom Stick gelesen", || async {
        find(&bert, &room_id, "Auf dem Stick").await.pop()
    })
    .await;
    assert_eq!(message.emergency.unwrap().way, Some(Way::File));
}
