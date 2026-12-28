//! Zwischenablage zwischen eigenen Geraeten, gegen den lokalen Testserver.

// Die verschachtelten Futures des SDK sprengen sonst die Grenze des Compilers.
#![recursion_limit = "256"]

mod common;

use std::time::Duration;

use common::*;
use futures_util::StreamExt;
use rust_lib_messenger::core::{Account, CoreError, RecoveryStatus, SendState};

/// Richtet die Sicherung ein, wenn es etwas zu sichern gibt: Ohne Raumschluessel
/// wartet das SDK manchmal ewig auf das Ende des Hochladens.
async fn enable_recovery(device: &Account) -> String {
    let (_, _, guest, _) = new_account("bert").await;
    let room_id = device
        .start_direct_chat(&format!("@{guest}:matrix.test"))
        .await
        .expect("Direktchat");
    device.send_text(&room_id, "Hallo", &[]).await.unwrap();
    eventually("Nachricht gesendet", || async {
        let messages = device.messages(&room_id).await.ok()?;
        messages
            .into_iter()
            .find(|m| m.body == "Hallo" && m.send_state == SendState::Sent)
    })
    .await;
    tokio::time::timeout(Duration::from_secs(30), device.enable_recovery())
        .await
        .expect("Sicherung haengt")
        .expect("Sicherung einrichten")
}

/// Zwei Geraete desselben Kontos. Das erste ist bestaetigt, das zweite noch
/// nicht; dazu der Sicherheitsschluessel.
async fn two_devices() -> (Account, Account, String) {
    let username = unique("anna");
    let password = unique("pw-");
    register_test_user(&username, &password).await;
    let mut devices = Vec::new();
    let mut recovery_key = String::new();
    for name in ["eins", "zwei"] {
        let (device, _) = Account::login(
            &homeserver(),
            &username,
            &password,
            &temp_dir(name),
            PASSPHRASE,
        )
        .await
        .expect("Anmelden");
        device.start_sync();
        if devices.is_empty() {
            recovery_key = enable_recovery(&device).await;
        }
        devices.push(device);
    }
    let second = devices.pop().unwrap();
    let first = devices.pop().unwrap();
    eventually("zweites Geraet braucht den Schluessel", || async {
        (second.recovery_status() == RecoveryStatus::NeedsKey).then_some(())
    })
    .await;
    (first, second, recovery_key)
}

#[tokio::test(flavor = "multi_thread")]
async fn zwischenablage_geht_nur_an_bestaetigte_eigene_geraete() {
    let (first, second, recovery_key) = two_devices().await;
    let mut items = Box::pin(second.clipboard_items());
    second.accept_clipboard(true);

    // Unbestaetigt: Das zweite Geraet darf nichts senden und bekommt nichts.
    let result = second.share_clipboard("geheim").await;
    assert!(
        matches!(result, Err(CoreError::DeviceNotVerified)),
        "{result:?}"
    );
    let result = first.share_clipboard("geheim").await;
    assert!(
        matches!(result, Err(CoreError::NoOtherDevice)),
        "{result:?}"
    );

    second.recover(&recovery_key).await.expect("Bestaetigen");
    let reached = eventually("Geraet uebernimmt die Zwischenablage", || async {
        first
            .share_clipboard("Grüße vom ersten Gerät")
            .await
            .ok()
            .filter(|names| !names.is_empty())
    })
    .await;
    assert_eq!(reached, ["Simul"]);
    let item = tokio::time::timeout(Duration::from_secs(10), items.next())
        .await
        .expect("Text kommt an")
        .unwrap();
    assert_eq!(item.text, "Grüße vom ersten Gerät");
    assert_eq!(item.device_name, "Simul");

    // Ist die Funktion auf dem Zielgeraet aus, meldet sich niemand.
    second.accept_clipboard(false);
    let reached = first.share_clipboard("ins Leere").await.unwrap();
    assert!(reached.is_empty(), "{reached:?}");
}

#[tokio::test(flavor = "multi_thread")]
async fn leere_und_zu_grosse_zwischenablage_wird_abgelehnt() {
    let (anna, _, _, _) = new_account("anna").await;
    let result = anna.share_clipboard("").await;
    assert!(
        matches!(result, Err(CoreError::ClipboardEmpty)),
        "{result:?}"
    );
    let result = anna.share_clipboard(&"x".repeat(40_000)).await;
    assert!(
        matches!(result, Err(CoreError::ClipboardTooLarge)),
        "{result:?}"
    );
}
