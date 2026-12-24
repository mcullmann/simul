//! Sticker: kleine Bilder ohne Sprechblase, als eigenes Matrix-Ereignis.

use std::{io::Cursor, path::Path};

use matrix_sdk::ruma::{
    events::{
        room::{ImageInfo, MediaSource},
        sticker::{StickerEventContent, StickerMediaSource},
    },
    UInt,
};

use super::{Account, Attachment, CoreError};

impl Account {
    /// Sendet das Bild unter `path` als Sticker. `body` beschreibt es fuer alle,
    /// die es nicht sehen koennen. Danach wird die Datei nicht mehr gebraucht.
    pub async fn send_sticker(
        &self,
        chat: &str,
        path: &Path,
        body: &str,
        image_size: Option<(u32, u32)>,
    ) -> Result<(), CoreError> {
        let bytes = tokio::fs::read(path)
            .await
            .map_err(|_| CoreError::FileNotReadable)?;
        let mime = mime_guess::from_path(path).first_or_octet_stream();
        if mime.type_() != mime_guess::mime::IMAGE {
            return Err(CoreError::FileNotReadable);
        }
        let timeline = self.timeline(chat).await?;
        let mut info = ImageInfo::new();
        info.mimetype = Some(mime.to_string());
        info.size = UInt::new(bytes.len() as u64);
        info.width = image_size.map(|(w, _)| UInt::from(w));
        info.height = image_size.map(|(_, h)| UInt::from(h));

        let state = timeline
            .room()
            .latest_encryption_state()
            .await
            .map_err(CoreError::other)?;
        let source = if state.is_encrypted() {
            let file = self
                .client
                .upload_encrypted_file(&mut Cursor::new(bytes))
                .await
                .map_err(CoreError::other)?;
            StickerMediaSource::Encrypted(Box::new(file))
        } else {
            let upload = self
                .client
                .media()
                .upload(&mime, bytes, None)
                .await
                .map_err(CoreError::other)?;
            StickerMediaSource::Plain(upload.content_uri)
        };
        timeline
            .send(StickerEventContent::with_source(body.to_owned(), info, source).into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}

/// Beschreibung fuer die Oberflaeche. Der Text des Stickers ist sein Name.
pub(super) fn attachment(content: &StickerEventContent) -> Attachment {
    let small = |value: Option<UInt>| value.and_then(|v| u32::try_from(u64::from(v)).ok());
    Attachment {
        name: content.body.clone(),
        mime: content.info.mimetype.clone(),
        size: content.info.size.map(u64::from),
        width: small(content.info.width),
        height: small(content.info.height),
        duration_ms: None,
        waveform: Vec::new(),
    }
}

pub(super) fn source(content: &StickerEventContent) -> MediaSource {
    content.source.clone().into()
}
