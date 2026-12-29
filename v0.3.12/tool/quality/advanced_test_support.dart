// Independent visual-test support. These are real Flutter test-engine pixels,
// not physical display timing. No student records, network or native codec.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void advancedViewport(
  WidgetTester t, {
  bool narrow = false,
  bool reduced = false,
}) {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = narrow ? const Size(640, 1440) : const Size(792, 1760);
  t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
  if (narrow) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (reduced) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          reduceMotion: true,
        );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(t.view.reset);
}

Future<void> advancedCjk(WidgetTester t) async {
  final dir = Platform.environment['CJK_FONT_DIR'];
  if (dir == null) {
    if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null) {
      fail('Actual screenshot delivery requires CJK_FONT_DIR.');
    }
    return;
  }
  await t.runAsync(() async {
    final regular = File('$dir/NotoSansSC-Regular.otf').readAsBytesSync();
    final bold = File('$dir/NotoSansSC-Bold.otf').readAsBytesSync();
    for (final family in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
    ]) {
      await (FontLoader(family)
            ..addFont(Future.value(ByteData.sublistView(regular)))
            ..addFont(Future.value(ByteData.sublistView(bold))))
          .load();
    }
    final material = File(
      "${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf",
    );
    if (material.existsSync())
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(material.readAsBytesSync())),
          ))
          .load();
  });
}

// Actual raster from a RepaintBoundary in the Flutter test engine. Coordinates
// are logical dp because this captures at pixelRatio=1; PNGs use same geometry.
class AdvancedShot {
  const AdvancedShot(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;
  Color at(Offset dp) {
    final x = dp.dx.floor().clamp(0, width - 1).toInt();
    final y = dp.dy.floor().clamp(0, height - 1).toInt();
    final i = (y * width + x) * 4;
    return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
  }

  double get meanLuma => lumaOf(Offset(width / 2, height / 2));
  double lumaOf(Offset dp) => at(dp).computeLuminance();
  int changedIn(AdvancedShot other, Rect r, {int threshold = 8}) {
    assert(width == other.width && height == other.height);
    final left = r.left.ceil().clamp(0, width - 1).toInt();
    final right = r.right.floor().clamp(0, width).toInt();
    final top = r.top.ceil().clamp(0, height - 1).toInt();
    final bottom = r.bottom.floor().clamp(0, height).toInt();
    var n = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final i = (y * width + x) * 4;
        if ((rgba[i] - other.rgba[i]).abs() > threshold ||
            (rgba[i + 1] - other.rgba[i + 1]).abs() > threshold ||
            (rgba[i + 2] - other.rgba[i + 2]).abs() > threshold)
          n++;
      }
    }
    return n;
  }
}

/// Optional per-test isolation prevents two real suites using names such
/// as light-000.png from overwriting each other's evidence. The default
/// path is unchanged for older single-fixture invocations. A deterministic
/// suffix distinguishes descriptions that sanitize to the same text.
Directory? advancedCaptureDirectory(WidgetTester t) {
  final root = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
  if (root == null) return null;
  if (Platform.environment['RDFZ_CAPTURE_PER_TEST'] != '1') {
    return Directory(root);
  }
  final description = t.testDescription;
  var hash = 0x811c9dc5;
  for (final code in description.codeUnits) {
    hash = ((hash ^ code) * 0x01000193) & 0xffffffff;
  }
  var slug = description
      .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_')
      .replaceAll(RegExp(r'^[_\.]+|[_\.]+$'), '');
  if (slug.isEmpty) slug = 'actual';
  if (slug.length > 160) slug = slug.substring(0, 160);
  return Directory('$root/$slug-${hash.toRadixString(16).padLeft(8, '0')}');
}

/// Optional exact virtual-time metadata for original-speed review only.
/// It reflects the Flutter test binding's clock, never a device FPS claim.
/// Sample before runAsync/toImage so encoder work does not become UI delay.
String? advancedCaptureTimestamp(WidgetTester t) {
  if (Platform.environment['RDFZ_CAPTURE_TIMESTAMPS'] != '1') return null;
  return jsonEncode({
    'clock': 'flutter_test_binding_virtual',
    'virtual_us': t.binding.clock.now().microsecondsSinceEpoch,
    'test': t.testDescription,
  });
}

void advancedWriteCaptureTimestamp(File png, String? timestamp) {
  if (timestamp == null) return;
  File('${png.path}.capture.json').writeAsStringSync(timestamp);
}

Future<AdvancedShot> advancedShot(
  WidgetTester t,
  GlobalKey boundary, {
  String? name,
}) async {
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final sampleClock = advancedCaptureTimestamp(t);
  final shot = await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 1);
    try {
      final raw = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
      final out = AdvancedShot(
        im.width,
        im.height,
        Uint8List.fromList(
          raw!.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
        ),
      );
      final dir = advancedCaptureDirectory(t);
      if (dir != null && name != null) {
        final png = await im.toByteData(format: ui.ImageByteFormat.png);
        dir.createSync(recursive: true);
        final file = File('${dir.path}/$name.png');
        file.writeAsBytesSync(
          png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
        advancedWriteCaptureTimestamp(file, sampleClock);
      }
      return out;
    } finally {
      im.dispose();
    }
  });
  return shot!;
}

void expectSameRect(Rect a, Rect b, {double tolerance = 0.75, String? reason}) {
  expect(b.left, closeTo(a.left, tolerance), reason: reason);
  expect(b.top, closeTo(a.top, tolerance), reason: reason);
  expect(b.width, closeTo(a.width, tolerance), reason: reason);
  expect(b.height, closeTo(a.height, tolerance), reason: reason);
}

double contrastOf(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
}

Finder qaSemanticButton(String label) => find
    .byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.label == label &&
          w.properties.button == true,
    )
    .hitTestable();

Future<void> qaSettle(
  WidgetTester t, {
  Duration cap = const Duration(seconds: 4),
}) async {
  await t.pump();
  await t.pumpAndSettle(
    const Duration(milliseconds: 16),
    EnginePhase.sendSemanticsUpdate,
    cap,
  );
  expect(t.takeException(), isNull);
}

/// Fixed virtual frames; don't wait for a deliberate looping illustration.
Future<void> qaPumpSpan(WidgetTester t, Duration span, {int hz = 60}) async {
  final quantum = Duration(microseconds: (1000000 / hz).round());
  final frames = (span.inMicroseconds / quantum.inMicroseconds).ceil();
  for (int i = 0; i < frames; i++) await t.pump(quantum);
  expect(t.takeException(), isNull);
}
