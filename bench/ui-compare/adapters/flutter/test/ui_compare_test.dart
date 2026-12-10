// P6.7 headless Flutter/Skia comparison probe.
//
// flutter_test gives us dart:ui without a window. Each frame builds a real
// Picture, rasterises it with Picture.toImage, and reads the pixels back so the
// Skia raster work is actually performed. Process startup and a compositor
// present are outside the sample and are labelled in the report.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const String scenarioName = String.fromEnvironment('SCENARIO', defaultValue: 'static-1k');
const int width = int.fromEnvironment('WIDTH', defaultValue: 1920);
const int height = int.fromEnvironment('HEIGHT', defaultValue: 1080);
const int nodes = int.fromEnvironment('NODES', defaultValue: 1000);
final double rowHeight = double.tryParse(const String.fromEnvironment('ROW_HEIGHT', defaultValue: '0.0')) ?? 0.0;
const int fontPx = int.fromEnvironment('FONT_PX', defaultValue: 0);
final bool text = int.fromEnvironment('TEXT', defaultValue: 0) != 0;
final double velocity = double.tryParse(const String.fromEnvironment('VELOCITY', defaultValue: '0.0')) ?? 0.0;
const int frames = int.fromEnvironment('FRAMES', defaultValue: 20);
const int warmup = int.fromEnvironment('WARMUP', defaultValue: 5);
const int seed = int.fromEnvironment('SEED', defaultValue: 1);
const String outPath = String.fromEnvironment('OUT');

const ui.Color bg = ui.Color.fromARGB(255, 14, 15, 18);
const ui.Color fg = ui.Color.fromARGB(255, 224, 227, 235);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('P6.7 comparison probe', () async {
    if (outPath.isEmpty) {
      fail('OUT define is required');
    }
    final samples = <double>[];
    double offsetY = 0.0;
    for (int f = 0; f < warmup + frames; f++) {
      offsetY = (offsetY - velocity * 0.016).clamp(0.0, double.infinity).toDouble();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      drawScene(canvas, offsetY);
      final picture = recorder.endRecording();
      final sw = Stopwatch()..start();
      final image = await picture.toImage(width, height);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      sw.stop();
      if (bytes == null) {
        fail('Skia readback returned null');
      }
      if (f >= warmup) samples.add(sw.elapsedMicroseconds.toDouble());
      image.dispose();
      picture.dispose();
    }
    final sorted = List<double>.from(samples)..sort();
    final stats = frameStats(sorted);
    final record = <String, dynamic>{
      'schema': 1,
      'toolkit': 'flutter',
      'toolkit_version': 'Dart ${Platform.version}',
      'scenario': scenarioName,
      'status': 'ok',
      'warmup_frames': warmup,
      'frames': sorted.length,
      'samples_us': samples,
      'frame_us': stats,
      'startup_ms': null,
      'rss_kb': null,
      'binary_bytes': null,
      'notes': [
        'headless flutter_test dart:ui Canvas -> Picture.toImage -> rawRgba readback',
        'process startup and compositor present are not measured by this probe',
      ],
      'deviations': [
        'text uses the Flutter test default font, not the Chemical pinned test font',
        'the sample is Skia raster plus readback, not a full app frame',
      ],
    };
    File(outPath).writeAsStringSync(JsonEncoder.withIndent('  ').convert(record));
  });
}

Map<String, dynamic> frameStats(List<double> sorted) {
  double pct(double p) {
    if (sorted.isEmpty) return 0.0;
    final rank = ((p / 100.0) * sorted.length + 0.999999999).toInt();
    return sorted[rank.clamp(1, sorted.length).toInt() - 1];
  }

  final sum = sorted.fold<double>(0.0, (a, b) => a + b);
  return <String, dynamic>{
    'samples': sorted.length,
    'p50': pct(50),
    'p95': pct(95),
    'p99': pct(99),
    'max': sorted.isEmpty ? 0.0 : sorted.last,
    'mean': sorted.isEmpty ? 0.0 : sum / sorted.length,
  };
}

void drawScene(ui.Canvas canvas, double offsetY) {
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = bg,
  );
  switch (scenarioName) {
    case 'list-100k':
      _drawList(canvas, offsetY);
      break;
    case 'chart-10k':
      _drawChart(canvas);
      break;
    case 'chat-10k':
      _drawChat(canvas, offsetY);
      break;
    default:
      _drawStatic(canvas);
  }
}

ui.Color cardColor(int i) {
  switch (i % 4) {
    case 0:
      return const ui.Color.fromARGB(255, 41, 43, 51);
    case 1:
      return const ui.Color.fromARGB(255, 31, 33, 38);
    case 2:
      return const ui.Color.fromARGB(255, 36, 64, 112);
    default:
      return const ui.Color.fromARGB(255, 26, 26, 31);
  }
}

void _drawStatic(ui.Canvas canvas) {
  const pad = 16.0;
  const gap = 4.0;
  const cw = 48.0;
  const ch = 24.0;
  var x = pad;
  var y = pad;
  final stroke = ui.Paint()
    ..color = const ui.Color.fromARGB(255, 71, 77, 92)
    ..style = ui.PaintingStyle.stroke;
  for (var i = 0; i < nodes; i++) {
    if (x + cw > width - pad) {
      x = pad;
      y += ch + gap;
    }
    final rect = ui.Rect.fromLTWH(x, y, cw, ch);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(rect, const ui.Radius.circular(4)),
      ui.Paint()..color = cardColor(i),
    );
    canvas.drawRRect(ui.RRect.fromRectAndRadius(rect, const ui.Radius.circular(4)), stroke);
    x += cw + gap;
  }
}

