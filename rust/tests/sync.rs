//! Integrationstests fuer den schnellen Abgleich (Sliding Sync, MSC4186) und
//! die Vorschau in der Chatliste, gegen den lokalen Synapse-Testserver.

#![recursion_limit = "256"]

mod common;

use common::{eventually, homeserver, new_account, pair, register_test_user, temp_dir, unique};
use common::{use_call_homeserver, PASSPHRASE};
use rust_lib_messenger::core::{Account, MessageKind, RoomPreview, SyncMode};

/// Wartet auf eine Vorschau, ohne den Chat zu oeffnen.
async fn preview(account: &Account, room_id: &str, text: &str) -> RoomPreview {
    eventually(&format!("Vorschau „{text}“"), || async {
        account
            .rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id)?
            .preview
            .filter(|p| p.text == text)
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn kann_der_server_sliding_sync_wird_es_benutzt() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    eventually("Abgleich laeuft", || async {
        (anna.sync_mode() == Some(SyncMode::Sliding)).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn ohne_sliding_sync_geht_der_bisherige_abgleich() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let bert_name = unique("bert");
    let password = unique("pw-");
    register_test_user(&bert_name, &password).await;
    let (bert, _) = Account::login(
        &homeserver(),
        &bert_name,
        &password,
        &temp_dir("bert"),
        PASSPHRASE,
    )
    .await
    .unwrap();
    bert.start_classic_sync_for_test();
    let room_id = anna
        .start_direct_chat(&format!("@{bert_name}:matrix.test"))
        .await
        .unwrap();
    eventually("Einladung bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.is_invite)
    })
    .await;
    bert.join(&room_id).await.unwrap();
    eventually("Bert im Raum aus Annas Sicht", || async {
        (anna.joined_member_count(&room_id).await == Some(2)).then_some(())
    })
    .await;
    anna.send_text(&room_id, "Klassisch", &[]).await.unwrap();

    preview(&bert, &room_id, "Klassisch").await;
    assert_eq!(bert.sync_mode(), Some(SyncMode::Classic));
}

#[tokio::test(flavor = "multi_thread")]
async fn die_chatliste_zeigt_die_letzte_nachricht_ohne_den_chat_zu_oeffnen() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;

    anna.send_text(&room_id, "Bis gleich", &[]).await.unwrap();
    let theirs = preview(&bert, &room_id, "Bis gleich").await;
    assert_eq!(theirs.kind, MessageKind::Text);
    assert!(!theirs.is_own);
    assert!(theirs.sender_name.unwrap().starts_with("anna"));
    assert!(preview(&anna, &room_id, "Bis gleich").await.is_own);

    bert.send_text(&room_id, "Ja, bis gleich", &[])
        .await
        .unwrap();
    preview(&anna, &room_id, "Ja, bis gleich").await;

    let room = anna
        .rooms()
        .await
        .into_iter()
        .find(|r| r.id == room_id)
        .unwrap();
    assert!(room.last_activity_ms.is_some());
}

#[tokio::test(flavor = "multi_thread")]
async fn ein_bild_steht_als_bild_in_der_vorschau() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let file = temp_dir("bild").join("steg.png");
    std::fs::write(&file, b"nur ein Testinhalt").unwrap();
    anna.send_file(&room_id, &file, None, Some((4, 3)), None)
        .await
        .unwrap();
    let shown = preview(&bert, &room_id, "Bild").await;
    assert_eq!(shown.kind, MessageKind::Image);
}

#[tokio::test(flavor = "multi_thread")]
async fn die_vorschau_steht_nach_dem_neustart_sofort_da() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (cara, session, cara_name, dir) = new_account("cara").await;
    let room = anna
        .start_direct_chat(&format!("@{cara_name}:matrix.test"))
        .await
        .unwrap();
    eventually("Einladung bei Cara", || async {
        cara.rooms().await.into_iter().find(|r| r.id == room)
    })
    .await;
    cara.join(&room).await.unwrap();
    eventually("Cara im Raum aus Annas Sicht", || async {
        (anna.joined_member_count(&room).await == Some(2)).then_some(())
    })
    .await;
    anna.send_text(&room, "Merk dir das", &[]).await.unwrap();
    preview(&cara, &room, "Merk dir das").await;
    cara.stop().await;
    drop(cara);

    // Bewusst ohne `start_sync`: Es zaehlt nur, was lokal liegt.
    let cara = Account::restore(&session, &dir, PASSPHRASE).await.unwrap();
    let shown = cara
        .rooms()
        .await
        .into_iter()
        .find(|r| r.id == room)
        .unwrap();
    assert_eq!(shown.preview.unwrap().text, "Merk dir das");
}

#[tokio::test(flavor = "multi_thread")]
async fn aenderungen_der_vorschau_werden_gemeldet() {
    use futures_util::StreamExt;
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let mut updates = Box::pin(bert.room_updates());
    anna.send_text(&room_id, "Klingt gut", &[]).await.unwrap();
    // Allein die Meldungen muessen genuegen, um die Vorschau zu zeigen.
    tokio::time::timeout(std::time::Duration::from_secs(30), async {
        loop {
            updates.next().await.expect("Meldungen reissen ab");
            let shown = bert.rooms().await.into_iter().find(|r| r.id == room_id);
            if shown
                .and_then(|r| r.preview)
                .is_some_and(|p| p.text == "Klingt gut")
            {
                break;
            }
        }
    })
    .await
    .expect("Vorschau wurde nicht gemeldet");
}
