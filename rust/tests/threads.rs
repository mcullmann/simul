//! Integrationstests fuer Unterhaltungen, Dateien eines Chats und spaeteres Senden gegen den
//! lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair, temp_dir};
use rust_lib_messenger::core::{thread_id, Account, Message, MessageKind};

async fn message(account: &Account, chat: &str, wanted: impl Fn(&Message) -> bool) -> Message {
    eventually("Nachricht", || async {
        let all = account.messages(chat).await.unwrap();
        all.into_iter().find(|m| m.event_id.is_some() && wanted(m))
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn unterhaltung_und_dateien() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "Wer bringt was mit?", &[])
        .await
        .unwrap();
    let root = message(&bert, &room_id, |m| m.body.starts_with("Wer")).await;
    let root_id = root.event_id.unwrap();
    assert_eq!((root.thread_root, root.thread_replies), (None, 0));
    let thread = thread_id(&room_id, &root_id);

    // Antworten stehen in der Unterhaltung und auch im Chat.
    bert.send_text(&thread, "Salat", &[]).await.unwrap();
    let salad = message(&anna, &room_id, |m| m.body == "Salat").await;
    assert_eq!(salad.thread_root.as_deref(), Some(root_id.as_str()));
    anna.send_text(&room_id, "Nebenbei", &[]).await.unwrap();
    message(&anna, &thread, |m| m.body == "Salat").await;
    anna.send_text(&thread, "Danke", &[]).await.unwrap();
    message(&bert, &room_id, |m| m.body == "Nebenbei").await;

    // Wer sie erst jetzt oeffnet, laedt sie nach, wie die Oberflaeche es tut.
    // Was schon vorher ankam, steht sonst nicht immer darin.
    eventually("ganze Unterhaltung", || async {
        bert.load_older(&thread).await.unwrap();
        let all = bert.messages(&thread).await.unwrap();
        let texts: Vec<_> = all
            .into_iter()
            .filter(|m| m.kind == MessageKind::Text)
            .map(|m| m.body)
            .collect();
        (texts == ["Wer bringt was mit?", "Salat", "Danke"]).then_some(())
    })
    .await;
    message(&bert, &room_id, |m| m.thread_replies == 2).await;
    message(&anna, &room_id, |m| m.thread_replies == 2).await;

    // Reagieren geht auch in der Unterhaltung.
    let salad_id = salad.event_id.unwrap();
    anna.toggle_reaction(&thread, &salad_id, "👍")
        .await
        .unwrap();
    message(&bert, &room_id, |m| {
        m.body == "Salat" && m.reactions.len() == 1
    })
    .await;

    // Entwuerfe von Chat und Unterhaltung sind getrennt.
    anna.set_draft(&thread, "noch was").await.unwrap();
    assert_eq!(anna.draft(&room_id).await.unwrap(), None);
    assert_eq!(
        anna.draft(&thread).await.unwrap().as_deref(),
        Some("noch was")
    );

    // Gelesen in der Unterhaltung heisst gelesen im Chat.
    eventually("Ungelesenes", || async {
        let rooms = bert.rooms().await;
        let room = rooms.into_iter().find(|r| r.id == room_id)?;
        (room.unread > 0).then_some(())
    })
    .await;
    bert.mark_read(&thread, false).await.unwrap();
    eventually("alles gelesen", || async {
        let rooms = bert.rooms().await;
        let room = rooms.into_iter().find(|r| r.id == room_id)?;
        (room.unread == 0).then_some(())
    })
    .await;

    // Dateien: aus Chat und Unterhaltung, neueste zuerst.
    let dir = temp_dir("dateien");
    let path = dir.join("Einkauf.txt");
    std::fs::write(&path, "Tomaten").unwrap();
    anna.send_file(&thread, &path, Some("Die Liste"), None, None)
        .await
        .unwrap();
    message(&bert, &thread, |m| m.kind == MessageKind::File).await;
    let path = dir.join("Foto.png");
    std::fs::write(&path, [0u8; 8]).unwrap();
    bert.send_file(&room_id, &path, None, Some((2, 2)), None)
        .await
        .unwrap();
    let files = eventually("beide Dateien", || async {
        let files = anna.shared_files(&room_id).await.unwrap();
        (files.len() == 2).then_some(files)
    })
    .await;
    assert_eq!(files[0].attachment.name, "Foto.png");
    assert_eq!(files[0].kind, MessageKind::Image);
    assert_eq!(files[1].attachment.name, "Einkauf.txt");
    assert_eq!(files[1].sender, anna.session().user_id);
}

#[tokio::test(flavor = "multi_thread")]
async fn spaeter_senden() {
    let (anna, bert, room_id) = pair().await;
    for (text, at) in [("dritte", 3000), ("erste", 1000), ("zweite", 2000)] {
        anna.schedule_text(&room_id, text, Vec::new(), at)
            .await
            .unwrap();
    }
    assert!(anna
        .schedule_text("!fremd:matrix.test", "x", Vec::new(), 1)
        .await
        .is_err());
    assert_eq!(anna.send_scheduled(999).await.unwrap(), 0);
    let waiting = anna.scheduled_texts().await.unwrap();
    let texts: Vec<_> = waiting.iter().map(|s| s.text.as_str()).collect();
    assert_eq!(texts, ["erste", "zweite", "dritte"]);

    anna.cancel_scheduled(waiting[1].id).await.unwrap();
    assert_eq!(anna.send_scheduled(2500).await.unwrap(), 1);
    // Noch einmal zur selben Zeit schickt nichts doppelt.
    assert_eq!(anna.send_scheduled(2500).await.unwrap(), 0);
    message(&bert, &room_id, |m| m.body == "erste").await;
    let waiting = anna.scheduled_texts().await.unwrap();
    assert_eq!(waiting.len(), 1);
    assert_eq!(waiting[0].text, "dritte");
}
