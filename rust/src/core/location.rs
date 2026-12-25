//! Standorte im Chat, als `m.location` mit einer `geo:`-Adresse. Das verstehen
//! auch andere Clients. In verschluesselten Chats kennt der Server den Ort nicht.

use matrix_sdk::ruma::{
    events::{
        location::AssetType,
        room::message::{LocationMessageEventContent, MessageType, RoomMessageEventContent},
    },
    MilliSecondsSinceUnixEpoch,
};

use super::{Account, CoreError};

const MAX_NAME: usize = 120;
const MICRO: f64 = 1_000_000.0;

/// Ein Ort auf der Erde. Die Koordinaten stehen in Millionstel Grad, das ist
/// auf etwa zehn Zentimeter genau.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Location {
    pub lat_micro: i32,
    pub lon_micro: i32,
    /// Umkreis in Metern, in dem der Ort wirklich liegt.
    pub accuracy: Option<u32>,
    pub name: String,
    /// Dort war der Absender beim Senden. Sonst ein Ort, den er zeigen will.
    pub is_position: bool,
}

impl Location {
    /// `None`, wenn die Koordinaten nicht auf der Erde liegen.
    pub fn new(
        lat: f64,
        lon: f64,
        accuracy: Option<f64>,
        name: &str,
        is_position: bool,
    ) -> Option<Self> {
        if !(-90.0..=90.0).contains(&lat) || !(-180.0..=180.0).contains(&lon) {
            return None;
        }
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        Some(Self {
            lat_micro: (lat * MICRO).round() as i32,
            lon_micro: (lon * MICRO).round() as i32,
            accuracy: accuracy
                .filter(|a| a.is_finite() && *a >= 0.0)
                .map(|a| a.ceil() as u32),
            name: name.chars().take(MAX_NAME).collect(),
            is_position,
        })
    }

    pub fn lat(&self) -> f64 {
        f64::from(self.lat_micro) / MICRO
    }

    pub fn lon(&self) -> f64 {
        f64::from(self.lon_micro) / MICRO
    }

    /// Kurztext fuer Chatliste, Zitat und Meldung.
    pub(super) fn short_text(&self) -> String {
        if self.name.is_empty() {
            "Standort".to_owned()
        } else {
            format!("Standort: {}", self.name)
        }
    }

    fn content(&self) -> LocationMessageEventContent {
        let (lat, lon) = (self.lat(), self.lon());
        let mut uri = format!("geo:{lat},{lon}");
        if let Some(accuracy) = self.accuracy {
            uri.push_str(&format!(";u={accuracy}"));
        }
        // Clients ohne Karte zeigen diesen Text.
        let body = format!(
            "{}\nhttps://www.openstreetmap.org/?mlat={lat}&mlon={lon}#map=16/{lat}/{lon}",
            self.short_text()
        );
        let content = LocationMessageEventContent::new(body, uri);
        let mut content = if self.is_position {
            content.with_ts(MilliSecondsSinceUnixEpoch::now())
        } else {
            content.with_asset_type(AssetType::Pin)
        };
        if let Some(location) = content.location.as_mut() {
            location.description = Some(self.name.clone()).filter(|n| !n.is_empty());
        }
        content
    }
}

/// Liest einen Standort, wie ihn irgendein Client schickt.
pub(super) fn place_of(content: &LocationMessageEventContent) -> Option<Location> {
    let (lat, lon, accuracy) = parse_geo(content.geo_uri())?;
    let name = content
        .location
        .as_ref()
        .and_then(|l| l.description.as_deref())
        .unwrap_or_default();
    let is_position = content.asset_type() == AssetType::Self_;
    Location::new(lat, lon, accuracy, name, is_position)
}

/// Zerlegt `geo:Breite,Laenge[,Hoehe][;u=Umkreis]` nach RFC 5870.
fn parse_geo(uri: &str) -> Option<(f64, f64, Option<f64>)> {
    let scheme = uri.get(..4)?;
    if !scheme.eq_ignore_ascii_case("geo:") {
        return None;
    }
    let mut parts = uri[4..].split('?').next()?.split(';');
    let mut numbers = parts.next()?.split(',').map(|n| n.trim().parse::<f64>());
    let lat = numbers.next()?.ok()?;
    let lon = numbers.next()?.ok()?;
    let mut accuracy = None;
    for part in parts {
        match part.split_once('=') {
            Some((key, value)) if key.eq_ignore_ascii_case("u") => accuracy = value.parse().ok(),
            // Ein anderes Bezugssystem als das uebliche laege woanders.
            Some((key, value))
                if key.eq_ignore_ascii_case("crs") && !value.eq_ignore_ascii_case("wgs84") =>
            {
                return None;
            }
            _ => {}
        }
    }
    Some((lat, lon, accuracy))
}

impl Account {
    /// Stellt einen Standort in den Chat.
    pub async fn send_location(&self, room_id: &str, place: &Location) -> Result<(), CoreError> {
        let content = RoomMessageEventContent::new(MessageType::Location(place.content()));
        self.timeline(room_id)
            .await?
            .send(content.into())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn geo_adressen() {
        assert_eq!(
            parse_geo("geo:52.5163,13.3777;u=35"),
            Some((52.5163, 13.3777, Some(35.0)))
        );
        assert_eq!(
            parse_geo("GEO:-33.8,151.2,10;crs=WGS84;U=5.5?z=3"),
            Some((-33.8, 151.2, Some(5.5)))
        );
        for bad in [
            "",
            "ge",
            "geö:1,2",
            "geo:",
            "geo:52.5",
            "geo:a,b",
            "https://example.org",
            "geo:1,2;crs=moon",
        ] {
            assert_eq!(parse_geo(bad), None, "{bad}");
        }
    }

    #[test]
    fn nur_orte_auf_der_erde() {
        assert!(Location::new(90.0, -180.0, None, "", false).is_some());
        for (lat, lon) in [
            (90.1, 0.0),
            (0.0, 180.1),
            (f64::NAN, 0.0),
            (0.0, f64::INFINITY),
        ] {
            assert_eq!(Location::new(lat, lon, None, "", false), None);
        }
        let place = Location::new(1.0, 2.0, Some(-3.0), " Am\nTor ", false).unwrap();
        assert_eq!((place.accuracy, place.name.as_str()), (None, "Am Tor"));
    }

    #[test]
    fn hin_und_zurueck() {
        for place in [
            Location::new(-52.516_312, 13.3777, Some(34.2), "Tor", false).unwrap(),
            Location::new(0.000_001, 0.0, None, "", true).unwrap(),
        ] {
            assert_eq!(place_of(&place.content()), Some(place));
        }
        // Andere Clients schicken nur die Pflichtfelder.
        let plain: LocationMessageEventContent =
            serde_json::from_str(r#"{"body":"x","geo_uri":"geo:1.5,2.5"}"#).unwrap();
        let place = place_of(&plain).unwrap();
        assert_eq!(
            (place.lat(), place.lon(), place.is_position),
            (1.5, 2.5, true)
        );
    }
}
