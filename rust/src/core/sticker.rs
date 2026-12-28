//! Sticker: kleine Bilder ohne Sprechblase, als eigenes Matrix-Ereignis.

use std::{io::Cursor, path::Path};

use matrix_sdk::{
    ruma::{
        events::{
            room::{ImageInfo, MediaSource},
            sticker::{StickerEventContent, StickerMediaSource},
        },
        UInt,
    },
    Room,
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
        let timeline = self.timeline(chat).await?;
        let (source, info) = self.upload_image(timeline.room(), path, image_size).await?;
        let source = match source {
            MediaSource::Encrypted(file) => StickerMediaSource::Encrypted(file),
            MediaSource::Plain(uri) => StickerMediaSource::Plain(uri),
        };
        timeline
            .send(StickerEventContent::with_source(body.to_owned(), info, source).into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Laedt das Bild unter `path` hoch, fuer verschluesselte Raeume
    /// verschluesselt.
    pub(super) async fn upload_image(
        &self,
        room: &Room,
        path: &Path,
        image_size: Option<(u32, u32)>,
    ) -> Result<(MediaSource, ImageInfo), CoreError> {
        let bytes = tokio::fs::read(path)
            .await
            .map_err(|_| CoreError::FileNotReadable)?;
        let mime = mime_guess::from_path(path).first_or_octet_stream();
        if mime.type_() != mime_guess::mime::IMAGE {
            return Err(CoreError::FileNotReadable);
        }
        let mut info = ImageInfo::new();
        info.mimetype = Some(mime.to_string());
        info.size = UInt::new(bytes.len() as u64);
        info.width = image_size.map(|(w, _)| UInt::from(w));
        info.height = image_size.map(|(_, h)| UInt::from(h));

        Ok((self.upload(room, &mime, bytes).await?, info))
    }

    /// Laedt Daten hoch, fuer verschluesselte Raeume verschluesselt.
    pub(super) async fn upload(
        &self,
        room: &Room,
        mime: &mime_guess::Mime,
        bytes: Vec<u8>,
    ) -> Result<MediaSource, CoreError> {
        let state = room
            .latest_encryption_state()
            .await
            .map_err(CoreError::other)?;
        if state.is_encrypted() {
            let file = self
                .client
                .upload_encrypted_file(&mut Cursor::new(bytes))
                .await
                .map_err(CoreError::other)?;
            Ok(MediaSource::Encrypted(Box::new(file)))
        } else {
            let upload = self
                .client
                .media()
                .upload(mime, bytes, None)
                .await
                .map_err(CoreError::other)?;
            Ok(MediaSource::Plain(upload.content_uri))
        }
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
