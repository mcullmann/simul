//! Integrationstests fuer Sitzung, Chatliste und Nachrichten
//! gegen den lokalen Wegwerf-Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use std::time::Duration;

use common::{
    community_with_guest, eventually, homeserver, new_account, register_test_user, slow_join_proxy,
    temp_dir, unique, PASSPHRASE,
};
use rust_lib_messenger::core::{Account, MessageKind, SendState};

#[tokio::test]
async fn sitzung_laesst_sich_wiederherstellen() {
    let (account, session_json, username, dir) = new_account("dora").await;
    let before = account.session();
    account.stop().await;
    drop(account);

    let restored = Account::restore(&session_json, &dir, PASSPHRASE)
        .await
        .expect("Wiederherstellen sollte gelingen");

    assert_eq!(restored.session(), before);
    assert_eq!(
        restored.session().user_id,
        format!("@{username}:matrix.test")
    );
}

#[tokio::test]
async fn gespeicherte_sitzung_enthaelt_kein_passwort() {
    let username = unique("emil");
    let password = unique("pw-");
    register_test_user(&username, &password).await;
    let dir = temp_dir("emil");

    let (_account, session_json) =
        Account::login(&homeserver(), &username, &password, &dir, PASSPHRASE)
            .await
            .unwrap();

    assert!(!session_json.contains(&password));
}

#[tokio::test(flavor = "multi_thread")]
async fn verschluesselte_nachricht_kommt_beim_empfaenger_an() {
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let bert_id = format!("@{bert_name}:matrix.test");

    // Anna startet einen Direktchat, Bert sieht die Einladung und nimmt an.
    let room_id = anna
        .start_direct_chat(&bert_id)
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
    eventually("verschluesselter Raum bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && !r.is_invite && r.is_encrypted)
    })
    .await;

    // Anna wartet, bis Bert im Raum ist, und schreibt dann.
    eventually("Bert im Raum aus Annas Sicht", || async {
        (anna.joined_member_count(&room_id).await == Some(2)).then_some(())
    })
    .await;
    anna.send_text(&room_id, "Hallo Bert", &[])
        .await
        .expect("Senden");

    let received = eventually("Nachricht bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Hallo Bert")
    })
    .await;
    assert_eq!(received.kind, MessageKind::Text);
    assert!(!received.is_own);
    assert!(received.sender.starts_with("@anna"));

    // Bei Anna erscheint die eigene Nachricht als gesendet.
    let own = eventually("eigene Nachricht bei Anna gesendet", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Hallo Bert" && m.send_state == SendState::Sent)
    })
    .await;
    assert!(own.is_own);

    // Bert antwortet, Anna liest.
    bert.send_text(&room_id, "Hallo Anna", &[])
        .await
        .expect("Antwort senden");
    eventually("Antwort bei Anna", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Hallo Anna")
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn chatliste_zeigt_namen_und_ungelesene() {
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let room_id = anna
        .start_direct_chat(&format!("@{bert_name}:matrix.test"))
        .await
        .expect("Direktchat anlegen");
    // Conduit nennt in der Einladung keine Mitglieder. Sie heisst dann wie der,
    // der eingeladen hat.
    eventually("Einladung bei Bert mit Annas Namen", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.is_invite && r.name.starts_with(&anna_name))
    })
    .await;
    bert.join(&room_id).await.unwrap();
    eventually("Bert im Raum aus Annas Sicht", || async {
        (anna.joined_member_count(&room_id).await == Some(2)).then_some(())
    })
    .await;

    anna.send_text(&room_id, "Eins", &[]).await.unwrap();
    anna.send_text(&room_id, "Zwei", &[]).await.unwrap();

    // Dass der Raum ein Direktchat ist, traegt der Client nach dem Beitritt
    // selbst nach; das kommt kurz nach den Nachrichten an.
    let room = eventually("ungelesene Nachrichten im Direktchat bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.unread >= 2 && r.is_direct)
    })
    .await;
    assert_eq!(
        room.peer.as_deref(),
        Some(&*format!("@{anna_name}:matrix.test"))
    );
    // Den Namen berechnet der Client danach. Manche Testserver haengen neuen
    // Anzeigenamen ein Kuerzel an.
    eventually("Direktchat heisst wie das Gegenueber", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.name.starts_with(&anna_name))
    })
    .await;

    bert.mark_read(&room_id, true)
        .await
        .expect("Als gelesen markieren");
    eventually("gelesen bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.unread == 0)
    })
    .await;
}

