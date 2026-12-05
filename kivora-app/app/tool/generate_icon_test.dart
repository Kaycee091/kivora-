// Generates the Kivora launcher icon artwork (the white "K" mark on Kivora
// teal) as PNG files for flutter_launcher_icons.
//
// Run from the app folder:  flutter test tool/generate_icon_test.dart
// Then:                     dart run flutter_launcher_icons
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _teal = Color(0xFF0D9488);
const _size = 1024.0;

/// The "K": a vertical stem and two diagonal arms, drawn as polygons so the
/// mark does not depend on a font. [box] is the square the letter fills.
Path _kPath(Rect box) {
  final w = box.width;
  final h = box.height;
  Offset p(double x, double y) => Offset(box.left + x * w, box.top + y * h);
  final stem = Path()
    ..moveTo(p(0.0, 0.0).dx, p(0.0, 0.0).dy)
    ..lineTo(p(0.26, 0.0).dx, p(0.26, 0.0).dy)
    ..lineTo(p(0.26, 1.0).dx, p(0.26, 1.0).dy)
    ..lineTo(p(0.0, 1.0).dx, p(0.0, 1.0).dy)
    ..close();
  final upper = Path()
    ..moveTo(p(0.20, 0.62).dx, p(0.20, 0.62).dy)
    ..lineTo(p(0.70, 0.0).dx, p(0.70, 0.0).dy)
    ..lineTo(p(1.0, 0.0).dx, p(1.0, 0.0).dy)
    ..lineTo(p(0.38, 0.76).dx, p(0.38, 0.76).dy)
    ..close();
  final lower = Path()
    ..moveTo(p(0.40, 0.44).dx, p(0.40, 0.44).dy)
    ..lineTo(p(1.0, 1.0).dx, p(1.0, 1.0).dy)
    ..lineTo(p(0.68, 1.0).dx, p(0.68, 1.0).dy)
    ..lineTo(p(0.26, 0.68).dx, p(0.26, 0.68).dy)
    ..close();
  return Path.combine(PathOperation.union, Path.combine(PathOperation.union, stem, upper), lower);
}

Future<void> _write(String path, void Function(Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final image = await recorder.endRecording().toImage(_size.toInt(), _size.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  test('generate Kivora icon artwork', () async {
    final white = Paint()..color = Colors.white;

    // Full icon: teal rounded square with the K (legacy launchers, iOS, web).
    await _write('assets/icons/kivora_icon.png', (c) {
      c.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, _size, _size), const Radius.circular(_size * 0.22)),
        Paint()..color = _teal,
      );
      c.drawPath(_kPath(Rect.fromCenter(center: const Offset(_size / 2, _size / 2), width: 440, height: 560)), white);
    });

    // iOS: full square, no transparency (iOS applies its own corner mask).
    await _write('assets/icons/kivora_icon_ios.png', (c) {
      c.drawRect(const Rect.fromLTWH(0, 0, _size, _size), Paint()..color = _teal);
      c.drawPath(_kPath(Rect.fromCenter(center: const Offset(_size / 2, _size / 2), width: 440, height: 560)), white);
    });

    // Adaptive foreground: transparent, K inside the 66% safe zone.
    await _write('assets/icons/kivora_foreground.png', (c) {
      c.drawPath(_kPath(Rect.fromCenter(center: const Offset(_size / 2, _size / 2), width: 300, height: 380)), white);
    });

    expect(File('assets/icons/kivora_icon.png').existsSync(), isTrue);
    expect(File('assets/icons/kivora_foreground.png').existsSync(), isTrue);
  });
}
