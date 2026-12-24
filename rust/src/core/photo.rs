//! Entfernt aus Fotos, was niemand mitschicken will: Aufnahmeort, Geraet, Zeit
//! und Vorschaubilder. Die Bildpunkte bleiben unveraendert.
//!
//! Erhalten bleiben nur die Drehung, denn ohne sie laegen Handyfotos auf der
//! Seite, und das Farbprofil.

/// Das bereinigte Bild samt MIME-Typ. `None`: kein lesbares JPEG, PNG oder WebP.
pub(super) fn cleaned(bytes: &[u8]) -> Option<(&'static str, Vec<u8>)> {
    if bytes.starts_with(&[0xFF, 0xD8, 0xFF]) {
        jpeg(bytes).map(|b| ("image/jpeg", b))
    } else if bytes.starts_with(PNG) {
        png(bytes).map(|b| ("image/png", b))
    } else if bytes.len() > 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        webp(bytes).map(|b| ("image/webp", b))
    } else {
        None
    }
}

const PNG: &[u8] = b"\x89PNG\r\n\x1a\n";
const EXIF: &[u8] = b"Exif\0\0";

fn jpeg(bytes: &[u8]) -> Option<Vec<u8>> {
    let mut out = vec![0xFF, 0xD8];
    let mut at = 2;
    loop {
        // Vor einer Marke duerfen beliebig viele 0xFF stehen.
        if *bytes.get(at)? != 0xFF {
            return None;
        }
        while *bytes.get(at)? == 0xFF {
            at += 1;
        }
        let marker = bytes[at];
        at += 1;
        let length = usize::from(u16::from_be_bytes([*bytes.get(at)?, *bytes.get(at + 1)?]));
        let segment = bytes.get(at..at + length)?;
        let body = segment.get(2..)?;
        // Ab hier folgen die Bildpunkte.
        if marker == 0xDA {
            out.extend([0xFF, marker]);
            out.extend(scans(&bytes[at..])?);
            return Some(out);
        }
        let keep = match marker {
            0xE1 => {
                if let Some(turn) = body.strip_prefix(EXIF).and_then(orientation) {
                    out.extend(orientation_segment(turn));
                }
                false
            }
            0xE2 => body.starts_with(b"ICC_PROFILE\0"),
            // Farbangaben von Adobe: Ohne sie stimmen die Farben nicht.
            0xEE => body.starts_with(b"Adobe"),
            0xE0 => body.starts_with(b"JFIF\0"),
            0xE3..=0xEF | 0xFE => false,
            _ => true,
        };
        if keep {
            out.extend([0xFF, marker]);
            out.extend(segment);
        }
        at += length;
    }
}

/// Alles bis zum Ende des Bildes. Manche Handys haengen dahinter ein zweites
/// Bild oder ein Video an.
fn scans(bytes: &[u8]) -> Option<&[u8]> {
    let mut at = 0;
    while at + 1 < bytes.len() {
        if bytes[at] == 0xFF && bytes[at + 1] == 0xD9 {
            return Some(&bytes[..at + 2]);
        }
        at += 1;
    }
    // Am Ende abgeschnitten, aber noch anzeigbar.
    Some(bytes)
}

/// Die Drehung aus einem TIFF-Block, wie ihn EXIF benutzt.
fn orientation(tiff: &[u8]) -> Option<u8> {
    let little = match tiff.get(..2)? {
        b"II" => true,
        b"MM" => false,
        _ => return None,
    };
    let short = |at: usize| {
        let b = tiff.get(at..at.checked_add(2)?)?;
        let b = [b[0], b[1]];
        Some(if little {
            u16::from_le_bytes(b)
        } else {
            u16::from_be_bytes(b)
        })
    };
    let long = |at: usize| {
        let (a, b) = (short(at)?, short(at + 2)?);
        let (high, low) = if little { (b, a) } else { (a, b) };
        Some(usize::from(high) << 16 | usize::from(low))
    };
    let start = long(4)?;
    (0..usize::from(short(start)?))
        .map(|i| start + 2 + i * 12)
        .find(|at| short(*at) == Some(0x0112))
        .and_then(|at| short(at + 8))
        .and_then(|turn| u8::try_from(turn).ok())
        .filter(|turn| (2..=8).contains(turn))
}

/// Ein EXIF-Block, der nur die Drehung nennt.
fn orientation_segment(turn: u8) -> Vec<u8> {
    let mut out = vec![0xFF, 0xE1, 0, 34];
    out.extend(EXIF);
    out.extend(b"MM\0\x2A\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0");
    out.extend([turn, 0, 0, 0, 0, 0, 0]);
    out
}

fn png(bytes: &[u8]) -> Option<Vec<u8>> {
    let mut out = PNG.to_vec();
    let mut at = PNG.len();
    loop {
        let length = u32::from_be_bytes(bytes.get(at..at + 4)?.try_into().ok()?) as usize;
        let end = at.checked_add(length)?.checked_add(12)?;
        let chunk = bytes.get(at..end)?;
        let kind = &chunk[4..8];
        if !matches!(kind, b"eXIf" | b"tEXt" | b"zTXt" | b"iTXt" | b"tIME") {
            out.extend(chunk);
        }
        if kind == b"IEND" {
            return Some(out);
        }
        at = end;
    }
}

