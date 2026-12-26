//! Integrationstest fuer Helferlisten gegen den lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair};
use rust_lib_messenger::core::{HelperList, HelperTask, MessageKind};

fn party() -> HelperList {
    let task = |name: &str, wanted| HelperTask {
        name: name.to_owned(),
        wanted,
    };
    HelperList {
        title: "Sommerfest".to_owned(),
        note: "Samstag ab 14 Uhr".to_owned(),
        tasks: vec![task("Grill", 2), task("Kuchen backen", 3)],
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn helferliste_senden_und_eintragen() {
    let (anna, bert, room_id) = pair().await;
    let empty = HelperList {
        tasks: Vec::new(),
        ..party()
    };
    assert!(anna.send_helper_list(&room_id, empty).await.is_err());
    anna.send_helper_list(&room_id, party()).await.unwrap();

    let seen = eventually("Helferliste bei Bert", || async {
        let all = bert.messages(&room_id).await.unwrap();
        all.into_iter().find(|m| m.kind == MessageKind::Helpers)
    })
    .await;
    assert_eq!(seen.helpers, Some(party()));
    assert_eq!(seen.body, "Helferliste: Sommerfest");
    let preview = eventually("Vorschau", || async {
        let rooms = bert.rooms().await;
        rooms.into_iter().find(|r| r.id == room_id)?.preview
    })
    .await;
    assert_eq!(preview.kind, MessageKind::Helpers);

    let (key, _) = seen.helpers.as_ref().unwrap().keyed().nth(1).unwrap();
    bert.toggle_reaction(&room_id, &seen.event_id.unwrap(), key)
        .await
        .unwrap();
    let helper = eventually("Eintrag bei Anna", || async {
        let all = anna.messages(&room_id).await.unwrap();
        let list = all.into_iter().find(|m| m.kind == MessageKind::Helpers)?;
        let taken = list.reactions.into_iter().find(|r| r.key == key)?;
        taken.senders.into_iter().next()
    })
    .await;
    assert_eq!(helper, bert.session().user_id);
}
