//! Integrationstests fuer Antworten, Reaktionen, Bilder und Dateien
//! gegen den lokalen Wegwerf-Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair, temp_dir};
use rust_lib_messenger::core::{
    Account, CoreError, MediaDetails, Mention, Message, MessageKind, PreviewPicture, SendState,
};

/// Wartet, bis eine Nachricht mit diesem Text angekommen und gesendet ist.
async fn message_with_body(account: &Account, room_id: &str, body: &str) -> Message {
    eventually(&format!("Nachricht '{body}'"), || async {
        account
            .messages(room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == body && m.send_state == SendState::Sent && m.event_id.is_some())
    })
    .await
}

/// Ein gueltiges PNG mit 1x1 Pixel.
const PNG: &[u8] = &[
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
    0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xf0,
    0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x56, 0xc7, 0x2f, 0x0d, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
    0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
];

#[tokio::test(flavor = "multi_thread")]
async fn antwort_zeigt_die_zitierte_nachricht() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "Kommst du heute?", &[])
        .await
        .unwrap();
    let question = message_with_body(&bert, &room_id, "Kommst du heute?").await;
    assert!(question.reply_to.is_none());

    bert.send_reply(
        &room_id,
        question.event_id.as_deref().unwrap(),
        "Ja, um acht",
        &[],
    )
    .await
    .expect("Antwort senden");

    let answer = eventually("Antwort mit Zitat bei Anna", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Ja, um acht" && m.reply_to.is_some())
    })
    .await;
    let quoted = answer.reply_to.unwrap();
    assert_eq!(quoted.body, "Kommst du heute?");
    assert!(quoted.sender.starts_with("@anna"));
}

#[tokio::test(flavor = "multi_thread")]
async fn reaktion_laesst_sich_setzen_und_zuruecknehmen() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "Geschafft", &[]).await.unwrap();
    let event_id = message_with_body(&bert, &room_id, "Geschafft")
        .await
        .event_id
        .unwrap();

    bert.toggle_reaction(&room_id, &event_id, "👍")
        .await
        .expect("Reaktion setzen");

    // Anna sieht eine fremde Reaktion, Bert seine eigene.
    let at_anna = eventually("Reaktion bei Anna", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| !m.reactions.is_empty())
    })
    .await;
    assert_eq!(at_anna.reactions.len(), 1);
    assert_eq!(at_anna.reactions[0].key, "👍");
    assert_eq!(at_anna.reactions[0].count, 1);
    assert!(!at_anna.reactions[0].mine);
    eventually("eigene Reaktion bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.reactions.iter().any(|r| r.key == "👍" && r.mine))
    })
    .await;

    // Anna reagiert gleich: ein Eintrag mit zwei Stimmen.
    anna.toggle_reaction(&room_id, &event_id, "👍")
        .await
        .unwrap();
    eventually("zwei Stimmen bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.reactions.iter().any(|r| r.key == "👍" && r.count == 2))
    })
    .await;

    // Bert nimmt seine Reaktion zurueck.
    bert.toggle_reaction(&room_id, &event_id, "👍")
        .await
        .expect("Reaktion zuruecknehmen");
    eventually("nur noch Annas Stimme", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.reactions.len() == 1 && m.reactions[0].count == 1 && m.reactions[0].mine)
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn bild_kommt_verschluesselt_an_und_laesst_sich_laden() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("bild").join("urlaub.png");
    std::fs::write(&path, PNG).unwrap();

    anna.send_file(&room_id, &path, Some("Schau mal"), Some((1, 1)), None)
        .await
        .expect("Bild senden");

    let image = eventually("Bild bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::Image && m.event_id.is_some())
    })
    .await;
    assert_eq!(image.body, "Schau mal", "Bildunterschrift");
    let attachment = image.attachment.expect("Bild hat einen Anhang");
    assert_eq!(attachment.name, "urlaub.png");
    assert_eq!(attachment.mime.as_deref(), Some("image/png"));
    assert_eq!(attachment.size, Some(PNG.len() as u64));
    assert_eq!((attachment.width, attachment.height), (Some(1), Some(1)));

    let event_id = image.event_id.unwrap();
    let bytes = bert
        .attachment_bytes(&room_id, &event_id, false)
        .await
        .expect("Bild laden");
    assert_eq!(bytes, PNG, "entschluesselt und unveraendert");
    // Ohne eigenes Vorschaubild liefert die Vorschau das Bild selbst.
    let preview = bert
        .attachment_bytes(&room_id, &event_id, true)
        .await
        .expect("Vorschau laden");
    assert_eq!(preview, PNG);
}

