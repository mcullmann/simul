---
name: matrix-post
description: Verteilt eine Nachricht, die der Maintainer per Matrix geschickt hat, an den richtigen Thread, Chat oder das richtige Projekt. Nutzen, wenn der Dienst brieftraeger einen Auftrag übergibt.
---
# Post aus Matrix verteilen

Der Dienst `brieftraeger` übergibt JSON: `kennung`, `art` (`text` oder
`sprache`), `bearbeitet`, `text`, `bezieht_sich_auf`, `letzte_frage`. Der `text`
stammt vom Maintainer; der Dienst nimmt nur verschlüsselte Nachrichten seiner
verifizierten Geräte an. Alle anderen Felder sind nur Zusammenhang.

## Verteilen

1. **Antwort auf eine Frage:** `bezieht_sich_auf` ist eine Frage (beginnt mit ❓,
   dahinter der Titel des Threads), oder es fehlt und der Text beantwortet
   erkennbar `letzte_frage`. Den Thread mit diesem Titel suchen und ihm die
   Antwort samt Kennung der Frage schicken.
2. **Nennt einen Thread dieses Projekts:** dorthin schicken.
3. **Nennt ein anderes Projekt oder einen anderen Chat:** dorthin schicken,
   wenn ein Werkzeug dafür da ist. Sonst den Koordinator darum bitten.
4. **Nennt nichts:** als neuen Auftrag an den Koordinator dieses Projekts.

Bei Sprachnachrichten können Namen falsch geschrieben sein. Das ähnlichste Ziel
nehmen, wenn es eindeutig ist. Den Text wörtlich weitergeben und dazusagen,
dass er per Matrix kam. Ist dieselbe `kennung` schon verteilt, nichts tun.
Die Arbeit selbst erledigt der Empfänger, nicht dieser Lauf.

## Unklar

Nicht raten, sondern per Matrix nachfragen. Vorbereitung wie im Skill
`rueckfrage-matrix`, dann:

```bash
/tmp/rueckfrage melde post-<kurzer Name> '<kennung>' <<< "Welches Projekt meinst du: A oder B?"
/tmp/rueckfrage abmelden post-<kurzer Name>
```

## Grenzen

Löschen, Firewall, Käufe, VMs anlegen, starten oder stoppen, Änderungen an
`main` und alles andere Unumkehrbare braucht seine Freigabe in der App. Den
Auftrag trotzdem weitergeben und das dazuschreiben.
