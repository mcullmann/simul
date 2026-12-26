# Marktplatz

Der Marktplatz ist ein Plugin für Anzeigen unter Privatleuten und Gewerbe:
verkaufen, verschenken, tauschen, verleihen, suchen und Hilfe anbieten. Er
beruht vollständig auf Matrix. Eine Verbindung zu bestehenden Anzeigenportalen
besteht nicht.

## Aufbau in Matrix

| Teil | Umsetzung |
| --- | --- |
| Markt | Tafel des Plugins: öffentlich, auf Anfrage oder nur auf Einladung |
| Anzeige | Karte `listing` auf der Tafel, bis zu 12 Bilder |
| Anfrage | eigenes verschlüsseltes Gespräch zu zweit |
| Bezug zur Anzeige | Karte `intro`, erste verschlüsselte Nachricht; sie nennt bis zu 20 Anzeigen derselben Person und deren damaligen Stand |
| Meldung | Karte `report` in einem Gespräch mit der Aufsicht des Marktes |
| Preis oder Leihzeitraum | Karte `offer`, beantwortet mit `answer` |
| Übergabe | Karte `meet`, beantwortet mit `answer` |
| Abschluss | Karte `handover` von beiden Seiten |
| Vorführen | Videoanruf im Gespräch, ohne Austausch einer Telefonnummer |

Eine Anzeige trägt eine zufällige Kennung (`key`), die nur zusammen mit dem
Absender gilt. Raumangaben eines Gesprächs enthalten nur eine zufällige Kennung.
Beim erneuten Einstellen entsteht eine neue Karte mit derselben
Kennung, sodass laufende Gespräche ihre Anzeige wiederfinden. Trägt eine fremde
Karte dieselbe Kennung, gilt sie als andere Anzeige.

Anzeigen gelten 60 Tage ab der Zeit, zu der sie eingestellt wurden; eine spätere
Angabe in der Karte bleibt wirkungslos. Danach blendet Simul sie aus. Ist das Gerät
des Absenders in Betrieb, löscht es Karten, die der Server vor mehr als 65 Tagen
erhalten hat. Maßgeblich ist allein die Serverzeit, begrenzt durch die jüngste Karte
aller Märkte, damit eine falsch gehende Geräteuhr keine laufende Anzeige trifft. In
Märkten ohne neue Anzeigen verzögert sich das Löschen entsprechend. Ein Fehlschlag
wird frühestens nach fünf Minuten wiederholt.

Beim Bearbeiten einer Matrix-Nachricht bleiben Kennung und Zeitpunkt erhalten.
Vorschläge, Antworten, Bestätigungen und erste Karten verlieren deshalb ihre
Gültigkeit, sobald sie bearbeitet sind; andernfalls ließe sich eine Absage
nachträglich in eine Zusage verwandeln.

Zeilen zu Antworten und Bestätigungen bildet Simul aus dem geprüften Stand des
Gesprächs, nicht aus dem mitgesendeten Text. Andernfalls könnte eine veränderte
Gegenstelle vorgebliche Auskünfte von Simul anzeigen lassen.

Angenommene Übergaben und Leihzeiträume lassen sich als Kalenderdatei (RFC 5545)
speichern. Der Eintrag enthält den Titel der Anzeige sowie Zeit und Ort, nicht aber
Name oder Matrix-ID des Gegenübers. Bilder können aus einem verbundenen Immich
stammen (`docs/externe-dienste.md`).

## Suche

Gesucht wird auf dem Gerät über die geladenen Karten. Weder der Server noch
andere Mitglieder erfahren Suchbegriffe, Filter, Suchaufträge oder den eigenen
Ort. Für den Umkreis dient die Luftlinie zwischen den Mitten der
Postleitzahlgebiete; die Ortsdaten für Deutschland, Österreich und die Schweiz
sind enthalten (Herkunft in `NOTICE`).

