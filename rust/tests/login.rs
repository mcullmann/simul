//! Integrationstests gegen den lokalen Wegwerf-Testserver (Conduit).
//! Niemals gegen echte Konten: Die Adresse muss auf localhost zeigen.

#![recursion_limit = "256"]

mod common;

use common::{homeserver, register_test_user, temp_dir, unique};
use rust_lib_messenger::core::{Account, CoreError, Session};

async fn login(homeserver: &str, username: &str, password: &str) -> Result<Session, CoreError> {
    let dir = temp_dir("login");
    Account::login(homeserver, username, password, &dir, "nur-ein-testwert")
        .await
        .map(|(account, _)| account.session())
}

#[tokio::test]
async fn login_mit_richtigem_passwort_liefert_sitzung() {
    let username = unique("anna");
    let password = unique("pw-");
    register_test_user(&username, &password).await;

    let session = login(&homeserver(), &username, &password)
        .await
        .expect("Anmeldung sollte gelingen");

    assert_eq!(session.user_id, format!("@{username}:matrix.test"));
    assert!(!session.device_id.is_empty());
    assert_eq!(session.homeserver.trim_end_matches('/'), homeserver());
}

#[tokio::test]
async fn login_mit_falschem_passwort_wird_abgelehnt() {
    let username = unique("bert");
    let password = unique("pw-");
    register_test_user(&username, &password).await;

    let result = login(&homeserver(), &username, "falsch").await;

    assert!(
        matches!(result, Err(CoreError::InvalidCredentials)),
        "{result:?}"
    );
}

#[tokio::test]
async fn login_an_unerreichbarem_server_meldet_das() {
    let result = login("http://127.0.0.1:1", "niemand", "egal").await;

    assert!(
        matches!(result, Err(CoreError::HomeserverUnreachable)),
        "{result:?}"
    );
}

#[tokio::test]
async fn login_mit_kaputter_adresse_meldet_das() {
    let result = login("das ist keine adresse", "niemand", "egal").await;

    assert!(
        matches!(result, Err(CoreError::InvalidHomeserver)),
        "{result:?}"
    );
}
