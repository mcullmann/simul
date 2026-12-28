import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Rand um den Code in Modulen. Ohne ihn finden ihn viele Kameras nicht.
const _quiet = 4;

QrImage qrImage(String data) => QrImage(
  QrCode(
    payload: QrPayload.fromTypedData(Uint8List.fromList(utf8.encode(data))),
    // Stufe M verlangt die Norm für Überweisungen.
    errorCorrectLevel: QrErrorCorrectLevel.medium,
  ),
);

/// Ein QR-Code. Immer schwarz auf weiß, auch in dunklen Skins: Sonst lesen
/// ihn manche Banking-Apps nicht.
class QrView extends StatelessWidget {
  const QrView({super.key, required this.data, this.size = 220});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR-Code',
    child: CustomPaint(
      size: Size.square(size),
      painter: _QrPainter(data, qrImage(data)),
    ),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data, this.image);

  final String data;
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) => _draw(canvas, size.width, image);

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}

void _draw(Canvas canvas, double size, QrImage image) {
  final count = image.moduleCount;
  final module = size / (count + 2 * _quiet);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, size, size),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  // Ohne Kantenglättung bleiben zwischen den Modulen keine hellen Fugen.
  final dark = Paint()
    ..color = const Color(0xFF000000)
    ..isAntiAlias = false;
  for (var row = 0; row < count; row++) {
    for (var col = 0; col < count; col++) {
      if (!image.isDark(row, col)) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          (col + _quiet) * module,
          (row + _quiet) * module,
          module,
          module,
        ),
        dark,
      );
    }
  }
}

/// Der Code als PNG, zum Speichern oder Weitergeben.
Future<Uint8List> qrPng(String data) async {
  final image = qrImage(data);
  // Ganze Pixel je Modul halten die Kanten scharf.
  final size = (image.moduleCount + 2 * _quiet) * 10;
  final recorder = ui.PictureRecorder();
  _draw(Canvas(recorder), size.toDouble(), image);
  final picture = recorder.endRecording();
  final rendered = await picture.toImage(size, size);
  final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
  rendered.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}
