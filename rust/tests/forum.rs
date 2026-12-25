//! Integrationstest fuer Foren gegen den lokalen Synapse-Testserver.

#![recursion_limit = "256"]

mod common;

use common::{community_with_guest, eventually, temp_dir, use_call_homeserver};
use rust_lib_messenger::core::{
    thread_id, Account, Channel, Forum, MediaDetails, Message, MessageKind, Notify, Post,
    PreviewPicture, Vote,
};

async fn channel(account: &Account, community_id: &str, id: &str) -> Channel {
    eventually("Kanal", || async {
        account.refresh_community(community_id).await.ok()?;
        let groups = account.channels(community_id).await.ok()?;
        groups
            .into_iter()
            .flat_map(|g| g.channels)
            .find(|c| c.id == id)
    })
    .await
}

async fn message(account: &Account, chat: &str, wanted: impl Fn(&Message) -> bool) -> Message {
    eventually("Nachricht", || async {
        let all = account.messages(chat).await.unwrap();
        all.into_iter().find(|m| m.event_id.is_some() && wanted(m))
    })
    .await
}

/// Zeichen und Zahl der Stimmen.
fn votes(message: &Message) -> Vec<(&str, u64)> {
    let all = message.reactions.iter();
    all.map(|r| (r.key.as_str(), r.count)).collect()
}

fn size(width: u32, height: u32) -> MediaDetails {
    MediaDetails {
        size: Some((width, height)),
        ..Default::default()
    }
}

