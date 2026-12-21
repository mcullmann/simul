//! Integrationstests fuer Anrufe gegen die Anruf-Testumgebung
//! (Synapse, LiveKit und Test-Zugangsdienst, siehe scripts/calltest.sh).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair, use_call_homeserver};

#[tokio::test(flavor = "multi_thread")]
async fn anruf_beitreten_liefert_zugang_und_ist_fuer_andere_sichtbar() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    assert!(bert.call_participants(&room_id).is_empty());

    let access = anna.join_call(&room_id).await.expect("Anruf beitreten");

    assert_eq!(access.sfu_url, "ws://127.0.0.1:7880");
    // Ein JWT besteht aus drei durch Punkte getrennten Teilen.
    assert_eq!(access.token.split('.').count(), 3);
    let anna_id = anna.session().user_id;
    assert_eq!(
        access.identity,
        format!("{anna_id}:{}", anna.session().device_id)
    );
    eventually("Anna im Anruf aus Berts Sicht", || async {
        (bert.call_participants(&room_id) == vec![anna_id.clone()]).then_some(())
    })
    .await;

    anna.leave_call(&room_id).await.expect("Anruf verlassen");

    eventually("Anruf leer aus Berts Sicht", || async {
        bert.call_participants(&room_id).is_empty().then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_ohne_abmelden_verschwindet_faellt_aus_dem_anruf() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    anna.join_call(&room_id).await.expect("Anruf beitreten");
    let anna_id = anna.session().user_id;
    eventually("Anna im Anruf aus Berts Sicht", || async {
        (bert.call_participants(&room_id) == vec![anna_id.clone()]).then_some(())
    })
    .await;

    // Annas Client stirbt, ohne aufzulegen: Der Server meldet sie selbst ab.
    anna.stop().await;

    eventually("Anna nach Absturz nicht mehr im Anruf", || async {
        bert.call_participants(&room_id).is_empty().then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn zwei_teilnehmer_landen_im_selben_livekit_raum() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;

    let a = anna.join_call(&room_id).await.expect("Anna tritt bei");
    let b = bert.join_call(&room_id).await.expect("Bert tritt bei");

    assert_eq!(a.sfu_url, b.sfu_url);
    assert_eq!(livekit_room(&a.token), livekit_room(&b.token));
    eventually("beide im Anruf", || async {
        (anna.call_participants(&room_id).len() == 2).then_some(())
    })
    .await;
}

/// Liest den LiveKit-Raum aus dem Token, ohne die Signatur zu pruefen.
fn livekit_room(token: &str) -> String {
    use matrix_sdk::ruma::serde::base64::{Base64, UrlSafe};
    let payload = token.split('.').nth(1).expect("JWT-Nutzlast");
    let bytes = Base64::<UrlSafe>::parse(payload)
        .expect("Base64")
        .into_inner();
    let claims: serde_json::Value = serde_json::from_slice(&bytes).expect("JSON");
    claims["video"]["room"].as_str().expect("Raum").to_owned()
}

#[tokio::test(flavor = "multi_thread")]
async fn medienschluessel_erreichen_die_anderen_teilnehmer() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;

    let a = anna.join_call(&room_id).await.expect("Anna tritt bei");
    let b = bert.join_call(&room_id).await.expect("Bert tritt bei");

    assert_eq!(a.key.len(), 16);
    assert_ne!(a.key, b.key, "jedes Geraet hat seinen eigenen Schluessel");
    let from_anna = eventually("Annas Schluessel bei Bert", || async {
        bert.call_keys(&room_id)
            .into_iter()
            .find(|k| k.identity == a.identity)
    })
    .await;
    assert_eq!(from_anna.key, a.key);
    assert_eq!(from_anna.index, a.key_index);
    let from_bert = eventually("Berts Schluessel bei Anna", || async {
        anna.call_keys(&room_id)
            .into_iter()
            .find(|k| k.identity == b.identity)
    })
    .await;
    assert_eq!(from_bert.key, b.key);
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_nicht_im_anruf_ist_bekommt_keinen_schluessel() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    anna.join_call(&room_id).await.expect("Anna tritt bei");
    let anna_id = anna.session().user_id;
    eventually("Anna im Anruf aus Berts Sicht", || async {
        (bert.call_participants(&room_id) == vec![anna_id.clone()]).then_some(())
    })
    .await;

    tokio::time::sleep(std::time::Duration::from_secs(3)).await;

    assert!(bert.call_keys(&room_id).is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn neuer_schluessel_wird_als_strom_gemeldet() {
    use futures_util::StreamExt;
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let b = bert.join_call(&room_id).await.expect("Bert tritt bei");
    let mut updates = Box::pin(bert.call_key_updates());

    let a = anna.join_call(&room_id).await.expect("Anna tritt bei");

    let (room, key) = tokio::time::timeout(std::time::Duration::from_secs(30), updates.next())
        .await
        .expect("Schluessel sollte gemeldet werden")
        .expect("Strom offen");
    assert_eq!(room, room_id);
    assert_eq!(key.identity, a.identity);
    assert_eq!(key.key, a.key);
    assert_ne!(key.key, b.key);
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_einen_anruf_beginnt_laesst_es_beim_anderen_klingeln() {
    use futures_util::StreamExt;
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    // Wie im Alltag haben beide schon miteinander geschrieben; damit kennen
    // sich ihre Geraete und das Klingeln ist sofort lesbar.
    anna.send_text(&room_id, "Hallo").await.expect("Senden");
    eventually("Nachricht bei Bert lesbar", || async {
        let messages = bert.messages(&room_id).await.ok()?;
        messages.iter().any(|m| m.body == "Hallo").then_some(())
    })
    .await;
    let mut rings = Box::pin(bert.incoming_calls());
    let mut own_rings = Box::pin(anna.incoming_calls());

    anna.join_call(&room_id).await.expect("Anna ruft an");

    let ring = tokio::time::timeout(std::time::Duration::from_secs(30), rings.next())
        .await
        .expect("es sollte klingeln")
        .expect("Strom offen");
    assert_eq!(ring.room_id, room_id);
    assert_eq!(ring.caller_id, anna.session().user_id);
    assert!(!ring.caller_name.is_empty());

    // Wer nur dazukommt, loest kein weiteres Klingeln aus, und der eigene
    // Anruf klingelt nicht bei einem selbst.
    bert.join_call(&room_id).await.expect("Bert nimmt an");
    let nothing = tokio::time::timeout(std::time::Duration::from_secs(3), own_rings.next()).await;
    assert!(nothing.is_err(), "bei Anna darf es nicht klingeln");
}
