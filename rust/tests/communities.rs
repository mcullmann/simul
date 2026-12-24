//! Integrationstests fuer Communities (Matrix-Spaces) gegen den lokalen
//! Synapse-Testserver.

#![recursion_limit = "256"]

mod common;

use common::{community_with_guest, eventually, new_account, use_call_homeserver};
use rust_lib_messenger::core::{Account, Channel, Community};

async fn community(account: &Account, id: &str) -> Community {
    eventually("Community", || async {
        let all = account.communities().await;
        all.into_iter().find(|c| c.id == id && !c.is_invite)
    })
    .await
}

/// Der Kanal samt Name seiner Kategorie, sobald er so aussieht wie verlangt.
async fn channel(
    account: &Account,
    community_id: &str,
    name: &str,
    joined: bool,
) -> (Option<String>, Channel) {
    eventually(&format!("Kanal „{name}“"), || async {
        account.refresh_community(community_id).await.ok()?;
        let groups = account.channels(community_id).await.ok()?;
        groups.into_iter().find_map(|g| {
            let channel = g.channels.into_iter().find(|c| c.name == name)?;
            (channel.is_joined == joined).then_some((g.name, channel))
        })
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn eine_community_hat_kanaele_und_kategorien() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    assert!(anna.communities().await.is_empty());

    let id = anna.create_community(" Verein ").await.unwrap();
    let general = anna.create_channel(&id, &id, "Allgemein").await.unwrap();
    let youth = anna.create_category(&id, "Jugend").await.unwrap();
    let training = anna.create_channel(&id, &youth, "Training").await.unwrap();

    let groups = eventually("alle Kanaele", || async {
        let groups = anna.channels(&id).await.ok()?;
        (groups.iter().map(|g| g.channels.len()).sum::<usize>() == 2).then_some(groups)
    })
    .await;
    assert_eq!(groups.len(), 2);
    assert_eq!((&groups[0].id, &groups[0].name), (&id, &None));
    assert_eq!(groups[0].channels[0].id, general);
    assert_eq!(groups[0].channels[0].name, "Allgemein");
    assert_eq!(groups[1].id, youth);
    assert_eq!(groups[1].name.as_deref(), Some("Jugend"));
    assert_eq!(groups[1].channels[0].id, training);
    assert!(groups.iter().all(|g| g.can_manage));

    let verein = community(&anna, &id).await;
    assert_eq!(verein.name, "Verein");
    assert!(verein.can_manage && verein.can_invite);
    assert_eq!(verein.rooms, [general.clone(), training]);
    // Die Kategorie ist keine eigene Community, und Spaces sind keine Chats.
    assert_eq!(anna.communities().await.len(), 1);
    let rooms = anna.rooms().await;
    assert!(rooms.iter().all(|r| r.id != id && r.id != youth));
    // Kanaele sind verschluesselt.
    assert!(rooms.iter().any(|r| r.id == general && r.is_encrypted));
}

#[tokio::test(flavor = "multi_thread")]
async fn ein_gast_sieht_die_kanaele_und_tritt_bei() {
    use_call_homeserver();
    let (anna, bert, id) = community_with_guest().await;
    let youth = anna.create_category(&id, "Jugend").await.unwrap();
    let training = anna.create_channel(&id, &youth, "Training").await.unwrap();

    let (category, seen) = channel(&bert, &id, "Training", false).await;
    assert_eq!(category.as_deref(), Some("Jugend"));
    assert_eq!(seen.id, training);
    assert_eq!(seen.member_count, 1);
    // Nur sehen heisst noch nicht betreten.
    assert!(bert.rooms().await.is_empty());
    let verein = community(&bert, &id).await;
    assert!(!verein.can_manage && !verein.can_invite);

    bert.join_channel(&id, &training).await.unwrap();
    channel(&bert, &id, "Training", true).await;

    eventually("Bert im Kanal aus Annas Sicht", || async {
        (anna.joined_member_count(&training).await == Some(2)).then_some(())
    })
    .await;
    anna.send_text(&training, "Training um acht", &[])
        .await
        .unwrap();
    eventually("Nachricht bei Bert", || async {
        let messages = bert.messages(&training).await.ok()?;
        messages.into_iter().find(|m| m.body == "Training um acht")
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_beitritt_kennt_den_kanal_auch_ohne_auskunft_des_servers() {
    use_call_homeserver();
    let (anna, bert, id) = community_with_guest().await;
    let youth = anna.create_category(&id, "Jugend").await.unwrap();
    let training = anna.create_channel(&id, &youth, "Training").await.unwrap();
    channel(&bert, &id, "Training", false).await;
    bert.join_channel(&id, &training).await.unwrap();

    bert.forget_directory_for_test().await;
    eventually("Zuordnung aus der lokalen Datenbank", || async {
        let all = bert.communities().await;
        (all.len() == 1 && all[0].rooms == [training.clone()]).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn verlassen_nimmt_die_kanaele_mit_aber_nicht_die_chats() {
    use_call_homeserver();
    let (anna, bert, id) = community_with_guest().await;
    let general = anna.create_channel(&id, &id, "Allgemein").await.unwrap();
    channel(&bert, &id, "Allgemein", false).await;
    bert.join_channel(&id, &general).await.unwrap();
    let chat = bert
        .start_direct_chat(&anna.session().user_id)
        .await
        .unwrap();
    eventually("beide Raeume bei Bert", || async {
        let rooms = bert.rooms().await;
        (rooms.len() == 2 && community(&bert, &id).await.rooms.len() == 1).then_some(())
    })
    .await;

    bert.leave_community(&id).await.unwrap();

    eventually("nur der Direktchat bleibt", || async {
        let rooms = bert.rooms().await;
        (bert.communities().await.is_empty() && rooms.len() == 1 && rooms[0].id == chat)
            .then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn unbekannte_raeume_und_leute_werden_abgelehnt() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let id = anna.create_community("Verein").await.unwrap();
    assert!(anna.invite(&id, "bert").await.is_err());
    assert!(anna.join_channel(&id, "!fremd:matrix.test").await.is_err());
    assert!(anna.channels("!fremd:matrix.test").await.is_err());
}