Die Suche vergleicht Wortstämme ohne Umlaute und kennt eine kleine Liste
gleichbedeutender Wörter. Ab fünf Buchstaben ist ein Tippfehler zulässig; solche
Treffer stehen hinter den genauen und lösen keinen Suchauftrag aus.

Beim Aufgeben schlägt Simul aus dem Titel eine Kategorie vor und nennt bei
mindestens vier ähnlichen Anzeigen die mittlere Hälfte ihrer Preise. Beides beruht
allein auf den geladenen Karten.

Verfolgte Personen, gemerkte Anzeigen und Entwürfe liegen nur auf dem Gerät. Eine
Preissenkung wird gemeldet, wenn der Preis unter dem niedrigsten zuvor gemeldeten
liegt.

Suchaufträge werden geprüft, solange Simul läuft. Jeder Treffer wird einmal
gemeldet. Zu einem Gesuch schlägt Simul passende Angebote vor und umgekehrt.
Maßgeblich sind gemeinsame Wörter im Titel, Kategorie, Preis und Entfernung.

## Sichtbarkeit

| Angabe | Öffentlicher Markt | Auf Anfrage, nur auf Einladung |
| --- | --- | --- |
| Anzeige, Name, Matrix-ID, Postleitzahlgebiet | jeder | Mitglieder |
| Beginn eines Gesprächs | beide und der Server | beide und der Server |
| Anzeige, um die es im Gespräch geht | beide | beide |
| Inhalt des Gesprächs | beide | beide |

Auf Wunsch entfällt die Postleitzahl, dann steht nur der Ortsname in der Anzeige.
Geschieht das nachträglich, stellt Simul die Anzeige neu ein und entfernt die alte.
Beim Löschen entfernt Simul auch sämtliche Bearbeitungen, die auf dem Server als
eigene Ereignisse vorliegen. Hochgeladene Bilddateien kann ein Client nicht vom
Server entfernen; in verschlüsselten Märkten sind sie ohne Schlüssel unlesbar.

In verschlüsselten Märkten können spätere Mitglieder ältere Anzeigen nicht
entschlüsseln. Diese erscheinen für sie erst nach erneutem Einstellen.

Vor dem Veröffentlichen weist Simul auf Telefonnummern, E-Mail-Adressen, IBANs
und genaue Anschriften im Text hin.

## Schutz vor Betrug

Eingehende Nachrichten werden auf dem Gerät mit bekannten Mustern verglichen,
etwa vorgetäuschten Kurierdiensten, Abfragen von Bestätigungscodes und
Zahlungswegen ohne Käuferschutz. Ein Treffer führt zu einem Hinweis und nicht zu
einer Sperre. Die Muster erkennen nicht jeden Versuch und können harmlose
Nachrichten treffen. Eine Nachricht wird vollständig geprüft. Treffen mehrere
Nachrichten zugleich ein, erhält der Marktplatz jedoch nur die jüngste, sodass eine
auffällige davor ohne Hinweis bleiben kann.

Öffentliche Bewertungen von Personen gibt es nicht. Ohne zentrale Stelle ließen
sie sich mit Zweitkonten beliebig fälschen. Die Bestätigung der Übergabe bleibt
deshalb im Gespräch der Beteiligten.

## Aufsicht

Wer einen Markt eröffnet, kann fremde Anzeigen entfernen und Personen ausschließen.
Eine Meldung geht wahlweise an diese Aufsicht oder an den Betreiber des eigenen
Servers; letzterer kann Anzeigen verschlüsselter Märkte nicht lesen. Eine
empfangene Meldung zeigt Simul nur an, wenn das eigene Konto den betreffenden Markt
beaufsichtigt, und nur mit Gründen aus einer festen Liste. Blockieren wirkt auf Anzeigen und Gespräche.

## Grenzen

- Simul wickelt keine Zahlungen ab und bietet keinen Käuferschutz.
- Je Tafel lädt Simul höchstens 15 Abschnitte selbst nach, Älteres auf Wunsch.
  Sehr große Märkte sind damit nicht vollständig durchsuchbar.
- Gelöschte Anzeigen können andere vorher kopiert haben.