fn cake() -> Post {
    Post {
        title: "Welcher Kuchen?".to_owned(),
        text: "Zur **Auswahl** stehen zwei.".to_owned(),
        link: Some("https://example.org/kuchen".to_owned()),
        topic: Some("Backen".to_owned()),
        spoiler: true,
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn beitraege_stimmen_und_kommentare() {
    use_call_homeserver();
    let (anna, bert, community) = community_with_guest().await;
    let forum = anna
        .create_forum(&community, &community, "Rezepte", true)
        .await
        .unwrap();
    // Schon vor dem Beitritt ist zu sehen, dass es ein Forum ist.
    let seen = channel(&bert, &community, &forum).await;
    assert!(seen.is_forum && !seen.is_joined);
    let general = anna
        .create_channel(&community, &community, "Allgemein")
        .await
        .unwrap();
    assert!(!channel(&anna, &community, &general).await.is_forum);
    bert.join_channel(&community, &forum).await.unwrap();
    eventually("Forum in der Chatliste", || async {
        let rooms = bert.rooms().await;
        rooms
            .into_iter()
            .find(|r| r.id == forum && r.is_forum && r.is_encrypted && r.notify == Notify::Mentions)
    })
    .await;
    eventually("Bert im Forum aus Annas Sicht", || async {
        (anna.joined_member_count(&forum).await == Some(2)).then_some(())
    })
    .await;

    let untitled = Post {
        title: " ".to_owned(),
        ..cake()
    };
    assert!(anna.send_post(&forum, untitled, None).await.is_err());
    anna.send_post(&forum, cake(), None).await.unwrap();
    let post = message(&bert, &forum, |m| m.kind == MessageKind::Post).await;
    assert_eq!(post.post, Some(cake()));
    assert_eq!(post.body, "Welcher Kuchen?");
    assert_eq!(
        post.formatted.as_deref(),
        Some("Zur <strong>Auswahl</strong> stehen zwei.")
    );
    let post_id = post.event_id.unwrap();

    // Eine Stimme ersetzt die andere.
    bert.vote_message(&forum, &post_id, Vote::Up).await.unwrap();
    message(&anna, &forum, |m| votes(m) == [("⬆️", 1)]).await;
    bert.vote_message(&forum, &post_id, Vote::Down)
        .await
        .unwrap();
    message(&anna, &forum, |m| votes(m) == [("⬇️", 1)]).await;
    message(&bert, &forum, |m| votes(m) == [("⬇️", 1)]).await;
    bert.vote_message(&forum, &post_id, Vote::None)
        .await
        .unwrap();
    message(&anna, &forum, |m| {
        m.kind == MessageKind::Post && m.reactions.is_empty()
    })
    .await;

    // Kommentare: einer zum Beitrag, einer zum Kommentar.
    let comments = thread_id(&forum, &post_id);
    bert.send_reply(&comments, &post_id, "Apfel", &[])
        .await
        .unwrap();
    let apple = message(&anna, &comments, |m| m.body == "Apfel").await;
    assert_eq!(apple.reply_to.as_ref().unwrap().event_id, post_id);
    let apple_id = apple.event_id.unwrap();
    anna.send_reply(&comments, &apple_id, "Mit Zimt?", &[])
        .await
        .unwrap();
    anna.vote_message(&comments, &apple_id, Vote::Up)
        .await
        .unwrap();
    let cinnamon = message(&bert, &comments, |m| m.body == "Mit Zimt?").await;
    assert_eq!(cinnamon.reply_to.unwrap().event_id, apple_id);
    message(&bert, &comments, |m| {
        m.body == "Apfel" && votes(m) == [("⬆️", 1)]
    })
    .await;

    // Bearbeiten: Titel und Text sind danach neu, die Stimmen bleiben.
    bert.vote_message(&forum, &post_id, Vote::Up).await.unwrap();
    let changed = Post {
        text: "Nachtrag: Apfel.".to_owned(),
        link: None,
        ..cake()
    };
    anna.edit_post(&forum, &post_id, changed.clone())
        .await
        .unwrap();
    let seen = message(&bert, &forum, |m| {
        m.kind == MessageKind::Post && m.edited && !m.reactions.is_empty()
    })
    .await;
    assert_eq!(seen.post, Some(changed));
    assert!(bert.edit_post(&forum, &post_id, cake()).await.is_err());

    // Weitergeleitet bleibt es ein Beitrag, in der neuesten Fassung.
    let seen = seen.post.unwrap();
    bert.forward(&forum, &post_id, &forum).await.unwrap();
    message(&anna, &forum, |m| {
        !m.is_own && m.post.as_ref() == Some(&seen)
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn video_im_beitrag_mit_vorschaubild() {
    use_call_homeserver();
    let (anna, _, community) = community_with_guest().await;
    let forum = anna
        .create_forum(&community, &community, "Filme", true)
        .await
        .unwrap();
    let path = temp_dir("filmbeitrag").join("Strand.webm");
    std::fs::write(&path, [9u8; 32]).unwrap();
    let details = MediaDetails {
        size: Some((640, 360)),
        duration_ms: Some(4_000),
        preview: Some(PreviewPicture {
            jpeg: vec![5; 8],
            width: 320,
            height: 180,
        }),
    };
    anna.send_post(&forum, cake(), Some((&path, details)))
        .await
        .unwrap();
    let post = message(&anna, &forum, |m| m.kind == MessageKind::Post).await;
    assert_eq!(post.post, Some(cake()));
    let video = post.attachment.unwrap();
    assert_eq!(video.name, "Strand.webm");
    assert_eq!(video.mime.as_deref(), Some("video/webm"));
    assert_eq!((video.width, video.duration_ms), (Some(640), Some(4_000)));
    let id = post.event_id.unwrap();
    let preview = anna.attachment_bytes(&forum, &id, true).await.unwrap();
    assert_eq!(preview, [5; 8]);
    let bytes = anna.attachment_bytes(&forum, &id, false).await.unwrap();
    assert_eq!(bytes, [9; 32]);
}

#[tokio::test(flavor = "multi_thread")]
async fn bild_im_beitrag_und_offenes_forum() {
    use_call_homeserver();
    let (anna, bert, community) = community_with_guest().await;
    let forum = anna
        .create_forum(&community, &community, "Fotos", false)
        .await
        .unwrap();
    let path = temp_dir("beitrag").join("Garten.png");
    std::fs::write(&path, [7u8; 16]).unwrap();
    let post = Post {
        title: "Mein Garten".to_owned(),
        text: String::new(),
        link: None,
        topic: None,
        spoiler: false,
    };
    anna.send_post(&forum, post.clone(), Some((&path, size(4, 2))))
        .await
        .unwrap();
    let sent = message(&anna, &forum, |m| m.kind == MessageKind::Post).await;
    // In der Kanalliste steht der Titel.
    let preview = eventually("Vorschau", || async {
        let rooms = anna.rooms().await;
        rooms.into_iter().find(|r| r.id == forum)?.preview
    })
    .await;
    assert_eq!(
        (preview.kind, preview.text.as_str()),
        (MessageKind::Post, "Mein Garten")
    );
    let comments = thread_id(&forum, sent.event_id.as_ref().unwrap());
    anna.send_reply(&comments, sent.event_id.as_ref().unwrap(), "Schön", &[])
        .await
        .unwrap();
    let comment = message(&anna, &comments, |m| m.body == "Schön").await;
    anna.vote_message(&comments, comment.event_id.as_ref().unwrap(), Vote::Up)
        .await
        .unwrap();

    // Unverschluesselt liest auch mit, wer spaeter kommt, samt Stimmen.
    channel(&bert, &community, &forum).await;
    bert.join_channel(&community, &forum).await.unwrap();
    let seen = eventually("Beitrag beim Neuen", || async {
        bert.load_older(&forum).await.ok()?;
        let all = bert.messages(&forum).await.ok()?;
        all.into_iter().find(|m| m.kind == MessageKind::Post)
    })
    .await;
    assert_eq!(seen.post, Some(post));
    let picture = seen.attachment.as_ref().unwrap();
    assert_eq!((picture.width, picture.height), (Some(4), Some(2)));
    let bytes = bert
        .attachment_bytes(&forum, seen.event_id.as_ref().unwrap(), false)
        .await
        .unwrap();
    assert_eq!(bytes, [7u8; 16]);
    eventually("Kommentar mit Stimme beim Neuen", || async {
        bert.load_older(&comments).await.ok()?;
        let all = bert.messages(&comments).await.ok()?;
        all.into_iter()
            .find(|m| m.body == "Schön" && votes(m) == [("⬆️", 1)])
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn einrichten_sperren_und_aufraeumen() {
    use_call_homeserver();
    let (anna, bert, community) = community_with_guest().await;
    let id = anna
        .create_forum(&community, &community, "Rezepte", true)
        .await
        .unwrap();
    channel(&bert, &community, &id).await;
    bert.join_channel(&community, &id).await.unwrap();
    let leading = Forum {
        can_manage: true,
        can_pin: true,
        can_delete: true,
        ..Forum::default()
    };
    assert_eq!(anna.forum(&id).await.unwrap(), leading);
    assert_eq!(bert.forum(&id).await.unwrap(), Forum::default());

    let lines = |all: &[&str]| all.iter().map(ToString::to_string).collect::<Vec<_>>();
    anna.set_up_forum(
        &id,
        " Alles zum Kochen ",
        lines(&["Backen", " ", "Backen", "Grillen"]),
        lines(&["Seid nett"]),
    )
    .await
    .unwrap();
    let seen = eventually("Einrichtung bei Bert", || async {
        let forum = bert.forum(&id).await.ok()?;
        (forum.about == "Alles zum Kochen").then_some(forum)
    })
    .await;
    assert_eq!(seen.topics, ["Backen", "Grillen"]);
    assert_eq!(seen.rules, ["Seid nett"]);
    let refused = bert
        .set_up_forum(&id, "", Vec::new(), Vec::new())
        .await
        .unwrap_err();
    assert!(refused.to_string().contains("nur Moderatoren"));

    eventually("Bert im Forum", || async {
        let post = Post {
            spoiler: false,
            ..cake()
        };
        bert.send_post(&id, post, None).await.ok()
    })
    .await;
    let post = message(&anna, &id, |m| m.kind == MessageKind::Post).await;
    let post_id = post.event_id.unwrap();
    anna.lock_post(&id, &post_id, true).await.unwrap();
    assert_eq!(
        bert.forum(&id).await.unwrap().locked,
        std::slice::from_ref(&post_id)
    );
    // Die uebrige Einrichtung bleibt dabei stehen, und umgekehrt.
    anna.set_up_forum(&id, "Alles zum Kochen", lines(&["Backen"]), Vec::new())
        .await
        .unwrap();
    let now = bert.forum(&id).await.unwrap();
    assert_eq!((now.locked.len(), now.topics.len()), (1, 1));
    assert!(bert.lock_post(&id, &post_id, false).await.is_err());
    anna.lock_post(&id, &post_id, false).await.unwrap();
    assert!(anna.forum(&id).await.unwrap().locked.is_empty());

    anna.report_message(&id, &post_id, "Werbung").await.unwrap();
    // Wer moderiert, darf auch Fremdes loeschen.
    anna.delete_message(&id, &post_id).await.unwrap();
    message(&bert, &id, |m| m.kind == MessageKind::Redacted).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn oeffentlich_finden_betreten_und_merken() {
    use_call_homeserver();
    let (anna, bert, _) = community_with_guest().await;
    let name = common::unique("Sterne");
    let forum = anna
        .create_public_forum(&name, "Alles am Himmel")
        .await
        .unwrap();
    assert!(forum.is_listed);
    let id = forum.id;
    // Denselben Namen darf es zweimal geben, die Adresse nicht.
    let twin = anna.create_public_forum(&name, "").await.unwrap();
    assert_ne!(twin.address, forum.address);
    anna.send_post(&id, cake(), None).await.unwrap();
    let post = message(&anna, &id, |m| m.kind == MessageKind::Post).await;
    let post_id = post.event_id.unwrap();
    anna.send_reply(&thread_id(&id, &post_id), &post_id, "Marmorkuchen", &[])
        .await
        .unwrap();

    let found = eventually("Forum im Verzeichnis", || async {
        let found = bert.find_forums(&name, None).await.unwrap();
        found.into_iter().find(|f| f.id == id)
    })
    .await;
    assert_eq!((found.name.as_str(), found.is_joined), (&*name, false));
    assert_eq!(found.about, "Alles am Himmel");
    assert!(bert
        .find_forums("gibt es nicht", None)
        .await
        .unwrap()
        .is_empty());

    // Dasselbe Forum ueber seine Adresse.
    let direct = bert.find_forums(&forum.address, None).await.unwrap();
    assert_eq!(direct[0].id, id);
    assert_eq!(direct[0].about, "Alles am Himmel");
    assert_eq!(direct[0].server.as_deref(), Some("matrix.test"));
    assert!(bert
        .find_forums("#gibt-es-nicht:matrix.test", None)
        .await
        .unwrap()
        .is_empty());

    // Auch wer spaeter kommt, liest alles.
    bert.join_public_forum(&id, None).await.unwrap();
    let chat = thread_id(&id, &post_id);
    let comment = eventually("Kommentar bei Bert", || async {
        let _ = bert.load_older(&id).await;
        let all = bert.messages(&chat).await.ok()?;
        all.into_iter().find(|m| m.body == "Marmorkuchen")
    })
    .await
    .event_id
    .unwrap();

    bert.save_post(&id, &post_id, true).await.unwrap();
    bert.save_post(&id, &comment, true).await.unwrap();
    assert_eq!(
        bert.saved_ids().await.unwrap(),
        [post_id.clone(), comment.clone()]
    );
    let saved = bert.saved_posts().await.unwrap();
    assert_eq!(saved[0].title.as_deref(), Some("Marmorkuchen"));
    assert_eq!(saved[0].post_id.as_ref(), Some(&post_id));
    assert_eq!(saved[0].room_name.as_ref(), Some(&name));
    assert_eq!(saved[1].title.as_deref(), Some("Welcher Kuchen?"));
    assert_eq!(saved[1].post_id, None);
    bert.save_post(&id, &comment, false).await.unwrap();
    assert_eq!(bert.saved_ids().await.unwrap(), [post_id]);
}
