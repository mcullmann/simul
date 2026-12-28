# Ton: Mischer, Auswahl beim Teilen, Tasten

Drei Dinge lassen sich getrennt regeln: wie laut die Stimmen im Anruf sind, wie
laut andere Programme sind, und wessen Ton beim Teilen des Bildschirms mitgeht.
Beide Funktionen („Ton-Mischer“ und „Ton beim Teilen auswählen“) sind unter
`Einstellungen > Schnellzugriff` einzeln abschaltbar. Eingeschaltet stehen sie
in der Anrufleiste, der Mischer außerdem im Menü. Zusätzlich kann jede eine
Taste bekommen.

## Was auf welchem System geht

| | Linux | Windows | macOS | Android, iOS |
| --- | --- | --- | --- | --- |
| Lautstärke des Anrufs | ja | ja | ja | ja |
| Lautstärke anderer Programme | ja | ja | nein | nein |
| Programme beim Teilen auswählen | ja | nur über die Fensterauswahl | nein | nein |
| Lautstärke Einzelner im Anruf | ja | ja | ja | ja |
| Sprechtaste | ja | ja | nein | nein |
| Tasten in anderen Programmen | X11, XWayland | ja | nein | nein |

Sprachkanäle, Sprechtaste und Lautstärke je Person: siehe
[sprachkanaele.md](sprachkanaele.md).

Der Anruf selbst geht nie mit dem geteilten Ton hinaus.

## Aufbau

- `lib/src/sound/`: Schnittstelle `SoundMixer`, Mischer und Auswahl.
- `lib/src/shortcuts/`: Tasten. `QuickAction.global` trennt, was überall wirkt,
  von dem, was nur in Simul gilt.
- `linux/runner/audio_mixer.cc`: spricht über libpulse mit PulseAudio oder
  PipeWire.
- `linux/runner/hotkeys.cc`: `XGrabKey` über eine eigene Verbindung zum
  X-Server.
- `windows/runner/audio_mixer.cpp`: Lautstärke je Programm (WASAPI-Sitzungen).

## Auswahl beim Teilen unter Linux

Die Aufnahme von flutter_webrtc greift stets den Standard-Lautsprecher ab, also
auch die Stimmen des Anrufs. Simul legt deshalb für die Dauer des Teilens ein
stummes Ausgabegerät `simul_share_<Prozessnummer>` an, kopiert nur die Tonströme
der gewählten Programme dorthin und hängt die Aufnahme um. Erst danach wird die
Tonspur gesendet. Gelingt das Umhängen nicht, wird nichts geteilt.

Die Kopie entsteht hinter dem Lautstärkeregler des Programms. Damit leiser
stellen nur den eigenen Rechner betrifft, hebt Simul sie wieder an, höchstens
um 30 dB. Unter rund 30 % Lautstärke wird ein Programm daher auch für die
anderen leiser, stummgeschaltet ist es für alle stumm.

Hinterlässt ein Absturz das Ausgabegerät, entfernt es der nächste Start.
