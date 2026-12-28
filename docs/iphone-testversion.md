# iPhone-Testversion ohne Entwicklerkonto

## Gegenstand

iOS führt nur signierte Anwendungen aus. Die CI erzeugt daher eine
unsignierte IPA-Datei, die der Tester mit einer eigenen, kostenlosen Apple-ID
signiert und installiert. Das Projekt benötigt dafür weder ein Zertifikat noch
Zugangsdaten.

## Bezug der Datei

Veröffentlichte Testversionen enthalten die Datei ohne Anmeldung unter
<https://github.com/mcullmann/simul/releases/latest>. Zwischenstände:

Der CI-Job „Build macos-ios“ stellt die Datei nach jedem erfolgreichen Lauf 14
Tage lang als Artefakt `iphone-testversion` bereit (GitHub, Reiter „Actions“,
jeweiliger Lauf, Abschnitt „Artifacts“). GitHub liefert ein ZIP-Archiv, das die
IPA-Datei enthält.

## Installation mit Sideloadly

Voraussetzungen: iPhone ab iOS 15, USB-Kabel, Rechner mit Windows (empfohlen ab
Version 10) oder macOS.

1. Unter Windows iTunes und iCloud in der Web-Fassung von Apple installieren.
   Die Fassungen aus dem Microsoft Store sind laut Hersteller ungeeignet.
2. Sideloadly von <https://sideloadly.io> installieren.
3. iPhone verbinden, entsperren und „Vertrauen“ bestätigen.
4. IPA-Datei in Sideloadly ziehen, Apple-ID eintragen, „Start“ wählen.
5. Auf dem iPhone unter „Einstellungen > Allgemein > VPN und
   Geräteverwaltung“ der eigenen Apple-ID vertrauen.
6. Ab iOS 16 unter „Einstellungen > Datenschutz & Sicherheit“ den
   Entwicklermodus einschalten. Das iPhone startet dabei neu.

## Grenzen

- Die Signatur einer kostenlosen Apple-ID gilt 7 Tage. Danach ist die
  Installation zu wiederholen [1].
- Je Gerät sind höchstens 3 so installierte Anwendungen möglich [1].
- Benachrichtigungen bei geschlossener App sind in Simul nicht umgesetzt.

## Sicherheit

Sideloadly ist ein Programm eines Drittanbieters und verlangt Apple-ID und
Passwort. Nach Angabe des Herstellers werden beide nur an Apple übertragen [2];
unabhängig geprüft wurde dies hier nicht. Empfohlen wird eine gesonderte
Apple-ID, die ausschließlich dem Testen dient.

## Prüfstand

Die CI belegt, dass die Anwendung für iOS übersetzt und vollständig verpackt
wird. Installation und Betrieb auf einem iPhone sind nicht geprüft.

## Quellen

1. Apple, Choosing a Membership, <https://developer.apple.com/support/compare-memberships>, abgerufen am 24.12.2026.
2. Sideloadly, FAQ, <https://sideloadly.io/faq.html>, abgerufen am 24.12.2026.
