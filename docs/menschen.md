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
| Frag jemanden | `ask` | Fragen im Kreis, Antworten und Rückfragen für alle, Hilfe zu zweit, Nachlesen | offen 3 Stunden bis 7 Tage, Gelöstes ein Jahr |
| Nachbarschaft | `neighbors` | Zettel, Verleihregal, Wissenswertes und Termine | Zettel höchstens 60 Tage, Wissenswertes und Regal unbegrenzt |
| Wohnen | `living` | Wohnungen, Zimmer, Zwischenmiete, Gesuche, Tausch zu zweit und zu dritt | 30 Tage, verlängerbar |
| Sprachtandem | `tandem` | gegenseitiger Unterricht mit geteilter Übungszeit | 60 Tage |
| Generationen | `generations` | Erzählen mit Text, Bild und Stimme, Lebensbuch, Technik erklären, Schutz vor Betrug | Eintrag 60 Tage, Geschichten im Kreis ein Jahr, Lebensbuch unbegrenzt |
| Selbsthilfe | `support` | Tagebuch und Krisenplan auf dem Gerät, geschützte Gruppen | 90 Tage nach der letzten Antwort |

Kleinanzeigen, Verkauf und bezahlte Leistungen gehören zum Marktplatz, das
Kennenlernen mit Bild und Alter zum Bereich „Kennenlernen“.

## Verfahren

**Frag jemanden.** Fragen (`question`), Antworten (`answer`), der Hinweis, dass sich
jemand kümmert (`hand`), und der Dank (`thanks`) sind Karten im Kreis.

- *Zuordnung.* Die Kennung einer Antwort beginnt mit einer Prüfsumme (SHA-256) der
  Kennung ihrer Frage. Eine Bearbeitung kann eine Antwort deshalb nicht unter eine
  andere Frage verschieben. Bearbeitete `hand`- und `thanks`-Karten zählen nicht.
- *Hilfreiche Antwort.* Die Frage verweist mit Eigentümer, Kennung und Prüfsumme des
  Inhalts auf die Antwort und kopiert sie nicht. Ändert sich die Antwort, entfällt die
  Hervorhebung; wird sie entfernt, verschwindet sie auch hier. Für den Dank anderer
  gilt dieselbe Prüfsumme. Jede Antwort hält
  zudem den Stand der Frage fest, auf den sie sich bezieht.
- *Meldungen.* Sie nennen in der Voreinstellung weder Namen noch Wortlaut. Je Frage
  gibt es höchstens eine offene Meldung. Der Hinweis, dass sich jemand kümmert,
  verzögert Meldungen an andere höchstens 15 Minuten.
- *Suche.* Gezählt werden bedeutungstragende Wörter in vereinfachter Grundform. Suche,
  Themenvorschlag und Gefahrenhinweise laufen ausschließlich auf dem Gerät.
- *Löschen.* Eigene Fragen ohne Antwort werden 30 Tage nach Ablauf entfernt, Hinweise
  nach einem Tag. Maßgeblich ist der frühere Wert aus Geräteuhr und jüngster Karte.
- *Beschwerden* gehen als verschlüsseltes Zeichen an die Aufsicht des Kreises.
  Betreffen sie die Aufsicht selbst oder fehlt eine, gehen sie an den Betreiber des
  Servers. Wer meldet, erfährt vor dem Senden, dass die Empfänger die eigene Matrix-ID
  sehen. Da auch Außenstehende Zeichen senden können, gibt es bis zum Nachsehen nur
  eine Mitteilung, und Meldungen von Nichtmitgliedern sind gekennzeichnet.

**Nachbarschaft.** Eine Tafel ist geschlossen oder verlangt eine Anfrage; ohne
Prüfung zugängliche Tafeln lassen sich nicht mehr gründen, weil Mitlesende
Wohnort und Abwesenheiten erfahren. Folgende Regeln begrenzen Missbrauch:

- *Zustimmung.* Eine Zusage („Ich helfe“, „Bin dabei“) enthält einen Prüfwert über
  Art, Titel, Text und Zeitpunkt des Zettels. Ändert sich einer davon, verfällt sie.
- *Verleih.* Eine Vereinbarung gilt erst, wenn die entleihende Person denselben
  Inhalt bestätigt. Nachträglich bearbeitete Karten werden nicht gewertet.
- *Pakete.* Ist die Empfängerin oder der Empfänger Mitglied, geht die Nachricht
  ausschließlich in ein verschlüsseltes Gespräch.
- *Meldungen.* Jede Meldung nennt ihren Absender. Je Person gilt innerhalb von
  24 Stunden nur ein Zettel als eilig. Verspätet eintreffende Zettel werden bis
  zu 48 Stunden nach ihrer Entstehung gemeldet.
