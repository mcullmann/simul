//! Austausch zwischen den eigenen Geraeten, direkt von Geraet zu Geraet ueber
//! den Homeserver und Ende-zu-Ende verschluesselt. Bisher: Zwischenablage.
//!
//! Gesendet und angenommen wird nur zwischen Geraeten desselben Kontos, die
//! beide mit dem Sicherheitsschluessel bestaetigt sind. Sonst koennte ein
//! Homeserver ein Geraet unterschieben und mitlesen.

use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};

use futures_util::{Stream, StreamExt};
use matrix_sdk::{
    deserialized_responses::EncryptionInfo,
    encryption::identities::Device,
    ruma::{
        events::{AnyToDeviceEventContent, ToDeviceEventType},
        serde::Raw,
        MilliSecondsSinceUnixEpoch, TransactionId,
    },
    Client,
};
use matrix_sdk_base::crypto::CollectStrategy;
use serde::{Deserialize, Serialize};
use tokio::{sync::broadcast, task::JoinHandle};

use super::{Account, ClipboardItem, CoreError};

const CLIPBOARD_EVENT: &str = "app.simul.clipboard";
/// Bestaetigung des Empfaengers, damit der Absender weiss, wo es ankam.
const RECEIPT_EVENT: &str = "app.simul.clipboard.received";
/// Ein Ereignis darf auf dem Server 64 KB gross sein, verschluesselt und als
/// Base64 bleibt davon gut die Haelfte.
const MAX_TEXT: usize = 32 * 1024;
/// So lange wartet der Absender auf Bestaetigungen.
const RECEIPT_WAIT: Duration = Duration::from_secs(5);
/// Aelteres verwirft der Empfaenger: Der Server hebt Nachrichten an ein
/// ausgeschaltetes Geraet auf, und die Zwischenablage von gestern soll die
/// von heute nicht ersetzen. Grosszuegig wegen ungenauer Uhren.
const MAX_AGE_MS: u64 = 10 * 60 * 1000;

#[derive(Serialize, Deserialize)]
struct ClipboardContent {
    id: String,
    text: String,
    sent_ms: u64,
}

#[derive(Serialize, Deserialize)]
struct ReceiptContent {
    id: String,
}

/// Was von eigenen Geraeten eintrifft.
pub(super) struct DeviceInbox {
    /// Ob dieses Geraet eine fremde Zwischenablage annimmt. Anfangs nicht.
    accepts: Arc<AtomicBool>,
    items: broadcast::Sender<ClipboardItem>,
    /// Bestaetigungen als (Kennung der Sendung, Name des Geraets).
    receipts: broadcast::Sender<(String, String)>,
    listener: JoinHandle<()>,
}

impl DeviceInbox {
    pub(super) fn start(client: &Client) -> Self {
        let (items, _) = broadcast::channel(8);
        let (receipts, _) = broadcast::channel(32);
        let accepts = Arc::new(AtomicBool::new(false));
        let messages = client.subscribe_to_custom_to_device_messages(vec![
            ToDeviceEventType::from(CLIPBOARD_EVENT),
            ToDeviceEventType::from(RECEIPT_EVENT),
        ]);
        let listener = {
            let client = client.clone();
            let items = items.clone();
            let receipts = receipts.clone();
            let accepts = accepts.clone();
            tokio::spawn(async move {
                let mut messages = Box::pin(messages);
                while let Some(message) = messages.next().await {
                    let Some(info) = &message.encryption_info else {
                        continue;
                    };
                    let Some(device) = trusted_sender(&client, info).await else {
                        continue;
                    };
                    let kind = message.raw.get_field::<String>("type").ok().flatten();
                    match kind.as_deref() {
                        // Ist die Funktion hier aus, gibt es auch keine
                        // Bestaetigung.
                        Some(CLIPBOARD_EVENT) if accepts.load(Ordering::Relaxed) => {
                            let Ok(Some(content)) =
                                message.raw.get_field::<ClipboardContent>("content")
                            else {
                                continue;
                            };
                            if !is_fresh(content.sent_ms, now_ms()) || content.text.len() > MAX_TEXT
                            {
                                continue;
                            }
                            let item = ClipboardItem {
                                device_name: device_name(&device),
                                text: content.text,
                            };
                            if items.send(item).is_ok() {
                                let receipt = ReceiptContent { id: content.id };
                                let _ = send(&client, vec![&device], RECEIPT_EVENT, &receipt).await;
                            }
                        }
                        Some(RECEIPT_EVENT) => {
                            if let Ok(Some(content)) =
                                message.raw.get_field::<ReceiptContent>("content")
                            {
                                let _ = receipts.send((content.id, device_name(&device)));
                            }
                        }
                        _ => {}
                    }
                }
            })
        };
        Self {
            accepts,
            items,
            receipts,
            listener,
        }
    }

    pub(super) fn stop(&self) {
        self.listener.abort();
    }
}