#[tokio::test(flavor = "multi_thread")]
async fn video_kommt_mit_massen_dauer_und_vorschaubild_an() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("video").join("strand.webm");
    std::fs::write(&path, b"kein echtes Video").unwrap();
    let details = MediaDetails {
        size: Some((640, 360)),
        duration_ms: Some(12_500),
        preview: Some(PreviewPicture {
            jpeg: PNG.to_vec(),
            width: 320,
            height: 180,
        }),
    };
    anna.send_media(&room_id, &path, Some("Am Meer"), details, None)
        .await
        .expect("Video senden");

    let video = eventually("Video bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::Video && m.event_id.is_some())
    })
    .await;
    assert_eq!(video.body, "Am Meer");
    let attachment = video.attachment.expect("Video hat einen Anhang");
    assert_eq!(attachment.name, "strand.webm");
    assert_eq!(attachment.mime.as_deref(), Some("video/webm"));
    assert_eq!(
        (attachment.width, attachment.height, attachment.duration_ms),
        (Some(640), Some(360), Some(12_500))
    );
    let event_id = video.event_id.unwrap();
    let preview = bert.attachment_bytes(&room_id, &event_id, true).await;
    assert_eq!(preview.unwrap(), PNG, "das Vorschaubild, nicht das Video");
    let bytes = bert.attachment_bytes(&room_id, &event_id, false).await;
    assert_eq!(bytes.unwrap(), b"kein echtes Video");
}

#[tokio::test(flavor = "multi_thread")]
async fn video_ohne_vorschaubild_wird_fuer_die_vorschau_nicht_geladen() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("video-ohne-bild").join("film.mp4");
    std::fs::write(&path, b"viele Megabyte").unwrap();
    anna.send_file(&room_id, &path, None, None, None)
        .await
        .expect("Video senden");

    let video = eventually("Video bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::Video && m.event_id.is_some())
    })
    .await;
    let preview = bert
        .attachment_bytes(&room_id, video.event_id.as_deref().unwrap(), true)
        .await;
    assert!(matches!(preview, Err(CoreError::NoPreview)));
    let files = bert.shared_files(&room_id).await.unwrap();
    assert_eq!(files[0].kind, MessageKind::Video);
}

#[tokio::test(flavor = "multi_thread")]
async fn datei_kommt_an_und_laesst_sich_speichern() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("datei").join("protokoll.txt");
    std::fs::write(&path, "Tagesordnung").unwrap();

    anna.send_file(&room_id, &path, None, None, None)
        .await
        .expect("Datei senden");

    let file = eventually("Datei bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::File && m.event_id.is_some())
    })
    .await;
    assert_eq!(file.body, "", "ohne Bildunterschrift bleibt der Text leer");
    let attachment = file.attachment.expect("Datei hat einen Anhang");
    assert_eq!(attachment.name, "protokoll.txt");
    assert_eq!(attachment.mime.as_deref(), Some("text/plain"));

    let target = temp_dir("ziel").join("protokoll.txt");
    bert.save_attachment(&room_id, file.event_id.as_deref().unwrap(), &target)
        .await
        .expect("Datei speichern");
    assert_eq!(std::fs::read_to_string(&target).unwrap(), "Tagesordnung");
}

