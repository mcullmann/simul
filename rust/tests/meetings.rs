//! Integrationstest fuer Besprechungen gegen den lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair};
use rust_lib_messenger::core::{Meeting, MessageKind, Repeat};

fn standup() -> Meeting {
    Meeting {
        title: "Wochenrunde".to_owned(),
        start_ms: 1_800_000_000_000,
        minutes: 30,
        repeat: Repeat::Weekly,
        note: "Bitte Zahlen mitbringen".to_owned(),
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn besprechung_planen_absagen_loeschen() {
    let (anna, bert, room_id) = pair().await;
    let nameless = Meeting {
        title: " ".to_owned(),
        ..standup()
    };
    assert!(anna.plan_meeting(&room_id, nameless, "").await.is_err());
    anna.plan_meeting(&room_id, standup(), "Freitag, 9:00 Uhr")
        .await
        .unwrap();

    let seen = eventually("Besprechung bei Bert", || async {
        let all = bert.messages(&room_id).await.unwrap();
        all.into_iter().find(|m| m.kind == MessageKind::Meeting)
    })
    .await;
    assert_eq!(seen.meeting, Some(standup()));
    assert_eq!(seen.body, "Besprechung: Wochenrunde");
    let preview = eventually("Vorschau", || async {
        let rooms = bert.rooms().await;
        rooms.into_iter().find(|r| r.id == room_id)?.preview
    })
    .await;
    assert_eq!(preview.kind, MessageKind::Meeting);

    let event_id = seen.event_id.unwrap();
    let planned = eventually("Uebersicht bei Bert", || async {
        bert.meetings().await.into_iter().next()
    })
    .await;
    assert_eq!((&planned.event_id, planned.declined), (&event_id, false));
    bert.toggle_reaction(&room_id, &event_id, "❌")
        .await
        .unwrap();
    eventually("Absage", || async {
        bert.meetings().await.first()?.declined.then_some(())
    })
    .await;
    eventually("Uebersicht bei Anna", || async {
        (!anna.meetings().await.first()?.declined).then_some(())
    })
    .await;

    anna.delete_message(&room_id, &event_id).await.unwrap();
    eventually("Besprechung ist weg", || async {
        bert.meetings().await.is_empty().then_some(())
    })
    .await;
}
