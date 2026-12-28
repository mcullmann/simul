# Testversion erstellen

## Gegenstand

Artefakte der CI verlangen eine Anmeldung bei GitHub und verfallen nach 14 Tagen.
Zur Weitergabe dient deshalb eine Veröffentlichung („Release“) des Repositorys.
Sie ist ohne Anmeldung abrufbar und bleibt bestehen.

## Ablauf

1. Ein Tag nach dem Muster `testversion-JJJJ-MM-TT` auf einen Stand von `dev`
   setzen.
2. Die CI führt alle Prüfungen aus und baut alle Plattformen. Nur
   wenn alles gelingt, legt der Job „Testversion als Entwurf ablegen“ die Dateien
   samt Prüfsummen als Entwurf ab. Den Text liefert `docs/testversion.md`.
3. Der Maintainer prüft den Entwurf unter „Releases“ und veröffentlicht ihn.

Der Verweis <https://github.com/mcullmann/simul/releases/latest> führt stets zur
neuesten veröffentlichten Testversion.

## Umfang

Weitergegeben werden Windows, Linux und iPhone. Android und macOS baut die CI nur
zur Prüfung. Kommt Android hinzu, ist vorher ein fester Schlüssel nötig: Android
aktualisiert eine App nur, wenn die neue Fassung mit demselben signiert ist.

## Sicherheit

- Nur der Job, der die Dateien ablegt, besitzt Schreibrechte. In ihm laufen
  ausschließlich Actions von GitHub und Skripte dieses Repositorys.
- Die Windows-Fassung ist nicht mit einem anerkannten Zertifikat signiert. Windows
  warnt deshalb vor dem ersten Start. Zertifikate sind kostenpflichtig.

## Prüfstand

Installation und Betrieb der Dateien auf fremden Geräten sind nicht geprüft.