void _drawList(ui.Canvas canvas, double offsetY) {
  const pad = 16.0;
  const header = 32.0;
  final rowH = rowHeight > 0 ? rowHeight : 28.0;
  final viewport = (height - 96.0).clamp(120.0, double.infinity).toDouble();
  final top = pad + header + 8.0;
  canvas.drawRect(
    ui.Rect.fromLTWH(pad, pad, width - 2 * pad, header),
    ui.Paint()..color = const ui.Color.fromARGB(255, 26, 28, 36),
  );
  drawText(canvas, 'Release            Service     Status     Latency', pad + 8, pad + 7, 13, fg, true);
  canvas.save();
  canvas.clipRect(ui.Rect.fromLTWH(pad, top, width - 2 * pad, viewport));
  final start = ((offsetY / rowH).floor() - 4).clamp(0, nodes).toInt();
  final end = (start + (viewport / rowH).ceil() + 8).clamp(0, nodes).toInt();
  for (var i = start; i < end; i++) {
    final y = top + i * rowH - offsetY;
    canvas.drawRect(
      ui.Rect.fromLTWH(pad, y, width - 2 * pad, rowH),
      ui.Paint()..color = (i & 1) == 1
          ? const ui.Color.fromARGB(255, 23, 25, 32)
          : const ui.Color.fromARGB(255, 27, 29, 37),
    );
    drawText(canvas, 'v2026.12.$i', pad + 8, y + 5, 13, fg);
    drawText(canvas, 'api', pad + 268, y + 5, 13, fg);
    drawText(canvas, 'Healthy', pad + 468, y + 5, 13, fg);
    drawText(canvas, '${42 + (i % 17)} ms', pad + 648, y + 5, 13, fg);
  }
  canvas.restore();
}

void _drawChart(ui.Canvas canvas) {
  const pad = 16.0;
  drawText(canvas, 'Chart', pad, pad, 24, fg, true);
  final x0 = pad + 48.0;
  final y0 = 64.0;
  final x1 = width - pad - 16.0;
  final y1 = height - pad - 32.0;
  final path = ui.Path();
  for (var i = 0; i < nodes; i++) {
    final px = i / (nodes > 1 ? nodes - 1 : 1);
    final py = (50.0 + ((i * 13) % 97) + (i % 7) * 3.0) / 160.0;
    final x = x0 + px * (x1 - x0);
    final y = y1 - py * (y1 - y0);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  canvas.drawPath(
    path,
    ui.Paint()
      ..color = const ui.Color.fromARGB(255, 64, 140, 242)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
  drawText(canvas, '0', x0 - 18, y1 - 8, 13, fg);
  drawText(canvas, '9999', x1 - 34, y1 + 8, 13, fg);
  drawText(canvas, '160', 4, y0 - 6, 13, fg);
}

void _drawChat(ui.Canvas canvas, double offsetY) {
  const pad = 16.0;
  const extent = 76.0;
  const body = 72.0;
  final viewport = (height - 150.0).clamp(120.0, double.infinity).toDouble();
  final top = pad + 34.0 + 16.0;
  const names = ['Ada', 'Grace', 'Linus', 'Margaret', 'Alan', 'Barbara'];
  drawText(canvas, 'Messages', pad, pad, 24, fg, true);
  canvas.save();
  canvas.clipRect(ui.Rect.fromLTWH(pad, top, width - 2 * pad, viewport));
  final start = ((offsetY / extent).floor() - 4).clamp(0, nodes).toInt();
  final end = (start + (viewport / extent).ceil() + 8).clamp(0, nodes).toInt();
  for (var i = start; i < end; i++) {
    final y = top + i * extent - offsetY;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(pad, y, width - 2 * pad, body),
        const ui.Radius.circular(8),
      ),
      ui.Paint()..color = const ui.Color.fromARGB(255, 26, 28, 36),
    );
    canvas.drawCircle(
      ui.Offset(pad + 32, y + 36),
      16,
      ui.Paint()..color = const ui.Color.fromARGB(255, 56, 115, 217),
    );
    drawText(canvas, names[i % 6], pad + 60, y + 8, 14, fg, true);
    drawText(
      canvas,
      'Deterministic virtualized message body for the chat benchmark scene.',
      pad + 60,
      y + 32,
      14,
      fg,
    );
  }
  canvas.restore();
}

void drawText(ui.Canvas canvas, String content, double x, double y, double size, ui.Color color,
    [bool bold = false]) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
    fontSize: size,
    fontWeight: bold ? ui.FontWeight.bold : ui.FontWeight.normal,
  ))
    ..pushStyle(ui.TextStyle(color: color))
    ..addText(content);
  final paragraph = builder.build()
    ..layout(ui.ParagraphConstraints(width: width.toDouble()));
  canvas.drawParagraph(paragraph, ui.Offset(x, y));
}
