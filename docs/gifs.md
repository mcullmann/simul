# GIFs, Sticker, Galerie und Kamera

## Suche

Die Suche nutzt den Dienst KLIPY und ist anfangs aus. Eingeschaltet
(`Einstellungen > Schnellzugriff > GIFs und Sticker`) steht sie im Plus-Menü
neben dem Eingabefeld. Zusätzlich öffnet sie eine Taste, anfangs `Strg+G`.

Nötig ist ein eigener Schlüssel. Er wird im KLIPY Partner Panel
(<https://partner.klipy.com>) mit „Add Platform“ erzeugt und in Simul unter
„KLIPY-Schlüssel“ eingetragen. Ein Testschlüssel erlaubt 100 Anfragen in der
Stunde. Der Schlüssel liegt im Schlüsselbund des Systems, nicht in den
Einstellungen, und Simul zeigt ihn nicht wieder an. KLIPY verlangt, dass er in
der Adresse der Anfrage steht. Fehlermeldungen nennen diese Adresse deshalb nie.

### Was KLIPY erfährt

| | an KLIPY |
| --- | --- |
| Suchworte, IP-Adresse, eigener Schlüssel | ja |
| Welche Vorschauen und welches GIF geladen werden | ja |
| Matrix-Konto, Chat, Empfänger | nein |

Simul lädt das gewählte GIF selbst und sendet es als eigene Datei, in
verschlüsselten Chats verschlüsselt. Wer es empfängt, hat mit KLIPY keinen
Kontakt. Angenommen werden nur Adressen auf `klipy.com`, Weiterleitungen nicht.

## Eigene Sticker

Unter „Eigene“ lassen sich PNG, GIF, WebP und JPEG bis 2 MB hinterlegen, auch
ohne Schlüssel. Sie liegen als Kopie in `stickers/` im Datenordner. Die Maße
stehen im Dateinamen. Sticker gehen als `m.sticker` hinaus.

## Galerie und Kamera

Unter Android und iOS bietet das Plus-Menü „Fotos und Videos“ und „Foto
aufnehmen“ (Paket `image_picker`). Simul sieht nur, was ausgewählt wird.
Beendet Android die App, während die Kamera offen ist, geht das Foto verloren.

## Ungeprüft

- Der echte Dienst KLIPY. Die Tests nutzen einen nachgebauten Server nach der
  Beschreibung von KLIPY.
- Galerie und Kamera auf echten Handys.
- Anzeige der Sticker in anderen Programmen, etwa Element.