- *Löschung.* Das Gerät der schreibenden Person entfernt beendete Zettel und
  eigene Antworten darauf nach einem Tag vom Server. Maßgeblich ist der frühere
  Wert aus Geräteuhr und jüngstem Zeitstempel des Servers, damit eine vorgehende
  Uhr nichts Laufendes löscht. Ist ein fremder Zettel nicht mehr vorhanden,
  werden eigene Antworten darauf erst nach mehr als 60 Tagen entfernt.
- *Erhaltung.* Eigene dauerhafte Einträge werden nach 90 Tagen neu eingestellt.
- *Abfuhrkalender.* Aus einer Kalenderdatei oder einem Abonnement gelangen nur die
  gewählten Bezeichnungen und Tage auf die Tafel, nicht Adresse, Ort oder
  Beschreibung.
- *Aushang.* Der QR-Code für den Hausflur enthält nur die Adresse der Tafel und
  führt zu einer Anfrage, nie unmittelbar zum Beitritt.

Hinweise auf Abwesenheit, Verdächtigungen, Anschriften und IBAN erkennt das Gerät
über Wortmuster und fragt vor dem Senden nach. Die Erkennung ist unvollständig.

**Wohnen.** Den Aufbau beschreibt `docs/wohnen.md`.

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
voraus, volljährig zu sein. In Kreise, denen jeder beitreten kann,
gelangen weder Alter noch Ort, da beides Betrügern die Auswahl von Zielpersonen
erleichtert.

*Lebensbuch.* Jedes Buch ist ein eigener verschlüsselter Raum mit neutralem Namen
und der Kennung `book`. Als eigenes Buch gilt nur ein Raum, den das eigene Konto
angelegt hat; Angaben zum Besitzer in den Raumdaten und verliehene Rechte bleiben
dabei unberücksichtigt. In einem fremden Buch erscheinen nur Geschichten der als
Besitzer genannten Person. Einladen kann allein, wer das Buch angelegt hat. Vor dem
Einladen weist die Anzeige darauf hin, dass Eingeladene auch Älteres lesen und
Gelesenes behalten können. Eine Kopie entsteht auf Wunsch als HTML-Datei ohne
Verweise auf äußere Quellen; sie ist unverschlüsselt.

*Aufnahmen.* Erzähltes lässt sich aufsprechen (höchstens zehn Minuten). Das Mikrofon
läuft nur nach einem Tippen und endet bei Sperre, Anruf und beim Wechsel in den
Hintergrund. Aufnahmen gelangen ausschließlich verschlüsselt auf den Server; in
öffentlichen Kreisen lehnt der Kern sie ab. Geladen wird erst beim Anhören.

*Schutz vor Betrug.* Eingefügte Texte und neu eintreffende Nachrichten in
Gesprächen dieses Bereichs werden auf dem Gerät mit Wortmustern verglichen
(Notfall mit Geldforderung, Fernwartung, Zugangscodes, Geldanlage, Ausfragen nach
Vermögen und weitere). Gespeichert
wird nur die Art der Warnung, nicht der Text. Das Ergebnis lautet nie
„unbedenklich“, da das Verfahren Fälle übersieht.

*Feste Zeit.* Eine wiederkehrende Verabredung gilt erst nach Zusage der anderen
Seite. Nachträglich bearbeitete Vorschläge und Zusagen zählen nicht; bis zur Zusage
eines neuen Vorschlags bleibt die bisherige Zeit bestehen. Eine Erinnerung ist
freiwillig und nennt keine Namen.

**Selbsthilfe.** Karten tragen einen selbst gewählten Namen. Nennen sich zwei
Personen einer Gruppe gleich, ergänzt die Anzeige ein aus der Matrix-ID berechnetes
Kennzeichen. Beiträge werden für neue Mitglieder bewusst nicht erneuert. Meldungen
gehen als verschlüsseltes Zeichen an die Begleitung; betrifft die Meldung diese
selbst, geht sie an den Betreiber des Servers. Vor dem Senden nennt die Anzeige
den Empfänger und weist darauf hin, dass die Matrix-ID mitgeht. Ausgewertet werden
Zeichen nur, wenn der Absender Mitglied der Gruppe ist.

*Einlass.* Auffindbare Gruppen erfordern eine Anfrage, über die die Aufsicht
entscheidet. Mitgliedern wird angezeigt, wenn jemand hinzugekommen ist.

*Rechte.* Treffen und Einträge unter „Wissen“ gelten nur, wenn sie von der
Begleitung stammen, in Gruppen auf Einladung ohne Träger von jedem Mitglied.
Nachträglich bearbeitete Karten werden dabei nicht berücksichtigt, da eine
Bearbeitung Kennung und Zeitpunkt der ursprünglichen Karte beibehält; Änderungen
erfolgen daher durch Neueinstellung. Namen, die nach einem Amt klingen oder den
Träger nennen, sind Nichtbegleitenden verwehrt und werden bei fremden Karten
gekennzeichnet.

