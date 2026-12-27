//! Integrationstests fuer das, was bei schlechter Verbindung geschieht, gegen
//! den lokalen Testserver. Ein kleiner Vermittler davor laesst sich abschalten.

#![recursion_limit = "256"]

mod common;

use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};

use common::PASSPHRASE;
use common::{eventually, homeserver, new_account, register_test_user, temp_dir, unique};
use rust_lib_messenger::core::{Account, Connection, Message, SendState};
use tokio::net::{TcpListener, TcpStream};

/// Reicht alles an den Testserver weiter, solange er offen ist.
struct Gate {
    open: Arc<AtomicBool>,
    address: String,
}

impl Gate {
    async fn new() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = format!("http://{}", listener.local_addr().unwrap());
        let open = Arc::new(AtomicBool::new(true));
        let state = open.clone();
        let target = homeserver().trim_start_matches("http://").to_owned();
        tokio::spawn(async move {
            loop {
                let (mut near, _) = listener.accept().await.unwrap();
                if !state.load(Ordering::Relaxed) {
                    continue;
                }
                let (state, target) = (state.clone(), target.clone());
                tokio::spawn(async move {
                    let mut far = TcpStream::connect(target).await.unwrap();
                    let closed = async {
                        while state.load(Ordering::Relaxed) {
                            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                        }
                    };
                    tokio::select! {
                        _ = tokio::io::copy_bidirectional(&mut near, &mut far) => {}
                        () = closed => {}
                    }
                });
            }
        });
        Self { open, address }
    }

    fn set(&self, open: bool) {
        self.open.store(open, Ordering::Relaxed);
    }
}

async fn wait_for(account: &Account, wanted: Connection) {
    let connection = account.connection();
    eventually(&format!("{wanted:?}"), || async {
        (*connection.borrow() == wanted).then_some(())
    })
    .await;
}

async fn find(account: &Account, room_id: &str, text: &str) -> Option<Message> {
    let all = account.messages(room_id).await.unwrap();
    all.into_iter().find(|m| m.body == text)
}

/// Ein Konto hinter einem Vermittler, mit einem Chat.
async fn behind_gate() -> (Gate, Account, String) {
    let gate = Gate::new().await;
    let (name, password) = (unique("anna"), unique("pw-"));
    register_test_user(&name, &password).await;
    let (anna, _) = Account::login(
        &gate.address,
        &name,
        &password,
        &temp_dir("anna"),
        PASSPHRASE,
    )
    .await
    .unwrap();
    anna.start_sync();
    let (_, _, bert, _) = new_account("bert").await;
    let room_id = anna
        .start_direct_chat(&format!("@{bert}:matrix.test"))
        .await
        .unwrap();
    wait_for(&anna, Connection::Online).await;
    (gate, anna, room_id)
}

#[tokio::test(flavor = "multi_thread")]
async fn ohne_netz_wartet_eine_nachricht_und_geht_dann_von_selbst_hinaus() {
    let (gate, anna, room_id) = behind_gate().await;
    anna.send_text(&room_id, "Vorher", &[]).await.unwrap();
    eventually("Vorher ist gesendet", || async {
        find(&anna, &room_id, "Vorher")
            .await
            .filter(|m| m.send_state == SendState::Sent)
    })
    .await;

    gate.set(false);
    wait_for(&anna, Connection::Offline).await;
    anna.send_text(&room_id, "Ohne Netz", &[]).await.unwrap();
    anna.send_text(&room_id, "Doch nicht", &[]).await.unwrap();
    let waiting = eventually("Nachricht im Verlauf", || {
        find(&anna, &room_id, "Doch nicht")
    })
    .await;
    assert_eq!(waiting.send_state, SendState::Sending);
    anna.discard(&room_id, &waiting.id).await.unwrap();
    // Laenger als die Versuche, die das SDK selbst macht.
    tokio::time::sleep(std::time::Duration::from_secs(12)).await;
    let still = find(&anna, &room_id, "Ohne Netz").await.unwrap();
    assert_eq!(still.send_state, SendState::Sending);

    gate.set(true);
    eventually("Nachricht ist gesendet", || async {
        find(&anna, &room_id, "Ohne Netz")
            .await
            .filter(|m| m.send_state == SendState::Sent)
    })
    .await;
    wait_for(&anna, Connection::Online).await;
    assert!(find(&anna, &room_id, "Doch nicht").await.is_none());
}

#[tokio::test(flavor = "multi_thread")]
async fn ein_abgemeldetes_geraet_erfaehrt_davon() {
    let (anna, session, _, _) = new_account("anna").await;
    wait_for(&anna, Connection::Online).await;

    let same = Account::restore(&session, &temp_dir("anna"), PASSPHRASE)
        .await
        .unwrap();
    same.logout().await.unwrap();

    wait_for(&anna, Connection::SignedOut).await;
}
