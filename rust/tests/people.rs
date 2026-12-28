//! Integrationstest fuer Gruppen, Mitglieder, Profil und Blockieren gegen den
//! lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, new_account, pair};
use rust_lib_messenger::core::{Account, Person, Presence, Role};

/// Ein gueltiges PNG mit 1x1 Pixel.
const PNG: [u8; 70] = [
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
    0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xf0,
    0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x56, 0xc7, 0x2f, 0x0d, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
    0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
];

async fn person(account: &Account, room: &str, user: &str) -> Option<Person> {
    let people = account.people(room).await.ok()?.people;
    people.into_iter().find(|p| p.user_id == user)
}

#[tokio::test(flavor = "multi_thread")]
async fn gruppe_mitglieder_und_rechte() {
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, _, _) = new_account("bert").await;
    let anna_id = anna.session().user_id;
    let bert_id = bert.session().user_id;

    assert!(anna.create_group(" ", &[]).await.is_err());
    assert!(anna.create_group("Fest", &["bert".into()]).await.is_err());
    let room = anna
        .create_group("Fest  2027", std::slice::from_ref(&bert_id))
        .await
        .unwrap();
    eventually("Einladung", || async {
        let rooms = bert.rooms().await;
        rooms.into_iter().find(|r| r.id == room && r.is_invite)
    })
    .await;
    let invited = eventually("Eingeladener", || person(&anna, &room, &bert_id)).await;
    assert_eq!(invited.presence, Presence::Invited);
    bert.join(&room).await.unwrap();

    let summary = eventually("Gruppe bei Bert", || async {
        let rooms = bert.rooms().await;
        rooms
            .into_iter()
            .find(|r| r.id == room && !r.is_invite && r.is_encrypted)
    })
    .await;
    assert_eq!(summary.name, "Fest 2027");
    assert!(!summary.is_direct);

    let seen = eventually("Bert als Mitglied", || async {
        let person = person(&anna, &room, &bert_id).await?;
        (person.presence == Presence::Joined).then_some(person)
    })
    .await;
    assert_eq!(seen.role, Role::Member);
    assert!(seen.can_remove && seen.can_ban);
    assert_eq!(seen.roles, [Role::Admin, Role::Moderator, Role::Member]);

    // Bert darf mit Anna nichts machen.
    let boss = eventually("Anna bei Bert", || person(&bert, &room, &anna_id)).await;
    assert!(matches!(boss.role, Role::Admin | Role::Creator));
    assert!(!boss.can_remove && !boss.can_ban && boss.roles.is_empty());
    assert!(!bert.people(&room).await.unwrap().can_rename);

    anna.set_role(&room, &bert_id, Role::Moderator)
        .await
        .unwrap();
    eventually("Bert ist Moderator", || async {
        let own = person(&bert, &room, &bert_id).await?;
        (own.role == Role::Moderator).then_some(())
    })
    .await;
    bert.rename_room(&room, "Sommerfest").await.unwrap();
    let picture = std::env::temp_dir()
        .join(common::unique("bild"))
        .with_extension("png");
    std::fs::write(&picture, PNG).unwrap();
    bert.set_room_picture(&room, Some(&picture)).await.unwrap();
    let url = eventually("Neuer Name und Bild", || async {
        let rooms = anna.rooms().await;
        let room = rooms.into_iter().find(|r| r.id == room)?;
        room.picture.filter(|_| room.name == "Sommerfest")
    })
    .await;
    assert!(!anna.picture(&url).await.unwrap().is_empty());

    anna.remove_member(&room, &bert_id).await.unwrap();
    eventually("Bert ist weg", || async {
        person(&anna, &room, &bert_id).await.is_none().then_some(())
    })
    .await;
    anna.ban_member(&room, &bert_id).await.unwrap();
    let banned = eventually("Bert ist gesperrt", || person(&anna, &room, &bert_id)).await;
    assert_eq!(banned.presence, Presence::Banned);
    assert!(banned.can_unban && !banned.can_ban && banned.roles.is_empty());
    assert!(anna.invite(&room, &bert_id).await.is_err());
    anna.unban_member(&room, &bert_id).await.unwrap();
    eventually("Sperre aufgehoben", || async {
        person(&anna, &room, &bert_id).await.is_none().then_some(())
    })
    .await;
    anna.invite(&room, &bert_id).await.unwrap();
    std::fs::remove_file(picture).unwrap();
}

