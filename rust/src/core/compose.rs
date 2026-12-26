//! Vom Eingabefeld zur Nachricht: Formatierung in einer kleinen, vertrauten
//! Schreibweise (**fett**, *kursiv*, `Code` ...) und Erwaehnungen.
//!
//! Matrix verschickt beides doppelt: als Text, wie er getippt wurde, und als
//! HTML fuer Clients, die es darstellen.

use matrix_sdk::ruma::{
    events::{room::message::RoomMessageEventContentWithoutRelation, Mentions},
    OwnedUserId, UserId,
};

/// Steht statt einer Matrix-ID fuer alle im Raum.
pub const EVERYONE: &str = "@room";

/// Eine Erwaehnung, die im Text als `@name` steht.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Mention {
    /// Matrix-ID oder [`EVERYONE`].
    pub user_id: String,
    pub name: String,
}

/// Baut den Inhalt einer Textnachricht. Erwaehnungen, die nicht mehr im Text
/// stehen, fallen weg.
pub(super) fn content(text: &str, mentions: &[Mention]) -> RoomMessageEventContentWithoutRelation {
    let mut known: Vec<&Mention> = mentions.iter().filter(|m| !m.name.is_empty()).collect();
    // Der laengere Name zuerst, sonst traefe "@Anna" auch "@Anna Maria".
    known.sort_by_key(|m| std::cmp::Reverse(m.name.len()));
    let mut named: Vec<&Mention> = Vec::new();
    for (at, _) in text.match_indices('@') {
        let starts_word = !text[..at].ends_with(char::is_alphanumeric);
        if let Some(m) = mentioned(&text[at..], &known).filter(|_| starts_word) {
            if !named.contains(&m) {
                named.push(m);
            }
        }
    }
    named.sort_by_key(|m| std::cmp::Reverse(m.name.len()));

    let mut content = match to_html(text, &named) {
        Some(html) => RoomMessageEventContentWithoutRelation::text_html(text, html),
        None => RoomMessageEventContentWithoutRelation::text_plain(text),
    };
    let mut all = Mentions::new();
    all.room = named.iter().any(|m| m.user_id == EVERYONE);
    all.user_ids = named
        .iter()
        .filter_map(|m| UserId::parse(&m.user_id).ok())
        .collect::<std::collections::BTreeSet<OwnedUserId>>();
    content.mentions = Some(all);
    content
}

/// Die Erwaehnung, mit der `text` beginnt. "@Bertram" meint nicht Bert.
fn mentioned<'a>(text: &str, known: &[&'a Mention]) -> Option<&'a Mention> {
    let text = text.strip_prefix('@')?;
    known.iter().copied().find(|m| {
        text.strip_prefix(m.name.as_str())
            .is_some_and(|rest| !rest.starts_with(char::is_alphanumeric))
    })
}

