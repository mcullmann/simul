//! Umkreissuche ohne Ortungsdienst und ohne Netz: Postleitzahlen und Orte in
//! Deutschland, Oesterreich und der Schweiz mit ihren Koordinaten.
//!
//! Die Liste liegt dem Programm bei (Herkunft in NOTICE). So erfaehrt niemand,
//! wonach gesucht wird, und eine Entfernung ist hoechstens so genau wie die
//! Mitte eines Postleitzahlgebiets.

use std::{
    collections::HashMap,
    sync::{LazyLock, OnceLock},
};

const DATA: &str = include_str!("../../data/places.txt");
/// So viele Vorschlaege liefert die Suche hoechstens.
const MAX_FOUND: usize = 20;
/// Gleichnamige Orte einer Region, die weiter auseinander liegen, sind
/// verschiedene.
const SAME_TOWN_KM: f64 = 25.0;

#[derive(Debug, Clone, PartialEq)]
pub struct Place {
    pub postcode: String,
    pub name: String,
    pub lat: f64,
    pub lon: f64,
    /// `DE`, `AT` oder `CH`.
    pub country: String,
    /// Bundesland oder Kanton, um gleichnamige Orte zu unterscheiden.
    pub region: Option<String>,
}

struct Entry {
    country: &'static str,
    region: Option<&'static str>,
    postcode: &'static str,
    name: &'static str,
    lat: f64,
    lon: f64,
}

impl Entry {
    fn place(&self) -> Place {
        Place {
            postcode: self.postcode.to_owned(),
            name: self.name.to_owned(),
            lat: self.lat,
            lon: self.lon,
            country: self.country.to_owned(),
            region: self.region.map(str::to_owned),
        }
    }

    fn point(&self) -> (f64, f64) {
        (self.lat, self.lon)
    }
}

static ENTRIES: LazyLock<Vec<Entry>> = LazyLock::new(|| parse(DATA));

/// Die Suchform jedes Namens, in der Reihenfolge von [`ENTRIES`].
fn names() -> &'static [String] {
    static NAMES: OnceLock<Vec<String>> = OnceLock::new();
    NAMES.get_or_init(|| ENTRIES.iter().map(|e| simple(e.name)).collect())
}

fn parse(data: &'static str) -> Vec<Entry> {
    let (mut country, mut region) = ("", None);
    let mut entries = Vec::new();
    // Die erste Zeile nennt die Quelle.
    for line in data.lines().skip(1) {
        if let Some((c, r)) = line.strip_prefix("# ").and_then(|l| l.split_once(' ')) {
            (country, region) = (c, (r != "-").then_some(r));
            continue;
        }
        let mut parts = line.splitn(4, ' ');
        let mut next = || parts.next();
        let (Some(postcode), Some(lat), Some(lon), Some(name)) = (next(), next(), next(), next())
        else {
            continue;
        };
        if let (Ok(lat), Ok(lon)) = (lat.parse(), lon.parse()) {
            entries.push(Entry {
                country,
                region,
                postcode,
                name,
                lat,
                lon,
            });
        }
    }
    entries
}

/// Vergleichbare Form eines Namens: "Sankt Pölten" und "St. Poelten" sind gleich.
fn simple(text: &str) -> String {
    let mut plain = String::with_capacity(text.len());
    for c in text.to_lowercase().chars() {
        match c {
            'ä' => plain.push_str("ae"),
            'ö' => plain.push_str("oe"),
            'ü' => plain.push_str("ue"),
            'ß' => plain.push_str("ss"),
            'à' | 'â' => plain.push('a'),
            'é' | 'è' | 'ê' => plain.push('e'),
            c if c.is_alphanumeric() => plain.push(c),
            _ if plain.ends_with(' ') => {}
            _ => plain.push(' '),
        }
    }
    let words = plain.split_whitespace();
    words
        .map(|w| if w == "st" { "sankt" } else { w })
        .collect::<Vec<_>>()
        .join(" ")
}

/// Entfernung zweier Punkte (Breite, Laenge) auf der Erdkugel.
pub fn distance_km(a: (f64, f64), b: (f64, f64)) -> f64 {
    const EARTH_RADIUS_KM: f64 = 6371.0;
    let half = |from: f64, to: f64| ((to - from).to_radians() / 2.0).sin().powi(2);
    let h = half(a.0, b.0) + a.0.to_radians().cos() * b.0.to_radians().cos() * half(a.1, b.1);
    2.0 * EARTH_RADIUS_KM * h.sqrt().min(1.0).asin()
}

/// Der Ort zu einer vollstaendigen Postleitzahl. Gibt es mehrere, der erste.
pub fn place(country: &str, postcode: &str) -> Option<Place> {
    ENTRIES
        .iter()
        .find(|e| e.country == country && e.postcode == postcode)
        .map(Entry::place)
}