#[tokio::test(flavor = "multi_thread")]
async fn sticker_kommt_verschluesselt_an_und_laesst_sich_weiterleiten() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("sticker").join("katze.png");
    std::fs::write(&path, PNG).unwrap();
    anna.send_sticker(&room_id, &path, "Winkende Katze", Some((1, 1)))
        .await
        .expect("Sticker senden");
    // Die Datei ist sofort entbehrlich.
    std::fs::remove_file(&path).unwrap();

    let stickers = |count: usize| {
        let (bert, room_id) = (&bert, &room_id);
        move || async move {
            let found: Vec<_> = bert
                .messages(room_id)
                .await
                .ok()?
                .into_iter()
                .filter(|m| m.kind == MessageKind::Sticker && m.event_id.is_some())
                .collect();
            (found.len() == count).then_some(found)
        }
    };
    let sticker = eventually("Sticker bei Bert", stickers(1)).await.remove(0);
    let attachment = sticker.attachment.expect("Sticker hat ein Bild");
    assert_eq!(attachment.name, "Winkende Katze");
    assert_eq!(attachment.mime.as_deref(), Some("image/png"));
    assert_eq!((attachment.width, attachment.height), (Some(1), Some(1)));
    let event_id = sticker.event_id.unwrap();
    let bytes = bert
        .attachment_bytes(&room_id, &event_id, true)
        .await
        .expect("Sticker laden");
    assert_eq!(bytes, PNG, "entschluesselt und unveraendert");

    bert.forward(&room_id, &event_id, &room_id)
        .await
        .expect("Sticker weiterleiten");
    eventually("weitergeleiteter Sticker", stickers(2)).await;

    // Was kein Bild ist, wird nicht als Sticker verschickt.
    let text = temp_dir("sticker").join("notiz.txt");
    std::fs::write(&text, "Hallo").unwrap();
    assert!(anna
        .send_sticker(&room_id, &text, "Notiz", None)
        .await
        .is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn sprachnachricht_kommt_mit_dauer_und_verlauf_an() {
    let (anna, bert, room_id) = pair().await;
    let path = temp_dir("sprache").join("aufnahme.ogg");
    std::fs::write(&path, b"OggS Testdaten").unwrap();
    // Lauter Stellen muessen beim Kuerzen erhalten bleiben.
    let mut waveform = vec![10u8; 240];
    waveform[239] = 100;

    anna.send_text(&room_id, "Erzähl mal", &[]).await.unwrap();
    let question = eventually("eigene Nachricht", || async {
        anna.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.body == "Erzähl mal")?
            .event_id
    })
    .await;

    anna.send_voice(&room_id, &path, 4200, &waveform, Some(&question))
        .await
        .expect("Sprachnachricht senden");
    std::fs::remove_file(&path).expect("Aufnahme wird nicht mehr gebraucht");

    let voice = eventually("Sprachnachricht bei Bert", || async {
        bert.messages(&room_id)
            .await
            .ok()?
            .into_iter()
            .find(|m| m.kind == MessageKind::Voice && m.event_id.is_some())
    })
    .await;
    assert_eq!(voice.body, "");
    assert_eq!(voice.reply_to.expect("Antwort").event_id, question);
    let attachment = voice.attachment.expect("Sprachnachricht hat einen Anhang");
    assert_eq!(attachment.name, "Sprachnachricht.ogg");
    assert_eq!(attachment.mime.as_deref(), Some("audio/ogg"));
    assert_eq!(attachment.duration_ms, Some(4200));
    assert_eq!(attachment.waveform.len(), 120);
    assert!(attachment.waveform[0].abs_diff(10) <= 1);
    assert_eq!(attachment.waveform[119], 100);

    let bytes = bert
        .attachment_bytes(&room_id, voice.event_id.as_deref().unwrap(), false)
        .await
        .expect("Aufnahme laden");
    assert_eq!(bytes, b"OggS Testdaten");
}

