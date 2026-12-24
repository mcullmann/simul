# Marktplatz

Der Marktplatz ist ein Plugin für Anzeigen unter Privatleuten und Gewerbe:
verkaufen, verschenken, tauschen, verleihen, suchen und Hilfe anbieten. Er
beruht vollständig auf Matrix. Eine Verbindung zu bestehenden Anzeigenportalen
besteht nicht.

## Aufbau in Matrix

| Teil | Umsetzung |
| --- | --- |
| Markt | Tafel des Plugins, offen oder nur auf Einladung |
| Anzeige | Karte `listing` auf der Tafel, bis zu 12 Bilder |
| Anfrage | eigenes verschlüsseltes Gespräch zu zweit je Person und Anzeige |
| Bezug zur Anzeige | `about` mit `board`, `key` und `owner`, für den Server lesbar |
| Stand der Anzeige | Karte `intro`, erste verschlüsselte Nachricht des Gesprächs |
| Preis oder Leihzeitraum | Karte `offer`, beantwortet mit `answer` |
| Übergabe | Karte `meet`, beantwortet mit `answer` |
| Abschluss | Karte `handover` von beiden Seiten |
| Vorführen | Videoanruf im Gespräch, ohne Austausch einer Telefonnummer |

Eine Anzeige trägt eine zufällige Kennung (`key`), die nur zusammen mit dem
Absender gilt. Beim erneuten Einstellen entsteht eine neue Karte mit derselben
Kennung, sodass laufende Gespräche ihre Anzeige wiederfinden. Trägt eine fremde
Karte dieselbe Kennung, gilt sie als andere Anzeige.

Anzeigen gelten 60 Tage. Danach blendet Simul sie aus; auf dem Server bleiben
sie, bis der Absender sie entfernt.

## Suche

Gesucht wird auf dem Gerät über die geladenen Karten. Weder der Server noch
andere Mitglieder erfahren Suchbegriffe, Filter, Suchaufträge oder den eigenen
Ort. Für den Umkreis dient die Luftlinie zwischen den Mitten der
Postleitzahlgebiete; die Ortsdaten für Deutschland, Österreich und die Schweiz
sind enthalten (Herkunft in `NOTICE`).

Suchaufträge werden geprüft, solange Simul läuft. Jeder Treffer wird einmal
gemeldet. Zu einem Gesuch schlägt Simul passende Angebote vor und umgekehrt.
Maßgeblich sind gemeinsame Wörter im Titel, Kategorie, Preis und Entfernung.

## Sichtbarkeit

| Angabe | Offener Markt | Nur auf Einladung |
| --- | --- | --- |
| Anzeige, Name, Matrix-ID, Postleitzahlgebiet | jeder | Mitglieder |
| Beginn eines Gesprächs und Kennung der Anzeige | beide und der Server | beide und der Server |
| Inhalt des Gesprächs | beide | beide |

In Märkten nur auf Einladung können spätere Mitglieder ältere Anzeigen nicht
entschlüsseln. Diese erscheinen für sie erst nach erneutem Einstellen.

Vor dem Veröffentlichen weist Simul auf Telefonnummern, E-Mail-Adressen, IBANs
und genaue Anschriften im Text hin.

## Schutz vor Betrug

Eingehende Nachrichten werden auf dem Gerät mit bekannten Mustern verglichen,
etwa vorgetäuschten Kurierdiensten, Abfragen von Bestätigungscodes und
Zahlungswegen ohne Käuferschutz. Ein Treffer führt zu einem Hinweis und nicht zu
einer Sperre. Die Muster erkennen nicht jeden Versuch und können harmlose
Nachrichten treffen.

Öffentliche Bewertungen von Personen gibt es nicht. Ohne zentrale Stelle ließen
sie sich mit Zweitkonten beliebig fälschen. Die Bestätigung der Übergabe bleibt
deshalb im Gespräch der Beteiligten.

## Aufsicht

Wer einen Markt eröffnet, kann fremde Anzeigen entfernen. Melden geht an den
Betreiber des eigenen Servers, Blockieren wirkt auf Anzeigen und Gespräche.

## Grenzen

- Simul wickelt keine Zahlungen ab und bietet keinen Käuferschutz.
- Je Tafel lädt Simul höchstens 15 Abschnitte selbst nach, Älteres auf Wunsch.
  Sehr große Märkte sind damit nicht vollständig durchsuchbar.
- Gelöschte Anzeigen können andere vorher kopiert haben.
