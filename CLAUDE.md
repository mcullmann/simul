# Matrix-Client

Eigener Matrix-Client fuer Windows, Linux, macOS, Android und iOS.
Ziel und Funktionsumfang: siehe SPEC.md (verbindlich).

## Regeln
- Nichts direkt auf main oder dev pushen; jede Aenderung ueber einen eigenen Branch und PR gegen dev.
- Keine neuen Abhaengigkeiten ohne Rueckfrage.
- Nur Testdaten: Tests laufen ausschliesslich gegen den lokalen Testserver, nie gegen echte Konten.
- Keine Geheimnisse im Code, in Logs oder in Prompts.
- Jede Rueckfrage an den Maintainer auch per Matrix zustellen: Skill rueckfrage-matrix (Eingehendes: Skill matrix-post), Doku docs/rueckfragen.md.
- Beweis verlangen: Befehl und Ausgabe zeigen, wenn etwas als fertig gemeldet wird.

## Umgebung (eigener Entwicklungsrechner, Debian 13)
- Rust ueber rustup, Flutter stable unter ~/development/flutter (Linux-Desktop aktiv).
- Lokaler Matrix-Testserver (Conduit, ohne Federation): http://127.0.0.1:6167, Servername matrix.test.
  Registrierung nur mit Token aus /opt/matrix-test/.env (der Maintainer traegt ihn bei Bedarf selbst ein).
- Kein Android-SDK installiert (Lizenzen noch nicht bestaetigt).

## Befehle
- Testserver (nur wo Docker laeuft, z. B. Cloud und CI): scripts/testserver.sh start|stop
- Anruf-Testumgebung (Synapse, LiveKit, Test-Zugangsdienst; nur wo Docker laeuft): scripts/calltest.sh start|stop
  Der Ende-zu-Ende-Test fuer Anrufe braucht zusaetzlich einen Tondienst (PulseAudio oder PipeWire).
- Tests Kern: (cd rust && cargo test)
- Funkwege des Notfall-Betriebs (nur mit zwei Gegenstellen): siehe docs/notfall-uebertragung.md
- Tests Oberflaeche: flutter test
- Tests Ende-zu-Ende: scripts/e2e.sh (ohne Bildschirm: xvfb-run -a davor; mit Zeitgrenze je Datei, einzelne Dateien als Argument)
- Verein mit drei gleichzeitigen Konten: scripts/club-trio.sh (braucht scripts/calltest.sh start, laeuft nicht in der CI)
- Pruefungen wie in der CI: (cd rust && cargo fmt --check && cargo clippy --all-targets -- -D warnings); dart format --output=none --set-exit-if-changed lib test integration_test; flutter analyze
- Build Linux: flutter build linux --release (braucht libsecret-1-dev, libjsoncpp-dev, libgstreamer1.0-dev, libgstreamer-plugins-base1.0-dev und libpulse-dev)
- Schnittstelle Rust/Dart neu erzeugen: flutter_rust_bridge_codegen generate (Version 2.13.0)
- Testserver mit Registrierungstoken (Entwicklungsrechner): Token steht in MESSENGER_TEST_REGISTRATION_TOKEN; der Maintainer setzt die Variable selbst.

## Git
- main aendert nur der Maintainer. dev ist der Integrations-Branch. Arbeit auf feat/* oder fix/*, PR gegen dev.
- Erst Test, dann Code. Fertig heisst: Tests gruen.
