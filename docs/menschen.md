# Bereiche für Hilfe und Austausch

Gegenstand sind sechs mitgelieferte Plugins: Frag jemanden, Nachbarschaft,
Wohnen, Sprachtandem, Generationen und Selbsthilfe. Sie setzen auf der
Schnittstelle in `docs/plugins.md` auf und benötigen keinen zentralen Dienst:
Einträge liegen in Matrix-Räumen, Suche, Abgleich und Filter laufen auf dem Gerät.

## Gemeinsame Grundsätze

1. Die Reihenfolge ist zeitlich oder selbst gewählt. Ausnahmen (Eiliges, Passendes
   zuerst) sind an der Oberfläche benannt.
2. Listen enden, Einträge laufen ab.
3. Es gibt keine Serien, Abzeichen oder Aufforderungen zur Rückkehr.
4. Es gibt keine öffentlichen Zähler zu Personen.
5. Eigenes lässt sich entfernen, Erzähltes und Wörter lassen sich kopieren.

## Übersicht

| Bereich | Kennung | Zweck | Laufzeit |
| --- | --- | --- | --- |
| Frag jemanden | `ask` | Frage stellen, Hilfe im Gespräch, Lösung zum Nachlesen | je nach Dringlichkeit |
| Nachbarschaft | `neighbors` | Zettel, Verleihregal, Wissenswertes und wiederkehrende Termine | höchstens 60 Tage |
| Wohnen | `living` | Zimmer, Zwischenmiete, Tausch zu zweit und zu dritt | 30 Tage, verlängerbar |
| Sprachtandem | `tandem` | gegenseitiger Unterricht mit geteilter Übungszeit | 60 Tage |
| Generationen | `generations` | Erzählen, Technik erklären, Können weitergeben | 60 Tage, Geschichten ein Jahr |
| Selbsthilfe | `support` | geschützte Gruppen | Anzeige 90 Tage |

Kleinanzeigen, Verkauf und bezahlte Leistungen gehören zum Marktplatz, das
Kennenlernen mit Bild und Alter zum Bereich „Kennenlernen“.

## Verfahren

**Wohnungstausch.** Aus Angebot und Wunsch entsteht ein gerichteter Graph. Gesucht
werden Kreise der Länge zwei und drei, die die eigene Wohnung enthalten. Fehlende
Angaben schließen ein Paar nicht aus, sondern werden als offen benannt. Ein Tausch
setzt die Zustimmung aller Vermieter voraus; die App weist darauf hin.

**Sprachtandem.** Eine Person gilt als geeignet, eine Sprache zu vermitteln, wenn
sie mindestens Niveau C1 hat, oder B2 gegenüber Lernenden auf A1 oder A2. Ein
Tandem liegt nur vor, wenn beide Richtungen erfüllt sind. Einseitige Treffer stehen
getrennt. Angezeigt werden die Gründe, nie eine Punktzahl. Profile enthalten weder
Bild noch Alter noch Geschlecht. Sie setzen die Selbstauskunft voraus, volljährig zu
sein; Simul kann sie nicht prüfen.

*Zeiten.* Sind Zeiten angegeben, enthält das Profil den Abstand zur koordinierten
Weltzeit in Minuten, nicht den Namen der Zeitzone. Fehlt der Abstand auf einer Seite,
wird keine gemeinsame Zeit ausgewiesen.

*Rückzug.* Jede Fassung des Profils trägt eine fortlaufende Nummer. Beim Ändern,
Verbergen und Löschen hält das Gerät je Tafel fest, unterhalb welcher Nummer eigene
Profile zu entfernen sind. Der Vermerk übersteht Neustart und fehlende Verbindung und
entfällt erst, wenn die Tafel vollständig durchgesehen ist. Bis dahin weist die
Oberfläche darauf hin, dass das Profil noch entfernt wird.

*Üben.* Eine Übungszeit teilt sich in zwei gleich lange Abschnitte; beide Seiten
können sie beenden. Nachträglich bearbeitete Karten bleiben unberücksichtigt.
Gesprächsaufgaben werden als Kennung übertragen und auf dem Empfangsgerät aus der
eigenen Liste angezeigt. Ihre Übersetzungen sind bisher nicht von
Muttersprachlern geprüft.

