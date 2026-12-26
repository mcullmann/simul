//! Integrationstests fuer Umfragen, Weiterleiten und die eigenen
//! Einstellungen eines Chats gegen den lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair, temp_dir};
use rust_lib_messenger::core::{
    Account, Location, Message, MessageKind, Notify, Poll, RoomSummary,
};

async fn message(account: &Account, room_id: &str, wanted: impl Fn(&Message) -> bool) -> Message {
    eventually("Nachricht", || async {
        let all = account.messages(room_id).await.unwrap();
        all.into_iter().find(|m| m.event_id.is_some() && wanted(m))
    })
    .await
}

async fn poll(account: &Account, room_id: &str, wanted: impl Fn(&Poll) -> bool) -> (String, Poll) {
    let found = message(account, room_id, |m| m.poll.as_ref().is_some_and(&wanted)).await;
    (found.event_id.unwrap(), found.poll.unwrap())
}

async fn room(account: &Account, room_id: &str, wanted: impl Fn(&RoomSummary) -> bool) {
    eventually("Zustand des Chats", || async {
        let rooms = account.rooms().await;
        rooms.into_iter().find(|r| r.id == room_id && wanted(r))
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn umfrage_abstimmen_umstimmen_beenden() {
    let (anna, bert, room_id) = pair().await;
    let (anna_id, bert_id) = (anna.session().user_id, bert.session().user_id);
    let answers = ["Pizza".to_owned(), "  ".to_owned(), "Suppe".to_owned()];
    assert!(anna
        .create_poll(&room_id, "Essen?", &answers[..2], false, false)
        .await
        .is_err());
    anna.create_poll(&room_id, "Essen?", &answers, false, false)
        .await
        .unwrap();
    let (event_id, open) = poll(&bert, &room_id, |_| true).await;
    assert_eq!(open.question, "Essen?");
    let texts: Vec<_> = open.answers.iter().map(|a| a.text.as_str()).collect();
    assert_eq!(texts, ["Pizza", "Suppe"]);
    assert_eq!(
        (open.max_selections, open.hidden, open.ended),
        (1, false, false)
    );

    let ids: Vec<_> = open.answers.iter().map(|a| a.id.clone()).collect();
    poll(&anna, &room_id, |_| true).await;
    anna.vote(&room_id, &event_id, vec![ids[0].clone()])
        .await
        .unwrap();
    bert.vote(&room_id, &event_id, vec![ids[0].clone()])
        .await
        .unwrap();
    poll(&anna, &room_id, |p| p.answers[0].voters.len() == 2).await;
    bert.vote(&room_id, &event_id, vec![ids[1].clone()])
        .await
        .unwrap();
    let (_, voted) = poll(&anna, &room_id, |p| p.answers[1].voters.len() == 1).await;
    assert_eq!(voted.answers[0].voters, [anna_id]);
    assert_eq!(voted.answers[1].voters, [bert_id]);

    assert!(bert.end_poll(&room_id, &event_id).await.is_err());
    anna.end_poll(&room_id, &event_id).await.unwrap();
    poll(&bert, &room_id, |p| p.ended).await;
    assert!(bert.vote(&room_id, &event_id, vec![]).await.is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn weiterleiten_von_text_und_datei() {
    let (anna, bert, room_id) = pair().await;
    let target = anna.create_community("Ablage").await.unwrap();
    let target = anna
        .create_channel(&target, &target, "Notizen")
        .await
        .unwrap();
    bert.send_text(&room_id, "**wichtig**", &[]).await.unwrap();
    let dir = temp_dir("forward");
    let path = dir.join("plan.txt");
    std::fs::write(&path, b"geheimer Plan").unwrap();
    bert.send_file(&room_id, &path, None, None, None)
        .await
        .unwrap();

    let text = message(&anna, &room_id, |m| m.body == "**wichtig**").await;
    let file = message(&anna, &room_id, |m| m.kind == MessageKind::File).await;
    for source in [&text, &file] {
        let id = source.event_id.as_ref().unwrap();
        anna.forward(&room_id, id, &target).await.unwrap();
    }
    let copy = message(&anna, &target, |m| m.body == "**wichtig**").await;
    assert_eq!(copy.formatted.as_deref(), Some("<strong>wichtig</strong>"));
    assert!(copy.is_own);
    let copy = message(&anna, &target, |m| m.kind == MessageKind::File).await;
    let bytes = anna
        .attachment_bytes(&target, &copy.event_id.unwrap(), false)
        .await
        .unwrap();
    assert_eq!(bytes, b"geheimer Plan");
}

#[tokio::test(flavor = "multi_thread")]
async fn eigene_einstellungen_eines_chats() {
    let (anna, bert, room_id) = pair().await;
    room(&anna, &room_id, |r| !r.favourite && r.notify == Notify::All).await;
    anna.set_favourite(&room_id, true).await.unwrap();
    anna.mark_unread(&room_id).await.unwrap();
    anna.set_notify(&room_id, Notify::Nothing).await.unwrap();
    room(&anna, &room_id, |r| {
        r.favourite && r.marked_unread && r.notify == Notify::Nothing
    })
    .await;

    // Stummgeschaltet kommt kein Hinweis mehr.
    use futures_util::StreamExt;
    let mut hints = Box::pin(anna.notifications());
    bert.send_text(&room_id, "Hallo?", &[]).await.unwrap();
    message(&anna, &room_id, |m| m.body == "Hallo?").await;
    let hint = tokio::time::timeout(std::time::Duration::from_secs(2), hints.next()).await;
    assert!(hint.is_err());

    anna.mark_read(&room_id, true).await.unwrap();
    anna.set_favourite(&room_id, false).await.unwrap();
    anna.set_notify(&room_id, Notify::Mentions).await.unwrap();
    room(&anna, &room_id, |r| {
        !r.favourite && !r.marked_unread && r.notify == Notify::Mentions
    })
    .await;
    anna.set_notify(&room_id, Notify::All).await.unwrap();
    room(&anna, &room_id, |r| r.notify == Notify::All).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn entwurf_bleibt_je_chat() {
    let (anna, _bert, room_id) = pair().await;
    assert_eq!(anna.draft(&room_id).await.unwrap(), None);
    anna.set_draft(&room_id, "Morgen bri").await.unwrap();
    assert_eq!(anna.draft(&room_id).await.unwrap().unwrap(), "Morgen bri");
    anna.set_draft(&room_id, "").await.unwrap();
    assert_eq!(anna.draft(&room_id).await.unwrap(), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn standort_senden_und_weiterleiten() {
    let (anna, bert, room_id) = pair().await;
    let place = Location::new(52.5163, 13.3777, Some(20.0), "Am Tor", false).unwrap();
    anna.send_location(&room_id, &place).await.unwrap();
    let got = message(&bert, &room_id, |m| m.kind == MessageKind::Location).await;
    assert_eq!(got.place.as_ref(), Some(&place));
    assert_eq!(got.body, "Standort: Am Tor");
    room(&bert, &room_id, |r| {
        r.preview
            .as_ref()
            .is_some_and(|p| p.kind == MessageKind::Location && p.text == "Standort: Am Tor")
    })
    .await;

    let id = got.event_id.unwrap();
    bert.forward(&room_id, &id, &room_id).await.unwrap();
    let copy = message(&anna, &room_id, |m| {
        m.kind == MessageKind::Location && !m.is_own
    })
    .await;
    assert_eq!(copy.place, Some(place));

    // In einer Unterhaltung bleibt der Standort in ihr.
    let position = Location::new(-1.5, 2.25, None, "", true).unwrap();
    let thread = format!("{room_id}|{id}");
    anna.send_location(&thread, &position).await.unwrap();
    let answer = message(&bert, &thread, |m| m.place.as_ref() == Some(&position)).await;
    assert_eq!(answer.thread_root, Some(id));
}