fn webp(bytes: &[u8]) -> Option<Vec<u8>> {
    let mut out = bytes[..12].to_vec();
    let mut at = 12;
    while at + 8 <= bytes.len() {
        let length = u32::from_le_bytes(bytes[at + 4..at + 8].try_into().ok()?) as usize;
        let end = at.checked_add(8)?.checked_add(length)?;
        // Ungerade Laengen sind mit einem Byte aufgefuellt.
        let padded = (end + length % 2).min(bytes.len());
        let mut chunk = bytes.get(at..end.max(padded))?.to_vec();
        let kind = &bytes[at..at + 4];
        if kind == b"VP8X" {
            // Die Kennzeichen fuer EXIF und XMP loeschen.
            *chunk.get_mut(8)? &= !0b0000_1100;
        }
        if kind != b"EXIF" && kind != b"XMP " {
            out.extend(chunk);
        }
        at = padded;
    }
    let size = u32::try_from(out.len() - 8).ok()?;
    out[4..8].copy_from_slice(&size.to_le_bytes());
    (out.len() > 12).then_some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn segment(marker: u8, body: &[u8]) -> Vec<u8> {
        let mut out = vec![0xFF, marker];
        out.extend((body.len() as u16 + 2).to_be_bytes());
        out.extend(body);
        out
    }

    fn exif(turn: u8, little: bool) -> Vec<u8> {
        let mut body = EXIF.to_vec();
        if little {
            body.extend(b"II\x2A\0\x08\0\0\0\x02\0");
            // Erst ein anderer Eintrag, dann die Drehung.
            body.extend(b"\x0F\x01\x02\0\x04\0\0\0Test");
            body.extend(b"\x12\x01\x03\0\x01\0\0\0");
            body.extend([turn, 0, 0, 0]);
        } else {
            body.extend(b"MM\0\x2A\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0");
            body.extend([turn, 0, 0]);
        }
        body.extend(b"GPS 52.5 13.4");
        body
    }

    fn photo(parts: &[Vec<u8>]) -> Vec<u8> {
        let mut out = vec![0xFF, 0xD8];
        out.extend(parts.concat());
        out.extend(segment(0xDA, &[1, 2]));
        out.extend([9, 0xFF, 0, 9, 0xFF, 0xD9]);
        out
    }

    fn contains(bytes: &[u8], part: &[u8]) -> bool {
        bytes.windows(part.len()).any(|w| w == part)
    }

    #[test]
    fn jpeg_verliert_ort_und_behaelt_drehung() {
        for little in [true, false] {
            let mut bytes = photo(&[
                segment(0xE0, b"JFIF\0x"),
                segment(0xE1, &exif(6, little)),
                segment(0xE1, b"http://ns.adobe.com/xap/1.0/\0Ort"),
                segment(0xE2, b"ICC_PROFILE\0farbe"),
                segment(0xE2, b"MPF\0"),
                segment(0xFE, b"Kommentar"),
                segment(0xDB, b"tabelle"),
            ]);
            bytes.extend(b"angehaengtes Video");
            let (mime, clean) = cleaned(&bytes).unwrap();
            assert_eq!(mime, "image/jpeg");
            for gone in [&b"GPS"[..], b"Ort", b"MPF", b"Kommentar", b"Video"] {
                assert!(!contains(&clean, gone));
            }
            for kept in [&b"ICC_PROFILE"[..], b"tabelle", b"JFIF"] {
                assert!(contains(&clean, kept));
            }
            // Was uebrig ist, liest sich wieder als dieselbe Drehung.
            let at = clean.windows(6).position(|w| w == EXIF).unwrap();
            assert_eq!(orientation(&clean[at + 6..]), Some(6));
            assert_eq!(cleaned(&clean).unwrap().1, clean);
        }
    }

    #[test]
    fn png_und_webp_verlieren_ihre_angaben() {
        let chunk = |kind: &[u8], body: &[u8]| {
            let mut out = (body.len() as u32).to_be_bytes().to_vec();
            out.extend(kind);
            out.extend(body);
            out.extend([0; 4]);
            out
        };
        let mut bytes = PNG.to_vec();
        bytes.extend(chunk(b"IHDR", b"kopf"));
        bytes.extend(chunk(b"eXIf", b"GPS"));
        bytes.extend(chunk(b"IDAT", b"bild"));
        bytes.extend(chunk(b"IEND", b""));
        let clean = cleaned(&bytes).unwrap().1;
        assert!(!contains(&clean, b"GPS") && contains(&clean, b"bild"));

        let chunk = |kind: &[u8], body: &[u8]| {
            let mut out = kind.to_vec();
            out.extend((body.len() as u32).to_le_bytes());
            out.extend(body);
            out.resize(out.len() + body.len() % 2, 0);
            out
        };
        let mut bytes = b"RIFF\0\0\0\0WEBP".to_vec();
        bytes.extend(chunk(b"VP8X", &[0b0001_1100, 0, 0, 0]));
        bytes.extend(chunk(b"VP8 ", b"bil"));
        bytes.extend(chunk(b"EXIF", b"GPS"));
        let clean = cleaned(&bytes).unwrap().1;
        assert!(!contains(&clean, b"GPS") && contains(&clean, b"bil"));
        assert_eq!(clean[20], 0b0001_0000);
        assert_eq!(clean[4..8], (clean.len() as u32 - 8).to_le_bytes());
    }

    #[test]
    fn kaputtes_geht_nicht_durch() {
        let good = photo(&[segment(0xE1, &exif(3, true))]);
        for end in 3..20 {
            assert!(cleaned(&good[..end]).is_none());
        }
        assert!(cleaned(b"GIF89a").is_none());
        assert!(cleaned(&[]).is_none());
        assert!(cleaned(PNG).is_none());
    }
}
