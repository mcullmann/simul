//! Zeichen an jemanden, der gerade nicht verbunden ist.

#![recursion_limit = "256"]

mod common;

use common::*;
use rust_lib_messenger::core::Account;

const AREA: &str = "support";

fn mxid(name: &str) -> String {
    format!("@{name}:matrix.test")
}

async fn received(account: &Account) -> Vec<String> {
    let signals = account.signals(AREA).await.unwrap();
    signals.into_iter().map(|s| s.data).collect()
}

#[tokio::test(flavor = "multi_thread")]
async fn zeichen_warten_auf_den_naechsten_start() {
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, bert_session, bert_name, bert_dir) = new_account("bert").await;
    for (from, to) in [(&anna, &bert_name), (&bert, &anna_name)] {
        eventually("Geraet bekannt", || async {
            from.send_signal(AREA, &mxid(to), "near", r#"{"n":0}"#)
                .await
                .ok()
        })
        .await;
    }
    eventually("erstes Zeichen", || async {
        (!received(&bert).await.is_empty() && !received(&anna).await.is_empty()).then_some(())
    })
    .await;

    let mut bert = Some(bert);
    for n in 1..=4 {
        let away = bert.take().unwrap();
        away.stop().await;
        drop(away);
        let data = format!(r#"{{"n":{n}}}"#);
        anna.send_signal(AREA, &mxid(&bert_name), "near", &data)
            .await
            .unwrap();
        let back = Account::restore(&bert_session, &bert_dir, PASSPHRASE)
            .await
            .unwrap();
        back.start_sync();
        eventually(&format!("Zeichen {n} nach dem Start"), || async {
            received(&back).await.contains(&data).then_some(())
        })
        .await;
        bert = Some(back);
    }
}
