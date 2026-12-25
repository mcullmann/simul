//! Entfernt aus Videos, was Handys dazuschreiben: Aufnahmeort, Geraet und Zeit.
//! Bild und Ton bleiben unveraendert, die Drehung auch.
//!
//! MP4 und QuickTime bestehen aus verschachtelten Kaesten mit Laenge und Namen.
//! Die Kaesten mit solchen Angaben werden mit Nullen gefuellt und heissen dann
//! `free`, also Platzhalter. So verschiebt sich nichts, und keine Laenge muss
//! neu berechnet werden.

/// Ob die Datei aus solchen Kaesten besteht. Andere Formate schreiben den
/// Aufnahmeort nicht hinein.
pub(super) fn has_boxes(bytes: &[u8]) -> bool {
    matches!(
        bytes.get(4..8),
        Some(b"ftyp" | b"moov" | b"mdat" | b"wide" | b"free" | b"skip")
    )
}

/// Leert die Angaben in `bytes`. `None`: Die Datei ist beschaedigt, dann ist
/// auch nicht sicher, dass alles gefunden wurde.
pub(super) fn clean(bytes: &mut [u8]) -> Option<()> {
    let mut at = 0;
    while at < bytes.len() {
        let rest = &mut bytes[at..];
        if rest.len() < 8 {
            // QuickTime schliesst eine Liste mit vier Nullen ab.
            return rest.iter().all(|b| *b == 0).then_some(());
        }
        let short = u32::from_be_bytes(rest[..4].try_into().ok()?);
        let (head, length) = match short {
            // Der Kasten reicht bis zum Ende.
            0 => (8, rest.len()),
            1 => {
                let long = u64::from_be_bytes(rest.get(8..16)?.try_into().ok()?);
                (16, usize::try_from(long).ok()?)
            }
            _ => (8, usize::try_from(short).ok()?),
        };
        let name: [u8; 4] = rest[4..8].try_into().ok()?;
        let body = rest.get_mut(head..length)?;
        match &name {
            b"udta" | b"meta" | b"uuid" => {
                body.fill(0);
                rest[4..8].copy_from_slice(b"free");
            }
            b"moov" | b"trak" | b"mdia" | b"minf" | b"moof" | b"traf" => clean(body)?,
            // Entstanden und geaendert am, in Kopf, Spur und Medium.
            b"mvhd" | b"tkhd" | b"mdhd" => {
                let dates = if *body.first()? == 1 { 16 } else { 8 };
                body.get_mut(4..4 + dates)?.fill(0);
            }
            _ => {}
        }
        at += length;
    }
    Some(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn boxed(name: &[u8; 4], body: &[u8]) -> Vec<u8> {
        let length = u32::try_from(body.len() + 8).unwrap();
        [&length.to_be_bytes()[..], name, body].concat()
    }

    fn has(bytes: &[u8], part: &[u8]) -> bool {
        bytes.windows(part.len()).any(|w| w == part)
    }

    fn film() -> Vec<u8> {
        let place = boxed(b"udta", &boxed(b"\xa9xyz", b"+52.5200+013.4050/"));
        let header = boxed(b"mvhd", b"\0\0\0\0CREACHNGrest");
        let track = [
            boxed(b"tkhd", b"\0\0\0\0CREACHNGturn"),
            boxed(b"meta", b"iPhone"),
        ]
        .concat();
        [
            boxed(b"ftyp", b"isom"),
            boxed(b"mdat", b"udta bleibt im Bild"),
            boxed(b"moov", &[header, boxed(b"trak", &track), place].concat()),
            boxed(b"uuid", b"XMP"),
        ]
        .concat()
    }

    #[test]
    fn ort_geraet_und_zeit_verschwinden() {
        let mut bytes = film();
        let before = bytes.len();
        assert!(has_boxes(&bytes));
        clean(&mut bytes).unwrap();
        for gone in [&b"+52.52"[..], b"iPhone", b"XMP", b"CREA", b"CHNG"] {
            assert!(!has(&bytes, gone), "{}", String::from_utf8_lossy(gone));
        }
        for kept in [&b"udta bleibt im Bild"[..], b"rest", b"turn"] {
            assert!(has(&bytes, kept), "{}", String::from_utf8_lossy(kept));
        }
        assert_eq!(bytes.len(), before);
    }

    #[test]
    fn beschaedigtes_faellt_auf() {
        let mut cut = film();
        cut.truncate(cut.len() - 5);
        assert!(clean(&mut cut).is_none());
        assert!(clean(&mut [0, 0, 0, 3, b'm', b'o', b'o', b'v']).is_none());
    }

    #[test]
    fn andere_formate_gehen_nicht_hinein() {
        assert!(!has_boxes(b"\x1a\x45\xdf\xa3webm-daten"));
        assert!(!has_boxes(b""));
    }
}