/// Orte zu einer Postleitzahl, einem Namen oder beidem ("31785 Hameln"), das
/// Passendste zuerst. Ein Anfang genuegt. Eine Stadt mit vielen Postleitzahlen
/// kommt bei der Suche nach ihrem Namen einmal vor, mit einer aus ihrer Mitte.
pub fn places(query: &str) -> Vec<Place> {
    let query = simple(query);
    let (codes, words): (Vec<&str>, Vec<&str>) = query
        .split(' ')
        .partition(|w| w.starts_with(|c: char| c.is_ascii_digit()));
    let name = words.join(" ");
    let Some(code) = codes.first() else {
        return by_name(&name);
    };
    let mut found: Vec<_> = ENTRIES
        .iter()
        .zip(names())
        .filter(|(e, n)| e.postcode.starts_with(code) && rank(n, &name).is_some())
        .collect();
    // Bei gleicher Postleitzahl bleibt die Reihenfolge der Liste.
    found.sort_by_key(|(e, n)| (e.postcode.len() - code.len(), rank(n, &name), e.postcode));
    let found = found.into_iter().take(MAX_FOUND);
    found.map(|(e, _)| e.place()).collect()
}

/// Wie gut ein Name passt, kleiner ist besser.
fn rank(name: &str, query: &str) -> Option<u8> {
    match name.strip_prefix(query) {
        Some("") => Some(0),
        // "Frankfurt" meint eher "Frankfurt am Main" als "Frankfurterdorf".
        Some(rest) if rest.starts_with(' ') => Some(1),
        Some(_) => Some(2),
        None => name
            .match_indices(query)
            .any(|(at, _)| name[..at].ends_with(' '))
            .then_some(3),
    }
}

fn by_name(query: &str) -> Vec<Place> {
    if query.is_empty() {
        return Vec::new();
    }
    let mut towns: Vec<(u8, Vec<&Entry>)> = Vec::new();
    let mut known: HashMap<(&str, Option<&str>, &str), Vec<usize>> = HashMap::new();
    for (entry, name) in ENTRIES.iter().zip(names()) {
        let Some(rank) = rank(name, query) else {
            continue;
        };
        let same = known
            .entry((entry.country, entry.region, entry.name))
            .or_default();
        let near = same
            .iter()
            .find(|&&i| distance_km(towns[i].1[0].point(), entry.point()) < SAME_TOWN_KM);
        match near {
            Some(&i) => towns[i].1.push(entry),
            None => {
                same.push(towns.len());
                towns.push((rank, vec![entry]));
            }
        }
    }
    // Viele Postleitzahlen heissen: grosse Stadt.
    towns.sort_by_key(|(rank, parts)| (*rank, std::cmp::Reverse(parts.len()), parts[0].postcode));
    let towns = towns.into_iter().take(MAX_FOUND);
    towns.filter_map(|(_, parts)| middle(&parts)).collect()
}

/// Der Eintrag, der dem Schwerpunkt aller am naechsten liegt.
fn middle(parts: &[&Entry]) -> Option<Place> {
    let count = parts.len() as f64;
    let mean = (
        parts.iter().map(|e| e.lat).sum::<f64>() / count,
        parts.iter().map(|e| e.lon).sum::<f64>() / count,
    );
    parts
        .iter()
        .min_by(|a, b| distance_km(mean, a.point()).total_cmp(&distance_km(mean, b.point())))
        .map(|e| e.place())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn first(query: &str) -> (String, String, String) {
        let place = places(query).into_iter().next().expect(query);
        (place.country, place.postcode, place.name)
    }

    #[test]
    fn die_liste_ist_vollstaendig_gelesen() {
        let lines = DATA.lines().filter(|l| !l.starts_with('#')).count();
        assert_eq!(ENTRIES.len(), lines);
        for entry in ENTRIES.iter() {
            assert!(["DE", "AT", "CH"].contains(&entry.country));
            assert!((45.0..56.0).contains(&entry.lat), "{}", entry.name);
            assert!((5.0..18.0).contains(&entry.lon), "{}", entry.name);
        }
    }

    #[test]
    fn eine_postleitzahl_findet_ihren_ort() {
        assert_eq!(first("31785").2, "Hameln");
        assert_eq!(first(" 31785 hameln").2, "Hameln");
        assert_eq!(first("317").1.get(..3), Some("317"));
        assert_eq!(first("8001"), ("CH".into(), "8001".into(), "Zürich".into()));
        assert_eq!(place("DE", "31785").unwrap().name, "Hameln");
        assert_eq!(place("AT", "31785"), None);
        assert!(places("99999 Hameln").is_empty());
    }

    #[test]
    fn ein_name_findet_den_ort_auch_ohne_umlaute() {
        assert_eq!(first("münchen").2, "München");
        assert_eq!(first("Muenchen").2, "München");
        assert_eq!(first("sankt poelten").2, "St. Pölten");
        assert_eq!(first("frankfurt").2, "Frankfurt am Main");
        assert!(places("").is_empty());
        assert!(places("  ").is_empty());
        assert!(places("xyzxyz").is_empty());
    }

    #[test]
    fn eine_stadt_kommt_einmal_vor_gleichnamige_orte_getrennt() {
        let berlin = places("Berlin");
        assert_eq!(berlin.iter().filter(|p| p.name == "Berlin").count(), 1);
        let middle = &berlin[0];
        assert!(distance_km((middle.lat, middle.lon), (52.52, 13.405)) < 5.0);
        let regions = places("Neustadt").into_iter().filter_map(|p| p.region);
        let regions: std::collections::HashSet<_> = regions.collect();
        assert!(regions.len() > 3, "{regions:?}");
    }

    #[test]
    fn entfernungen_stimmen() {
        let (berlin, munich) = ((52.52, 13.405), (48.137, 11.575));
        assert!((distance_km(berlin, munich) - 504.0).abs() < 3.0);
        assert_eq!(distance_km(berlin, berlin), 0.0);
    }
}