/// Nur der Text aus dem HTML einer Nachricht, in einer Zeile. Fuer Vorschauen,
/// in denen `**` stoeren wuerde.
pub(super) fn plain(html: &str) -> String {
    // Aeltere Clients stellen das Zitat einer Antwort dem Text voran.
    let html = match (html.find("<mx-reply>"), html.find("</mx-reply>")) {
        (Some(0), Some(end)) => &html[end..],
        _ => html,
    };
    let mut text = String::new();
    let mut rest = html;
    while let Some(start) = rest.find('<') {
        text.push_str(&rest[..start]);
        let Some(end) = rest[start..].find('>') else {
            rest = "";
            break;
        };
        let tag = rest[start + 1..start + end].trim_start_matches('/');
        let name: String = tag
            .chars()
            .take_while(char::is_ascii_alphanumeric)
            .collect();
        if !matches!(
            name.as_str(),
            "a" | "b" | "strong" | "i" | "em" | "u" | "s" | "del" | "code" | "span" | "font"
        ) {
            text.push(' ');
        }
        rest = &rest[start + end + 1..];
    }
    text.push_str(rest);
    let text = text
        .replace("&nbsp;", " ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&amp;", "&");
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// `None`, wenn der Text nichts zu formatieren enthaelt.
pub(super) fn to_html(text: &str, mentions: &[&Mention]) -> Option<String> {
    let mut html = String::new();
    let mut rich = false;
    let mut lines = text.lines().peekable();
    // Zwischen zwei gewoehnlichen Zeilen steht ein Umbruch.
    let mut after_line = false;
    while let Some(line) = lines.next() {
        if let Some(language) = line.strip_prefix("```") {
            // Nur mit Ende ein Codeblock, sonst sind es einfach drei Zeichen.
            if !language.contains('`') && lines.clone().any(|l| l.trim_end() == "```") {
                html.push_str("<pre><code>");
                for code in lines.by_ref().take_while(|l| l.trim_end() != "```") {
                    escape(code, &mut html);
                    html.push('\n');
                }
                html.push_str("</code></pre>");
                rich = true;
                after_line = false;
                continue;
            }
        }
        if let Some((kind, _)) = block(line) {
            let (open, close, item) = match kind {
                Block::Quote => ("<blockquote>", "</blockquote>", false),
                Block::Bullet => ("<ul>", "</ul>", true),
                Block::Number => ("<ol>", "</ol>", true),
            };
            html.push_str(open);
            let mut next = Some(line);
            let mut first = true;
            while let Some((_, rest)) = next.and_then(block).filter(|(k, _)| *k == kind) {
                if item {
                    html.push_str("<li>");
                } else if !first {
                    html.push_str("<br>");
                }
                first = false;
                inline(rest, mentions, &mut html);
                if item {
                    html.push_str("</li>");
                }
                next = lines.next_if(|l| block(l).is_some_and(|(k, _)| k == kind));
            }
            html.push_str(close);
            rich = true;
            after_line = false;
            continue;
        }
        if after_line {
            html.push_str("<br>");
        }
        rich |= inline(line, mentions, &mut html);
        after_line = true;
    }
    rich.then_some(html)
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Block {
    Quote,
    Bullet,
    Number,
}

fn block(line: &str) -> Option<(Block, &str)> {
    if let Some(rest) = line.strip_prefix("> ") {
        return Some((Block::Quote, rest));
    }
    if let Some(rest) = line.strip_prefix("- ").or(line.strip_prefix("* ")) {
        return Some((Block::Bullet, rest));
    }
    let digits = line.bytes().take_while(u8::is_ascii_digit).count();
    // Laengere Zahlen sind eher Jahreszahlen als Aufzaehlungen.
    if (1..=2).contains(&digits) {
        if let Some(rest) = line[digits..].strip_prefix(". ") {
            return Some((Block::Number, rest));
        }
    }
    None
}

const MARKS: [(&str, &str); 6] = [
    ("**", "strong"),
    ("__", "strong"),
    ("~~", "del"),
    ("`", "code"),
    ("*", "em"),
    ("_", "em"),
];

/// Schreibt eine Zeile. `true` heisst: Es war etwas zu formatieren.
fn inline(text: &str, mentions: &[&Mention], html: &mut String) -> bool {
    let mut rich = false;
    let mut rest = text;
    let mut before: Option<char> = None;
    while let Some(c) = rest.chars().next() {
        let starts_word = !before.is_some_and(char::is_alphanumeric);
        if starts_word && (rest.starts_with("https://") || rest.starts_with("http://")) {
            // In Adressen bedeuten * und _ nichts.
            let end = rest.find(char::is_whitespace).unwrap_or(rest.len());
            escape(&rest[..end], html);
            before = rest[..end].chars().last();
            rest = &rest[end..];
            continue;
        }
        if c == '@' && starts_word {
            if let Some(m) = mentioned(rest, mentions) {
                let end = 1 + m.name.len();
                if m.user_id == EVERYONE {
                    escape(&rest[..end], html);
                } else {
                    html.push_str("<a href=\"https://matrix.to/#/");
                    escape(&m.user_id, html);
                    html.push_str("\">");
                    escape(&rest[..end], html);
                    html.push_str("</a>");
                }
                rich = true;
                before = m.name.chars().last();
                rest = &rest[end..];
                continue;
            }
        }
        if starts_word {
            if let Some((tag, inner, after)) = marked(rest) {
                html.push_str(&format!("<{tag}>"));
                if tag == "code" {
                    escape(inner, html);
                } else {
                    inline(inner, mentions, html);
                }
                html.push_str(&format!("</{tag}>"));
                rich = true;
                before = Some('*');
                rest = after;
                continue;
            }
        }
        escape(&rest[..c.len_utf8()], html);
        before = Some(c);
        rest = &rest[c.len_utf8()..];
    }
    rich
}

/// Ein Stueck wie `**so**` am Anfang: Tag, Inhalt und was danach kommt.
fn marked(text: &str) -> Option<(&'static str, &str, &str)> {
    let (mark, tag) = MARKS.iter().find(|(mark, _)| text.starts_with(mark))?;
    let body = &text[mark.len()..];
    let mut from = 0;
    while let Some(found) = body[from..].find(mark) {
        let end = from + found;
        let (inner, after) = (&body[..end], &body[end + mark.len()..]);
        // "2 * 3 * 4" und "datei_name_neu" sind keine Formatierung.
        let ok = !inner.is_empty()
            && !inner.starts_with(char::is_whitespace)
            && !inner.ends_with(char::is_whitespace)
            && !after.starts_with(char::is_alphanumeric)
            && (mark.len() > 1 || !after.starts_with(mark));
        if ok {
            return Some((tag, inner, after));
        }
        from = end + mark.len();
        // Zwei Zeichen hintereinander gehoeren zusammen.
        if mark.len() == 1 && body[from..].starts_with(mark) {
            from += 1;
        }
    }
    None
}

fn escape(text: &str, html: &mut String) {
    for c in text.chars() {
        match c {
            '<' => html.push_str("&lt;"),
            '>' => html.push_str("&gt;"),
            '&' => html.push_str("&amp;"),
            '"' => html.push_str("&quot;"),
            c => html.push(c),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn html(text: &str) -> Option<String> {
        to_html(text, &[])
    }

    #[test]
    fn schlichter_text_bleibt_ohne_html() {
        for text in [
            "Hallo du",
            "2 * 3 * 4",
            "datei_name_neu.txt",
            "a < b && c",
            "*",
            "** **",
            "https://example.org/a_b_c",
            "2026. war gut",
            "```offen",
            "-5 Grad",
        ] {
            assert_eq!(html(text), None, "{text}");
        }
    }

    #[test]
    fn zeichen_werden_zu_formatierung() {
        for (text, wanted) in [
            ("**fett**", "<strong>fett</strong>"),
            ("ganz *schräg*!", "ganz <em>schräg</em>!"),
            ("**a *b* c**", "<strong>a <em>b</em> c</strong>"),
            ("~~weg~~", "<del>weg</del>"),
            ("`a*b*<c>`", "<code>a*b*&lt;c&gt;</code>"),
            ("**x**\nnormal", "<strong>x</strong><br>normal"),
            (
                "> Zitat\n> weiter\nich",
                "<blockquote>Zitat<br>weiter</blockquote>ich",
            ),
            (
                "- a\n- **b**",
                "<ul><li>a</li><li><strong>b</strong></li></ul>",
            ),
            ("1. a\n2. b", "<ol><li>a</li><li>b</li></ol>"),
            (
                "```\nlet a = \"*b*\";\n```",
                "<pre><code>let a = &quot;*b*&quot;;\n</code></pre>",
            ),
        ] {
            assert_eq!(html(text).as_deref(), Some(wanted), "{text}");
        }
    }

    #[test]
    fn fremdes_html_wird_nie_durchgereicht() {
        let html = html("**<img src=x onerror=\"y\">**").unwrap();
        assert_eq!(
            html,
            "<strong>&lt;img src=x onerror=&quot;y&quot;&gt;</strong>"
        );
    }

    #[test]
    fn erwaehnungen_treffen_den_richtigen() {
        let mention = |id: &str, name: &str| Mention {
            user_id: id.to_owned(),
            name: name.to_owned(),
        };
        let all = [
            mention("@anna:matrix.test", "Anna"),
            mention("@maria:matrix.test", "Anna Maria"),
            mention("@weg:matrix.test", "Nicht mehr da"),
        ];
        let content = content("@Anna Maria und @Anna: kommt ihr?", &all);
        let ids: Vec<_> = content
            .mentions
            .unwrap()
            .user_ids
            .iter()
            .map(ToString::to_string)
            .collect();
        assert_eq!(ids, ["@anna:matrix.test", "@maria:matrix.test"]);
        let json = serde_json::to_value(&content.msgtype).unwrap();
        assert_eq!(
            json["formatted_body"],
            "<a href=\"https://matrix.to/#/@maria:matrix.test\">@Anna Maria</a> und \
             <a href=\"https://matrix.to/#/@anna:matrix.test\">@Anna</a>: kommt ihr?"
        );
        assert_eq!(json["body"], "@Anna Maria und @Anna: kommt ihr?");
    }

    #[test]
    fn nur_ganze_namen_zaehlen() {
        let bert = Mention {
            user_id: "@bert:matrix.test".to_owned(),
            name: "Bert".to_owned(),
        };
        for (text, wanted) in [
            ("Frag @Bertram", 0),
            ("mail@Bert", 0),
            ("@Bert", 1),
            ("(@Bert)", 1),
            ("@Bertram, @Bert!", 1),
        ] {
            let mentions = content(text, std::slice::from_ref(&bert)).mentions.unwrap();
            assert_eq!(mentions.user_ids.len(), wanted, "{text}");
        }
    }

    #[test]
    fn vorschau_ohne_auszeichnung() {
        for (html, wanted) in [
            ("<strong>fett</strong>er", "fetter"),
            ("a<br>b", "a b"),
            ("<ul><li>eins</li><li>zwei</li></ul>", "eins zwei"),
            ("1 &lt; 2 &amp;amp; 3", "1 < 2 &amp; 3"),
            ("<mx-reply><b>alt</b></mx-reply>neu", "neu"),
            ("offen <b", "offen"),
        ] {
            assert_eq!(plain(html), wanted);
        }
    }

    #[test]
    fn alle_erwaehnen() {
        let everyone = Mention {
            user_id: EVERYONE.to_owned(),
            name: "Alle".to_owned(),
        };
        let mentions = content("@Alle Essen!", &[everyone]).mentions.unwrap();
        assert!(mentions.room && mentions.user_ids.is_empty());
    }
}