*Wörter.* Wörter und verbesserte Sätze werden in fünf wachsenden Abständen (1, 3, 7,
21, 60 Tage) wiederholt. Sie liegen ebenso wie die Notizen zu Übungszeiten nur auf dem
Gerät. Ausgabe und Übernahme erfolgen als Text mit Tabulatoren im Format von Anki.
In Gesprächen mit selbstlöschenden Nachrichten entfällt das Merken aus einer
Nachricht; über den Knopf „Merken“ auf einer Karte bewusst Übernommenes bleibt
erhalten.

**Generationen.** Jede Rolle hat ein Gegenstück (erzählen und zuhören, Hilfe suchen
und erklären, beibringen und lernen). Einträge setzen die Selbstauskunft
voraus, volljährig zu sein.

**Selbsthilfe.** Karten tragen einen selbst gewählten Namen. Nennen sich zwei
Personen einer Gruppe gleich, ergänzt die Anzeige ein aus der Matrix-ID berechnetes
Kennzeichen. Beiträge werden für neue Mitglieder bewusst nicht erneuert. Meldungen
gehen als verschlüsseltes Zeichen an die Begleitung; betrifft die Meldung diese
selbst, geht sie an den Betreiber des Servers.

## Voraussetzungen für den Betrieb mit Fremden

**Selbsthilfe benötigt einen Träger.** Auffindbar ist eine Gruppe nur, wenn beim
Gründen ein Träger mit Kontakt genannt und die Begleitung bestätigt wurde. Ohne
Träger bleibt sie auf Eingeladene beschränkt, und jedes Mitglied sieht, dass
niemand begleitet. Simul kann die Angaben nicht prüfen. Vor einer öffentlichen
Bereitstellung sind daher erforderlich:

- ein fachlich geeigneter Träger mit benannten Personen und Vertretung,
- ein Ablauf für Krisen und Meldungen mit Reaktionszeiten,
- eine rechtliche Prüfung, da Gesundheitsangaben besonders geschützt sind (Art. 9
  DSGVO).

**Generationen sollte mit einem Partner starten**, etwa einem
Mehrgenerationenhaus, der die Beteiligten kennt. Eine Altersprüfung findet nicht
statt.

## Grenzen

- Mitglieder können die Matrix-ID hinter einem gewählten Namen ermitteln. Ein
  eigenes Konto je Bereich ist vorgesehen, aber noch nicht vorhanden.
- Der Server kennt Namen und Mitglieder jeder Tafel und damit auch die
  Zugehörigkeit zu einer Selbsthilfegruppe.
- Die Erkennung von Krisen beruht auf Wortmustern in Deutsch und wenigen
  englischen Wendungen. Sie übersieht Fälle und ersetzt keine Begleitung.
- Rufnummern sind fest hinterlegt (Stand 24.12.2026) und vor jeder
  Veröffentlichung zu prüfen.
- Simul ruft nicht im Telefonnetz an, Nummern werden kopiert.

## Quellen der Rufnummern

- Bundesregierung, Hilfs- und Krisentelefone (bundesregierung.de)
- Familienportal des Bundes, Krisentelefone und Anlaufstellen (familienportal.de)
- betanet, Notfall- und Beratungsnummern (betanet.de)
- Find A Helpline, Österreich (findahelpline.com)
- ZHAW, Hilfsangebote Schweiz (zhaw.ch)

## Prüfung

| Ebene | Ort |
| --- | --- |
| Bausteine | `test/plugin_kit/` |
| Bereiche gegen die Attrappe | `test/plugins/{ask,neighbors,living,tandem,generations,support}_test.dart` |
| Echter Kern und Testserver | `integration_test/people_test.dart` |

Bildschirmfotos entstehen mit
`PLUGIN_SHOTS=<Ordner> FLUTTER_ROOT=<Flutter> flutter test test/plugins`.