impl Account {
    /// Schickt Text an die anderen eigenen Geraete und liefert die Namen
    /// derer, die ihn uebernommen haben. Leer heisst: Kein Geraet hat sich
    /// innerhalb weniger Sekunden gemeldet.
    pub async fn share_clipboard(&self, text: &str) -> Result<Vec<String>, CoreError> {
        if text.is_empty() {
            return Err(CoreError::ClipboardEmpty);
        }
        if text.len() > MAX_TEXT {
            return Err(CoreError::ClipboardTooLarge);
        }
        let devices = self.trusted_devices().await?;
        if devices.is_empty() {
            return Err(CoreError::NoOtherDevice);
        }
        let id = TransactionId::new().to_string();
        // Vor dem Senden zuhoeren, sonst geht eine schnelle Antwort verloren.
        let mut receipts = self.devices.receipts.subscribe();
        let content = ClipboardContent {
            id: id.clone(),
            text: text.to_owned(),
            sent_ms: now_ms(),
        };
        let failed = send(
            &self.client,
            devices.iter().collect(),
            CLIPBOARD_EVENT,
            &content,
        )
        .await?;
        let expected = devices.len().saturating_sub(failed);

        let mut reached = Vec::new();
        let _ = tokio::time::timeout(RECEIPT_WAIT, async {
            while reached.len() < expected {
                match receipts.recv().await {
                    Ok((receipt, name)) if receipt == id => reached.push(name),
                    Ok(_) | Err(broadcast::error::RecvError::Lagged(_)) => {}
                    Err(broadcast::error::RecvError::Closed) => break,
                }
            }
        })
        .await;
        Ok(reached)
    }

    /// Schaltet ein oder aus, ob dieses Geraet die Zwischenablage anderer
    /// eigener Geraete annimmt.
    pub fn accept_clipboard(&self, accept: bool) {
        self.devices.accepts.store(accept, Ordering::Relaxed);
    }

    /// Was andere eigene Geraete ab jetzt schicken, solange es angenommen wird.
    pub fn clipboard_items(&self) -> impl Stream<Item = ClipboardItem> + use<> {
        use broadcast::error::RecvError;
        let receiver = self.devices.items.subscribe();
        futures_util::stream::unfold(receiver, |mut receiver| async move {
            loop {
                match receiver.recv().await {
                    Ok(item) => return Some((item, receiver)),
                    Err(RecvError::Lagged(_)) => continue,
                    Err(RecvError::Closed) => return None,
                }
            }
        })
    }

    /// Die anderen bestaetigten Geraete dieses Kontos.
    async fn trusted_devices(&self) -> Result<Vec<Device>, CoreError> {
        let encryption = self.client.encryption();
        let own = encryption
            .get_own_device()
            .await
            .map_err(CoreError::other)?
            .ok_or(CoreError::InvalidSession)?;
        if !own.is_verified_with_cross_signing() {
            return Err(CoreError::DeviceNotVerified);
        }
        let devices = encryption
            .get_user_devices(own.user_id())
            .await
            .map_err(CoreError::other)?;
        Ok(devices
            .devices()
            .filter(|d| d.device_id() != own.device_id() && d.is_verified_with_cross_signing())
            .collect())
    }
}

/// Das Geraet hinter einer Nachricht, wenn es ein anderes eigenes und
/// bestaetigtes ist.
async fn trusted_sender(client: &Client, info: &EncryptionInfo) -> Option<Device> {
    let own_user = client.user_id()?;
    let device_id = info.sender_device.as_deref()?;
    if info.sender != own_user || Some(device_id) == client.device_id() {
        return None;
    }
    let device = client
        .encryption()
        .get_device(own_user, device_id)
        .await
        .ok()??;
    // Die Geraete-ID behauptet der Absender. Belegt ist nur der Schluessel,
    // mit dem er verschluesselt hat.
    let matrix_sdk::deserialized_responses::AlgorithmInfo::OlmV1Curve25519AesSha2 {
        curve25519_public_key_base64: key,
    } = &info.algorithm_info
    else {
        return None;
    };
    let same_key = device.curve25519_key()?.to_base64() == *key;
    (same_key && device.is_verified_with_cross_signing()).then_some(device)
}

fn device_name(device: &Device) -> String {
    match device.display_name().map(str::trim) {
        Some(name) if !name.is_empty() => name.to_owned(),
        _ => device.device_id().to_string(),
    }
}

/// Liefert, an wie viele Geraete das Senden scheiterte.
async fn send(
    client: &Client,
    devices: Vec<&Device>,
    event_type: &str,
    content: &impl Serialize,
) -> Result<usize, CoreError> {
    let content: Raw<AnyToDeviceEventContent> = Raw::new(content)
        .map_err(CoreError::other)?
        .cast_unchecked();
    client
        .encryption()
        .encrypt_and_send_raw_to_device(
            devices,
            event_type,
            content,
            CollectStrategy::IdentityBasedStrategy,
        )
        .await
        .map(|failed| failed.len())
        .map_err(CoreError::other)
}

fn now_ms() -> u64 {
    MilliSecondsSinceUnixEpoch::now().get().into()
}

fn is_fresh(sent_ms: u64, now_ms: u64) -> bool {
    now_ms.abs_diff(sent_ms) <= MAX_AGE_MS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn altes_wird_verworfen() {
        let now = 1_797_750_000_000;
        assert!(is_fresh(now, now));
        assert!(is_fresh(now - 60_000, now));
        // Die Uhr des Absenders darf etwas vorgehen.
        assert!(is_fresh(now + 60_000, now));
        assert!(!is_fresh(now - 24 * 60 * 60 * 1000, now));
    }
}
