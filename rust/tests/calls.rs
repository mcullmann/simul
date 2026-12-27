//! Integrationstests fuer Anrufe gegen die Anruf-Testumgebung
//! (Synapse, LiveKit und Test-Zugangsdienst, siehe scripts/calltest.sh).

#![recursion_limit = "256"]

mod common;

use common::{community_with_guest, eventually, new_account, pair, use_call_homeserver};
use futures_util::StreamExt;
use rust_lib_messenger::core::{Account, Channel};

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

async fn voice_channel(account: &Account, community: &str, id: &str) -> Option<Channel> {
    account.refresh_community(community).await.ok()?;
    let groups = account.channels(community).await.ok()?;
    groups
        .into_iter()
        .flat_map(|g| g.channels)
        .find(|c| c.id == id)
}

#[tokio::test(flavor = "multi_thread")]
async fn in_einen_sprachkanal_setzt_man_sich_ohne_klingeln() {
    use_call_homeserver();
    let (anna, bert, community) = community_with_guest().await;
    let voice = anna
        .create_voice_channel(&community, &community, "Zocken")
        .await
        .expect("Sprachkanal anlegen");
    // Schon vor dem Beitritt als Sprachkanal zu erkennen.
    let seen = eventually("Sprachkanal bei Bert", || {
        voice_channel(&bert, &community, &voice)
    })
    .await;
    assert!(seen.is_voice && !seen.is_forum && !seen.is_joined);
    bert.join_channel(&community, &voice)
        .await
        .expect("Bert betritt den Kanal");
    let mut rings = Box::pin(bert.incoming_calls());

    anna.join_call(&voice)
        .await
        .expect("Anna setzt sich hinein");

    let anna_id = anna.session().user_id;
    eventually("Anna im Sprachkanal aus Berts Sicht", || async {
        let callers = voice_channel(&bert, &community, &voice).await?.callers;
        (callers.len() == 1 && callers[0].user_id == anna_id && !callers[0].name.is_empty())
            .then_some(())
    })
    .await;
    let ring = tokio::time::timeout(std::time::Duration::from_secs(3), rings.next()).await;
    assert!(ring.is_err(), "in einem Sprachkanal klingelt es nicht");

    anna.leave_call(&voice).await.expect("Anna geht");
    eventually("Sprachkanal leer", || async {
        voice_channel(&bert, &community, &voice)
            .await?
            .callers
            .is_empty()
            .then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn eine_erneuerte_teilnahme_bleibt_und_endet_trotzdem_nach_einem_absturz() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    anna.join_call(&room_id).await.expect("Anruf beitreten");
    let anna_id = anna.session().user_id;
    eventually("Anna im Anruf", || async {
        (bert.call_participants(&room_id) == vec![anna_id.clone()]).then_some(())
    })
    .await;

    anna.renew_call_for_test(&room_id).await.expect("Erneuern");
    // Laenger als die Frist, nach der der Server sie abmelden wuerde.
    tokio::time::sleep(std::time::Duration::from_secs(12)).await;
    assert_eq!(bert.call_participants(&room_id), vec![anna_id]);
    // Reaktionen beziehen sich auf die Teilnahme und gehen weiterhin.
    anna.send_call_reaction(&room_id, "👍")
        .await
        .expect("Reaktion");

    anna.stop().await;
    eventually("Anna nach Absturz nicht mehr im Anruf", || async {
        bert.call_participants(&room_id).is_empty().then_some(())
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
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    // Wie im Alltag haben beide schon miteinander geschrieben; damit kennen
    // sich ihre Geraete und das Klingeln ist sofort lesbar.
    anna.send_text(&room_id, "Hallo", &[])
        .await
        .expect("Senden");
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

/// Wartet auf den Schluessel eines Geraets mit dieser Nummer.
async fn key_of(account: &Account, room_id: &str, identity: &str, index: u8) -> Vec<u8> {
    eventually("Schluessel eingetroffen", || async {
        account
            .call_keys(room_id)
            .into_iter()
            .find(|k| k.identity == identity && k.index == index)
            .map(|k| k.key)
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn geht_jemand_bekommen_nur_die_verbliebenen_einen_neuen_schluessel() {
    use_call_homeserver();
    let (anna, bert, community) = community_with_guest().await;
    let (carla, _, carla_name, _) = new_account("carla").await;
    anna.invite(&community, &format!("@{carla_name}:matrix.test"))
        .await
        .expect("Carla einladen");
    eventually("Einladung bei Carla", || async {
        let all = carla.communities().await;
        all.into_iter().find(|c| c.id == community && c.is_invite)
    })
    .await;
    carla.join(&community).await.expect("Carla tritt bei");
    let room_id = anna
        .create_channel(&community, &community, "Plaudern")
        .await
        .expect("Kanal anlegen");
    // Beide sind einfache Mitglieder ohne besondere Rechte.
    for guest in [&bert, &carla] {
        eventually("Beitritt zum Kanal", || async {
            guest.join_channel(&community, &room_id).await.ok()
        })
        .await;
    }
    eventually("alle im Kanal aus Annas Sicht", || async {
        (anna.joined_member_count(&room_id).await == Some(3)).then_some(())
    })
    .await;

    let a = anna.join_call(&room_id).await.expect("Anna tritt bei");
    bert.join_call(&room_id).await.expect("Bert tritt bei");
    carla.join_call(&room_id).await.expect("Carla tritt bei");
    let first = key_of(&carla, &room_id, &a.identity, a.key_index).await;
    assert_eq!(first, a.key);
    key_of(&bert, &room_id, &a.identity, a.key_index).await;
    let mut seen_by_carla = Box::pin(carla.call_key_updates());

    carla.leave_call(&room_id).await.expect("Carla legt auf");

    let second = key_of(&bert, &room_id, &a.identity, a.key_index + 1).await;
    assert_ne!(second, a.key);
    // Anna benutzt genau den Schluessel, den Bert bekommen hat.
    let own = key_of(&anna, &room_id, &a.identity, a.key_index + 1).await;
    assert_eq!(own, second);
    let leaked = tokio::time::timeout(std::time::Duration::from_secs(4), async {
        while let Some((_, key)) = seen_by_carla.next().await {
            if key.key == second {
                return;
            }
        }
    })
    .await;
    assert!(leaked.is_err(), "Carla darf den neuen Schluessel nie sehen");
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_kurz_weg_war_bekommt_wieder_einen_schluessel() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let a = anna.join_call(&room_id).await.expect("Anna tritt bei");
    let b = bert.join_call(&room_id).await.expect("Bert tritt bei");
    key_of(&bert, &room_id, &a.identity, 0).await;
    key_of(&anna, &room_id, &b.identity, 0).await;

    // Auflegen verwirft alle Schluessel, danach sofort zurueck.
    bert.leave_call(&room_id).await.expect("Bert legt auf");
    assert!(bert.call_keys(&room_id).is_empty());
    bert.join_call(&room_id).await.expect("Bert ist wieder da");

    eventually("Annas Schluessel wieder bei Bert", || async {
        let keys = bert.call_keys(&room_id);
        keys.into_iter().find(|k| k.identity == a.identity)
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn hand_heben_und_reagieren_im_anruf() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let (anna_id, bert_id) = (anna.session().user_id, bert.session().user_id);
    let hands = |who: &'static str, wanted: Vec<String>| {
        let account = if who == "anna" { &anna } else { &bert };
        let room_id = &room_id;
        eventually("gehobene Haende", move || {
            let wanted = wanted.clone();
            async move { (account.call_hands(room_id).await == wanted).then_some(()) }
        })
    };
    assert!(anna.set_call_hand(&room_id, true).await.is_err());

    anna.join_call(&room_id).await.expect("Anna tritt bei");
    anna.set_call_hand(&room_id, true).await.expect("Hand hoch");
    hands("anna", vec![anna_id.clone()]).await;
    // Bert kommt spaeter dazu und sieht die Hand trotzdem.
    bert.join_call(&room_id).await.expect("Bert tritt bei");
    hands("bert", vec![anna_id.clone()]).await;
    bert.set_call_hand(&room_id, true).await.expect("Hand hoch");
    hands("anna", vec![anna_id.clone(), bert_id.clone()]).await;

    anna.set_call_hand(&room_id, false)
        .await
        .expect("Hand runter");
    hands("bert", vec![bert_id.clone()]).await;
    // Mit dem Auflegen geht die Hand herunter.
    let mut seen = Box::pin(anna.call_reactions());
    for emoji in ["👏", "🎉"] {
        bert.send_call_reaction(&room_id, emoji)
            .await
            .expect("Reagieren");
    }
    for emoji in ["👏", "🎉"] {
        let reaction = tokio::time::timeout(std::time::Duration::from_secs(20), seen.next())
            .await
            .expect("Reaktion kommt an")
            .expect("Strom offen");
        assert_eq!(
            (reaction.user_id, reaction.emoji.as_str()),
            (bert_id.clone(), emoji)
        );
    }
    bert.leave_call(&room_id).await.expect("Auflegen");
    hands("anna", vec![]).await;
}