/// Trifft der Beitritt ueber den Abgleich ein, bevor der Server die Anfrage
/// beantwortet, blieb der Chat fuer immer eine Gruppe.
#[tokio::test(flavor = "multi_thread")]
async fn direktchat_bleibt_direkt_wenn_der_abgleich_schneller_ist() {
    let (anna, _, _, _) = new_account("anna").await;
    let bert_name = unique("bert");
    let password = unique("pw-");
    register_test_user(&bert_name, &password).await;
    let (bert, _) = Account::login(
        &slow_join_proxy(Duration::from_secs(3)),
        &bert_name,
        &password,
        &temp_dir("bert"),
        PASSPHRASE,
    )
    .await
    .expect("Anmeldung sollte gelingen");
    bert.start_sync();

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

    let (joined, ()) = tokio::join!(bert.join(&room_id), async {
        eventually("Beitritt ueber den Abgleich", || async {
            bert.rooms()
                .await
                .into_iter()
                .find(|r| r.id == room_id && !r.is_invite)
        })
        .await;
    });
    joined.expect("Beitreten");

    eventually("Direktchat bei Bert", || async {
        bert.rooms()
            .await
            .into_iter()
            .find(|r| r.id == room_id && r.is_direct)
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn nachrichten_sind_nach_neustart_noch_lesbar() {
    let (anna, anna_session, _, anna_dir) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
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
    bert.send_text(&room_id, "Vor dem Neustart", &[])
        .await
        .unwrap();
    eventually("Nachricht bei Anna", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Vor dem Neustart")
    })
    .await;

    anna.stop().await;
    drop(anna);
    let anna = Account::restore(&anna_session, &anna_dir, PASSPHRASE)
        .await
        .unwrap();
    anna.start_sync();

    let message = eventually("Nachricht nach Neustart", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Vor dem Neustart")
    })
    .await;
    assert_eq!(message.kind, MessageKind::Text);
}

#[tokio::test(flavor = "multi_thread")]
async fn abmelden_beendet_die_sitzung_auf_dem_server() {
    let (anna, session_json, _, dir) = new_account("anna").await;
    let (_bert, _, bert_name, _) = new_account("bert").await;
    let room_id = anna
        .start_direct_chat(&format!("@{bert_name}:matrix.test"))
        .await
        .unwrap();
    anna.send_text(&room_id, "Tschuess", &[]).await.unwrap();

    tokio::time::timeout(Duration::from_secs(10), anna.logout())
        .await
        .expect("Abmelden darf nicht haengen")
        .expect("Abmelden sollte gelingen");
    drop(anna);

    // Das alte Zugriffstoken gilt nicht mehr: Der Abgleich schlaegt fehl.
    let restored = Account::restore(&session_json, &dir, PASSPHRASE)
        .await
        .unwrap();
    assert!(
        !restored.sync_once_for_test().await,
        "Token muss ungueltig sein"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn neues_geraet_liest_alte_nachrichten_mit_sicherheitsschluessel() {
    use rust_lib_messenger::core::{CoreError, RecoveryStatus};

    // Annas erstes Geraet schreibt verschluesselt und richtet die Sicherung ein.
    let username = unique("anna");
    let password = unique("pw-");
    register_test_user(&username, &password).await;
    let first = Account::login(
        &homeserver(),
        &username,
        &password,
        &temp_dir("anna1"),
        PASSPHRASE,
    )
    .await
    .unwrap()
    .0;
    first.start_sync();
    let (_bert, _, bert_name, _) = new_account("bert").await;
    let room_id = first
        .start_direct_chat(&format!("@{bert_name}:matrix.test"))
        .await
        .unwrap();
    first
        .send_text(&room_id, "Altes Geheimnis", &[])
        .await
        .unwrap();
    eventually("Nachricht gesendet", || async {
        first
            .messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Altes Geheimnis" && m.send_state == SendState::Sent)
    })
    .await;
    let recovery_key = first.enable_recovery().await.expect("Sicherung einrichten");

    // Annas zweites Geraet sieht die Nachricht zunaechst nur verschluesselt.
    let second = Account::login(
        &homeserver(),
        &username,
        &password,
        &temp_dir("anna2"),
        PASSPHRASE,
    )
    .await
    .unwrap()
    .0;
    second.start_sync();
    eventually("zweites Geraet braucht den Schluessel", || async {
        (second.recovery_status() == RecoveryStatus::NeedsKey).then_some(())
    })
    .await;
    eventually("verschluesselte Nachricht auf zweitem Geraet", || async {
        second
            .messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::Undecryptable)
    })
    .await;

    // Ein falscher Schluessel wird abgelehnt, der richtige macht sie lesbar.
    let wrong = second
        .recover("EsTa aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj kkkk")
        .await;
    assert!(
        matches!(wrong, Err(CoreError::InvalidRecoveryKey)),
        "{wrong:?}"
    );
    second
        .recover(&recovery_key)
        .await
        .expect("Wiederherstellen mit richtigem Schluessel");

    eventually("zweites Geraet hat alle Schluessel", || async {
        (second.recovery_status() == RecoveryStatus::Complete).then_some(())
    })
    .await;
    eventually("alte Nachricht auf zweitem Geraet lesbar", || async {
        second
            .messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Altes Geheimnis")
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn conduit_bekommt_den_bisherigen_abgleich() {
    use rust_lib_messenger::core::SyncMode;
    let (anna, _, _, _) = new_account("anna").await;
    let mode = eventually("Abgleich steht fest", || async { anna.sync_mode() }).await;
    // Conduit meldet Sliding Sync, verschweigt darueber aber Einladungen.
    assert_eq!(mode, SyncMode::Classic);
}

#[tokio::test(flavor = "multi_thread")]
async fn communities_gehen_auch_mit_conduit() {
    let (anna, bert, id) = community_with_guest().await;
    let youth = anna.create_category(&id, "Jugend").await.unwrap();
    let training = anna.create_channel(&id, &youth, "Training").await.unwrap();
    eventually("Kanal bei Bert", || async {
        bert.refresh_community(&id).await.ok()?;
        let groups = bert.channels(&id).await.ok()?;
        groups
            .iter()
            .any(|g| g.id == youth && g.channels.iter().any(|c| c.id == training))
            .then_some(())
    })
    .await;
    bert.join_channel(&id, &training).await.unwrap();
    eventually("Bert im Kanal", || async {
        bert.rooms().await.into_iter().find(|r| r.id == training)
    })
    .await;
}