*Kalenderdatei.* Ein Treffen lässt sich auf dem Rechner als iCalendar-Datei
speichern. Da Kalender von anderen Programmen gelesen und häufig in eine Cloud
übertragen werden, enthält die Datei ausschließlich die Bezeichnung „Termin“, Zeit
und Wiederholung sowie eine zufällige Kennung, jedoch weder Gruppe, Titel, Ort noch
Personen. Erneutes Speichern verwendet dieselbe Kennung mit erhöhter Fassungsnummer.
Uhrzeiten stehen ohne Zeitzone darin und gelten am Ort des Treffens.

*Löschfrist.* Das Gerät entfernt eigene Beiträge und Antworten auch vom Server,
wenn zu dem Beitrag 90 Tage lang nichts geschrieben wurde (abschaltbar). Als
Gegenwart gilt der frühere Wert aus Geräteuhr und jüngstem Zeitpunkt des Servers.
Eine vorgehende Geräteuhr löscht somit nichts Laufendes; in Konten ohne jede neue
Nachricht verzögert sich die Entfernung entsprechend.

*Tagebuch und Krisenplan.* Beides liegt verschlüsselt ausschließlich auf dem Gerät
und ist dem Menschen zugeordnet, nicht dem Konto des Bereichs; ein Wechsel des
Bereichskontos lässt es unberührt, die Abmeldung des privaten Kontos entfernt es.
Die zuständige Klasse erhält nur Lese- und Schreibzugriff auf die Ablage und kann
nichts versenden. Nach außen gelangen Daten allein durch ausdrückliches Speichern
als unverschlüsselte Datei oder durch Kopieren. Kopiertes wird als
vertraulich gekennzeichnet und vom Abgleich der Zwischenablage ausgenommen; gelingt
dies nicht, unterbleibt das Kopieren. Der Verlauf gibt Eingetragenes
wieder und stellt weder Mittelwerte noch Zusammenhänge, Schwellen oder Bewertungen
dar. Der Krisenplan folgt dem Aufbau des Safety Plan von Stanley und Brown (2012).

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

- Frag jemanden: In öffentlichen Kreisen kann der Server ein Gespräch zu zweit der
  Frage zuordnen, da der Raum die Kennung der Frage trägt. Gelöste Fragen bleiben nach
  einem Jahr auf dem Server und werden nur nicht mehr angezeigt. Beschwerden erreichen
  die Aufsicht nur auf angemeldeten Geräten. Entfernt jemand seine Frage, bleiben
  fremde Antworten darauf ohne Anzeige auf dem Server.
- Mitglieder können die Matrix-ID hinter einem gewählten Namen ermitteln. Abhilfe
  schafft ein eigenes Konto für den Bereich, das vor dem Beitritt anzumelden ist.
- Der Server kennt Namen und Mitglieder jeder Tafel und damit auch die
  Zugehörigkeit zu einer Selbsthilfegruppe.
- Die Erkennung von Krisen beruht auf Wortmustern in Deutsch und wenigen
  englischen Wendungen. Sie übersieht Fälle und ersetzt keine Begleitung.
- Rufnummern sind fest hinterlegt (Stand 26.12.2026) und vor jeder
  Veröffentlichung zu prüfen.
- Amtliche Warnungen (NINA) sind in der Nachbarschaft noch nicht angebunden. Der
  Bereich ersetzt weder Notruf noch Warn-App.
- Simul führt selbst keine Telefongespräche. Auf Telefonen öffnet sich die
  Wähl-App, sonst wird die Nummer kopiert.

## Quellen der Rufnummern

- Bundesregierung, Hilfs- und Krisentelefone (bundesregierung.de)
- Familienportal des Bundes, Krisentelefone und Anlaufstellen (familienportal.de)
- betanet, Notfall- und Beratungsnummern (betanet.de)
- Find A Helpline, Österreich (findahelpline.com)
- ZHAW, Hilfsangebote Schweiz (zhaw.ch); Unisanté, Ressourcen, März 2026
- Beobachter, Opferhilfe-Nummer 142, seit 1. Mai 2026 (beobachter.ch)
- gesundheit.gv.at, Krisentelefonnummern Österreich

## Prüfung

| Ebene | Ort |
| --- | --- |
| Bausteine | `test/plugin_kit/` |
| Bereiche gegen die Attrappe | `test/plugins/{ask,neighbors,living,tandem,generations,support}_test.dart`, `test/plugins/support/` |
| Aufnahmen auf Karten | `test/card_sound_test.dart`, `rust/tests/areas.rs` |
| Echter Kern und Testserver | `integration_test/people_test.dart` |

Bildschirmfotos entstehen mit
`PLUGIN_SHOTS=<Ordner> FLUTTER_ROOT=<Flutter> flutter test test/plugins`.