#[tokio::test(flavor = "multi_thread")]
async fn eigenes_profil() {
    let (anna, bert, room) = pair().await;
    let anna_id = anna.session().user_id;
    assert!(anna.set_display_name("  ").await.is_err());
    anna.set_display_name("Anna  Beispiel").await.unwrap();
    let picture = std::env::temp_dir()
        .join(common::unique("ich"))
        .with_extension("png");
    std::fs::write(&picture, PNG).unwrap();
    anna.set_own_picture(Some(&picture)).await.unwrap();

    let profile = anna.profile().await.unwrap();
    assert_eq!(profile.name.as_deref(), Some("Anna Beispiel"));
    let url = profile.picture.unwrap();
    eventually("Bert sieht Name und Bild", || async {
        let anna = person(&bert, &room, &anna_id).await?;
        (anna.name == "Anna Beispiel" && anna.picture.as_ref() == Some(&url)).then_some(())
    })
    .await;
    // Im Chat zu zweit ist das Bild des anderen das des Chats.
    eventually("Bild in der Chatliste", || async {
        let rooms = bert.rooms().await;
        let room = rooms.into_iter().find(|r| r.id == room)?;
        (room.picture.as_ref() == Some(&url)).then_some(())
    })
    .await;

    anna.set_own_picture(None).await.unwrap();
    assert_eq!(anna.profile().await.unwrap().picture, None);
    std::fs::remove_file(picture).unwrap();
}

#[tokio::test(flavor = "multi_thread")]
async fn blockieren_haelt_nachrichten_fern() {
    let (anna, bert, room) = pair().await;
    let bert_id = bert.session().user_id;
    bert.send_text(&room, "vorher", &[]).await.unwrap();
    let texts = || async {
        let all = anna.messages(&room).await.unwrap();
        all.into_iter().map(|m| m.body).collect::<Vec<_>>()
    };
    eventually("Nachricht vorher", || async {
        texts().await.contains(&"vorher".to_owned()).then_some(())
    })
    .await;

    assert!(anna
        .set_blocked(&anna.session().user_id, true)
        .await
        .is_err());
    let anna_id = anna.session().user_id;
    let group = bert.create_group("Falle", &[anna_id]).await.unwrap();
    eventually("Einladung vorher", || async {
        let rooms = anna.rooms().await;
        rooms.into_iter().find(|r| r.id == group && r.is_invite)
    })
    .await;
    anna.set_blocked(&bert_id, true).await.unwrap();
    eventually("Liste der Blockierten", || async {
        (anna.blocked_users().await == [bert_id.clone()]).then_some(())
    })
    .await;
    bert.send_text(&room, "blockiert", &[]).await.unwrap();
    tokio::time::sleep(std::time::Duration::from_secs(3)).await;
    assert!(!texts().await.contains(&"blockiert".to_owned()));
    assert!(!texts().await.contains(&"vorher".to_owned()));
    assert!(!anna.rooms().await.iter().any(|r| r.id == group));

    anna.set_blocked(&bert_id, false).await.unwrap();
    eventually("Niemand blockiert", || async {
        anna.blocked_users().await.is_empty().then_some(())
    })
    .await;
    bert.send_text(&room, "wieder da", &[]).await.unwrap();
    eventually("Nachricht danach", || async {
        texts()
            .await
            .contains(&"wieder da".to_owned())
            .then_some(())
    })
    .await;
}

/// Gleich nach dem Anlegen kennt der Kern den Raum, aber noch nicht seine Rechte.
#[tokio::test(flavor = "multi_thread")]
async fn a_new_room_has_people_at_once() {
    let (anna, ..) = new_account("anna").await;
    for i in 0..5 {
        let room = anna.create_group(&format!("Neu {i}"), &[]).await.unwrap();
        let people = anna.people(&room).await.unwrap().people;
        assert_eq!(people.len(), 1);
        assert!(people[0].is_own && people[0].role != Role::Member);
    }
}
