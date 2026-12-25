//! Verschwindende Nachrichten gegen den lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use std::time::Duration;

use common::{eventually, pair};
use futures_util::StreamExt;
use rust_lib_messenger::core::{Account, Message, MessageKind};

const LIFETIME: u64 = 6000;

async fn texts(account: &Account, room_id: &str) -> Vec<String> {
    let messages = account.messages(room_id).await.unwrap();
    messages
        .into_iter()
        .filter(|m| m.kind == MessageKind::Text)
        .map(|m| m.body)
        .collect()
}

async fn sees(account: &Account, room_id: &str, body: &str) -> Message {
    eventually(body, || async {
        let all = account.messages(room_id).await.unwrap();
        all.into_iter()
            .find(|m| m.event_id.is_some() && m.body == body)
    })
    .await
}

async fn vanishes_after(account: &Account, room_id: &str, wanted: Option<u64>) {
    eventually("Dauer", || async {
        let rooms = account.rooms().await;
        let room = rooms.into_iter().find(|r| r.id == room_id)?;
        (room.vanish_ms == wanted).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn nachrichten_verschwinden_auch_beim_server() {
    let (anna, bert, room_id) = pair().await;
    vanishes_after(&bert, &room_id, None).await;
    assert!(anna.set_vanishing(&room_id, Some(0)).await.is_err());
    anna.set_vanishing(&room_id, Some(LIFETIME)).await.unwrap();
    vanishes_after(&anna, &room_id, Some(LIFETIME)).await;
    vanishes_after(&bert, &room_id, Some(LIFETIME)).await;

    anna.send_text(&room_id, "geheim", &[]).await.unwrap();
    let seen = sees(&bert, &room_id, "geheim").await;
    sees(&anna, &room_id, "geheim").await;
    let (_, updates) = bert.subscribe_messages(&room_id).await.unwrap();

    // Ohne dass etwas dazukommt, verschwindet sie aus der offenen Ansicht.
    let mut updates = Box::pin(updates);
    tokio::time::timeout(Duration::from_secs(30), async {
        while let Some(messages) = updates.next().await {
            if !messages.iter().any(|m| m.body == "geheim") {
                return;
            }
        }
    })
    .await
    .expect("Die Nachricht steht noch da");
    assert!(bert.search_messages("geheim").await.unwrap().is_empty());
    let rooms = bert.rooms().await;
    let summary = rooms.iter().find(|r| r.id == room_id).unwrap();
    assert_eq!(summary.preview, None);

    // Bert darf Annas Nachricht nicht loeschen, Anna loescht sie selbst.
    assert_eq!(bert.sweep_vanished().await.unwrap(), 0);
    eventually("Loeschen", || async {
        (anna.sweep_vanished().await.unwrap() == 1).then_some(())
    })
    .await;
    assert_eq!(anna.sweep_vanished().await.unwrap(), 0);

    // Ohne Frist zeigt sich: Der Inhalt ist wirklich weg.
    anna.set_vanishing(&room_id, None).await.unwrap();
    vanishes_after(&bert, &room_id, None).await;
    eventually("geloeschte Nachricht", || async {
        let all = bert.messages(&room_id).await.unwrap();
        all.into_iter()
            .find(|m| m.event_id == seen.event_id && m.kind == MessageKind::Redacted)
    })
    .await;
    assert!(texts(&bert, &room_id).await.is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn aeltere_nachrichten_verschwinden_mit() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "alt", &[]).await.unwrap();
    sees(&bert, &room_id, "alt").await;
    tokio::time::sleep(Duration::from_millis(LIFETIME)).await;
    anna.set_vanishing(&room_id, Some(LIFETIME)).await.unwrap();
    vanishes_after(&bert, &room_id, Some(LIFETIME)).await;
    vanishes_after(&anna, &room_id, Some(LIFETIME)).await;
    bert.send_text(&room_id, "neu", &[]).await.unwrap();
    sees(&bert, &room_id, "neu").await;
    assert_eq!(texts(&bert, &room_id).await, ["neu"]);
    eventually("Loeschen", || async {
        (anna.sweep_vanished().await.unwrap() == 1).then_some(())
    })
    .await;
}
