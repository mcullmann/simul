import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:qr/qr.dart';

/// Ein Prüfwert über [parts]. Wer ihn nennt, meint genau diesen Inhalt und
/// nicht, was jemand später daraus macht.
String contentMark(List<Object?> parts) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          for (final part in parts)
            part is DateTime ? part.millisecondsSinceEpoch : part,
        ]),
      ),
    )
    .toString()
    .substring(0, 32);

/// [text] als QR-Code: Zeilen von oben, `true` ist dunkel. Der nötige weiße Rand
/// von vier Feldern kommt beim Zeichnen dazu.
List<List<bool>> qrCode(String text) {
  final image = QrImage(
    QrCode(
      payload: QrPayload.fromTypedData(Uint8List.fromList(utf8.encode(text))),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    ),
  );
  return [
    for (var row = 0; row < image.moduleCount; row++)
      [
        for (var column = 0; column < image.moduleCount; column++)
          image.isDark(row, column),
      ],
  ];
}