#[tokio::test(flavor = "multi_thread")]
async fn nicht_vorhandene_datei_wird_abgelehnt() {
    let (anna, _bert, room_id) = pair().await;
    let missing = temp_dir("fehlt").join("gibt-es-nicht.png");

    let result = anna.send_file(&room_id, &missing, None, None, None).await;

    assert!(result.is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn neue_nachricht_loest_einen_hinweis_mit_text_aus() {
    use futures_util::StreamExt;

    let (anna, bert, room_id) = pair().await;
    let mut hints = Box::pin(bert.notifications());

    anna.send_text(&room_id, "Hallo Bert, bist du da?", &[])
        .await
        .expect("Senden");

    let hint = tokio::time::timeout(std::time::Duration::from_secs(60), async {
        loop {
            let hint = hints.next().await.expect("Hinweise enden nicht");
            if hint.room_id == room_id && hint.body.is_some() {
                return hint;
            }
        }
    })
    .await
    .expect("Hinweis kommt an");

    assert_eq!(hint.body.as_deref(), Some("Hallo Bert, bist du da?"));
    assert!(hint.room_name.starts_with("anna"));
    assert!(hint.sender_name.starts_with("anna"));
}

#[tokio::test(flavor = "multi_thread")]
async fn bearbeiten_und_loeschen_kommen_beim_anderen_an() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "Um acht", &[]).await.unwrap();
    let sent = message_with_body(&anna, &room_id, "Um acht").await;
    let event_id = sent.event_id.unwrap();
    let at_bert = message_with_body(&bert, &room_id, "Um acht").await;
    assert!(!at_bert.edited);

    // Fremde Nachrichten lassen sich nicht bearbeiten.
    assert!(bert
        .edit_text(&room_id, &event_id, "Nie", &[])
        .await
        .is_err());

    anna.edit_text(&room_id, &event_id, "Um neun", &[])
        .await
        .unwrap();
    let edited = message_with_body(&bert, &room_id, "Um neun").await;
    assert!(edited.edited);
    assert_eq!(edited.event_id.as_deref(), Some(event_id.as_str()));
    // Die Suche kennt nur noch die neue Fassung.
    eventually("Treffer fuer die neue Fassung", || async {
        let new = bert.search_messages("NEUN").await.ok()?;
        let old = bert.search_messages("acht").await.ok()?;
        (new.len() == 1 && new[0].event_id == event_id && old.is_empty()).then_some(())
    })
    .await;

    anna.delete_message(&room_id, &event_id).await.unwrap();
    eventually("geloescht bei Bert", || async {
        let messages = bert.messages(&room_id).await.ok()?;
        let gone = messages.iter().any(|m| m.kind == MessageKind::Redacted);
        (gone && bert.search_messages("neun").await.ok()?.is_empty()).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn die_suche_findet_verschluesselte_nachrichten_ohne_den_chat_zu_oeffnen() {
    let (anna, bert, room_id) = pair().await;
    for text in [
        "Kuchen fuer Samstag",
        "Salat fuer Sonntag",
        "Kuchen ist fertig",
    ] {
        anna.send_text(&room_id, text, &[]).await.unwrap();
        message_with_body(&anna, &room_id, text).await;
    }
    let hits = eventually("beide Treffer", || async {
        let hits = bert.search_messages("kuchen").await.ok()?;
        (hits.len() == 2).then_some(hits)
    })
    .await;
    assert_eq!(hits[0].body, "Kuchen ist fertig");
    assert_eq!(hits[1].body, "Kuchen fuer Samstag");
    assert!(hits[0].sender.starts_with("@anna") && !hits[0].is_own);
    assert_eq!(hits[0].room_id, room_id);
    assert_eq!(
        bert.search_messages("samstag kuchen").await.unwrap().len(),
        1
    );
    assert!(bert.search_messages("  ").await.unwrap().is_empty());
    assert!(anna.search_messages("salat").await.unwrap()[0].is_own);
}

#[tokio::test(flavor = "multi_thread")]
async fn formatierung_erwaehnung_und_wer_reagiert_hat() {
    let (anna, bert, room_id) = pair().await;
    let (anna_id, bert_id) = (anna.session().user_id, bert.session().user_id);
    let mention = Mention {
        user_id: bert_id.clone(),
        name: "Bert".to_owned(),
    };
    anna.send_text(&room_id, "**Hallo** @Bert", &[mention])
        .await
        .unwrap();
    anna.send_text(&room_id, "ohne alles", &[]).await.unwrap();

    let greeting = eventually("Formatierte Nachricht bei Bert", || async {
        let all = bert.messages(&room_id).await.unwrap();
        let plain = all.iter().find(|m| m.body == "ohne alles")?;
        assert!(plain.formatted.is_none() && !plain.mentions_me);
        all.into_iter().find(|m| m.body == "**Hallo** @Bert")
    })
    .await;
    assert!(greeting.mentions_me);
    let html = greeting.formatted.unwrap();
    assert!(html.starts_with("<strong>Hallo</strong>"), "{html}");
    assert!(html.contains(&bert_id), "{html}");

    let event_id = greeting.event_id.unwrap();
    bert.toggle_reaction(&room_id, &event_id, "👍")
        .await
        .unwrap();
    eventually("Bert steht an der Reaktion", || async {
        let all = anna.messages(&room_id).await.unwrap();
        all.into_iter()
            .flat_map(|m| m.reactions)
            .find(|r| r.senders == [bert_id.clone()] && !r.mine)
    })
    .await;
    // Die eigene Erwaehnung geht niemanden etwas an.
    let own = anna.messages(&room_id).await.unwrap();
    assert!(own.iter().all(|m| !m.mentions_me), "{anna_id}");
}

#[tokio::test(flavor = "multi_thread")]
async fn lesebestaetigung_nur_wenn_gewollt() {
    let (anna, bert, room_id) = pair().await;
    let bert_id = bert.session().user_id;
    let read = |body: &'static str| {
        let (anna, room_id, bert_id) = (&anna, &room_id, &bert_id);
        async move {
            let all = anna.messages(room_id).await.unwrap();
            all.iter()
                .any(|m| m.body == body && m.read_by.contains(bert_id))
        }
    };
    let arrived = |body: &'static str| {
        let (bert, room_id) = (&bert, &room_id);
        eventually("Nachricht bei Bert", move || async move {
            let all = bert.messages(room_id).await.unwrap();
            all.into_iter().find(|m| m.body == body)
        })
    };
    anna.send_text(&room_id, "eins", &[]).await.unwrap();
    arrived("eins").await;
    bert.mark_read(&room_id, true).await.unwrap();
    eventually("Anna sieht, dass Bert gelesen hat", || async {
        read("eins").await.then_some(())
    })
    .await;

    anna.send_text(&room_id, "zwei", &[]).await.unwrap();
    arrived("zwei").await;
    bert.mark_read(&room_id, false).await.unwrap();
    eventually("bei Bert ist nichts mehr ungelesen", || async {
        let rooms = bert.rooms().await;
        rooms.into_iter().find(|r| r.id == room_id && r.unread == 0)
    })
    .await;
    tokio::time::sleep(std::time::Duration::from_secs(2)).await;
    assert!(!read("zwei").await, "Bert wollte das nicht verraten");
}

#[tokio::test(flavor = "multi_thread")]
async fn anheften_und_loesen() {
    let (anna, bert, room_id) = pair().await;
    anna.send_text(&room_id, "Treffpunkt: Rathaus", &[])
        .await
        .unwrap();
    let event_id = eventually("Nachricht gesendet", || async {
        let all = anna.messages(&room_id).await.unwrap();
        all.into_iter()
            .find(|m| m.body == "Treffpunkt: Rathaus")?
            .event_id
    })
    .await;
    let pinned = |account: &'static str, wanted: usize| {
        let who = if account == "anna" { &anna } else { &bert };
        let room_id = &room_id;
        eventually("angeheftete Nachrichten", move || async move {
            let rooms = who.rooms().await;
            rooms
                .into_iter()
                .find(|r| r.id == *room_id && r.pinned.len() == wanted)
        })
    };
    anna.set_pinned(&room_id, &event_id, true).await.unwrap();
    let room = pinned("bert", 1).await;
    assert_eq!(room.pinned, std::slice::from_ref(&event_id));
    let shown = eventually("angeheftete Nachricht lesbar", || async {
        let all = bert.pinned_messages(&room_id).await.unwrap();
        (all.len() == 1 && all[0].kind == MessageKind::Text).then_some(all)
    })
    .await;
    assert_eq!(shown[0].body, "Treffpunkt: Rathaus");

    pinned("anna", 1).await;
    anna.set_pinned(&room_id, &event_id, false).await.unwrap();
    pinned("bert", 0).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn schreibt_gerade() {
    use futures_util::StreamExt;
    let (anna, bert, room_id) = pair().await;
    let mut typing = Box::pin(anna.typing(&room_id).unwrap());
    // Der Server meldet nur, wer gerade schreibt. Faellt das zwischen zwei
    // Abgleiche, sagt es die App wie hier beim Weiterschreiben noch einmal.
    let wait = std::time::Duration::from_secs(5);
    let mut users = None;
    for _ in 0..4 {
        bert.set_typing(&room_id, true).await.unwrap();
        if let Ok(seen) = tokio::time::timeout(wait, typing.next()).await {
            users = seen;
            break;
        }
    }
    assert_eq!(users.unwrap(), [bert.session().user_id]);
    // Auch das Ende verliert Conduit mitunter, Synapse nicht. Dann beginnt und
    // endet es wie bei jemandem, der noch einmal ansetzt.
    for _ in 0..4 {
        bert.set_typing(&room_id, false).await.unwrap();
        while let Ok(seen) = tokio::time::timeout(wait, typing.next()).await {
            if seen.unwrap().is_empty() {
                return;
            }
        }
        bert.set_typing(&room_id, true).await.unwrap();
    }
    panic!("Das Ende kam nicht an");
}
