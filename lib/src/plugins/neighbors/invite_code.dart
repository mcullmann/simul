import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Rand um den Code in Modulen. Ohne ihn finden ihn viele Kameras nicht.
const _quiet = 4;

QrImage _code(String data) => QrImage(
  QrCode(
    payload: QrPayload.fromTypedData(Uint8List.fromList(utf8.encode(data))),
    errorCorrectLevel: QrErrorCorrectLevel.medium,
  ),
);

Iterable<(int, int)> _dark(QrImage image) sync* {
  for (var row = 0; row < image.moduleCount; row++) {
    for (var column = 0; column < image.moduleCount; column++) {
      if (image.isDark(row, column)) yield (column + _quiet, row + _quiet);
    }
  }
}

/// Die Adresse einer Nachbarschaft als QR-Code, immer schwarz auf weiß.
class InviteCode extends StatelessWidget {
  const InviteCode({super.key, required this.data});

  final String data;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR-Code mit der Adresse',
    child: CustomPaint(size: const Size.square(200), painter: _Painter(data)),
  );
}

class _Painter extends CustomPainter {
  _Painter(this.data) : image = _code(data);

  final String data;
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final module = size.width / (image.moduleCount + 2 * _quiet);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final dark = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (final (x, y) in _dark(image)) {
      canvas.drawRect(
        Rect.fromLTWH(x * module, y * module, module, module),
        dark,
      );
    }
  }

  @override
  bool shouldRepaint(_Painter old) => old.data != data;
}

/// Ein Blatt A4 zum Ausdrucken. Den Namen der Nachbarschaft nennt es nicht: Im
/// Hausflur lesen auch andere mit.
String invitePoster(String address) {
  final image = _code(address);
  final count = image.moduleCount + 2 * _quiet;
  final modules = [for (final (x, y) in _dark(image)) 'M$x ${y}h1v1h-1z']
      .join();
  String line(double y, double size, String text, [String weight = '400']) =>
      '<text x="105" y="$y" font-size="$size" font-weight="$weight" '
      'text-anchor="middle">${const HtmlEscape().convert(text)}</text>';
  // Lange Adressen kleiner, damit sie auf das Blatt passen.
  final small = (300 / address.length).clamp(3.0, 7.0);
  return '<svg xmlns="http://www.w3.org/2000/svg" width="210mm" height="297mm" '
      'viewBox="0 0 210 297" font-family="sans-serif">'
      '<rect width="210" height="297" fill="#fff"/>'
      '${line(45, 13, 'Unsere Nachbarschaft', '700')}'
      '${line(60, 7, 'Hilfe, Pakete, Leihen und Hinweise,')}'
      '${line(70, 7, 'verschlüsselt und ohne Werbung.')}'
      '<svg x="50" y="85" width="110" height="110" '
      'viewBox="0 0 $count $count" shape-rendering="crispEdges">'
      '<path d="$modules"/></svg>'
      '${line(212, small, address, '700')}'
      '${line(230, 6, 'In Simul den Bereich Nachbarschaft öffnen, diese')}'
      '${line(239, 6, 'Adresse suchen und anfragen. Wir lassen dich herein.')}'
      '</svg>';
}
