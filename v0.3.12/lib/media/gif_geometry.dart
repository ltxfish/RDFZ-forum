// A GIF's logical canvas is in its ten-byte file header. Read only those
// bytes from an already-authorized local attachment; never start a second
// image codec to discover layout. Ordinary still images keep their old layout.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class GifHeader {
  const GifHeader(this.isGif, this.aspect);
  final bool isGif;
  final double? aspect;
}

class GifHeaderProbe {
  static final _known = <String, GifHeader>{};
  static final _pending = <String, Future<GifHeader>>{};
  static String _key(String source, bool asset) => '$asset:$source';

  static GifHeader? cached(String source, {required bool asset}) =>
      _known[_key(source, asset)];

  static Future<GifHeader> read(String source, {required bool asset}) {
    final key = _key(source, asset);
    final existing = _known[key];
    if (existing != null) return Future.value(existing);
    return _pending.putIfAbsent(key, () async {
      GifHeader result;
      try {
        final List<int> bytes;
        if (asset) {
          final data = await rootBundle.load(source);
          bytes = data.buffer.asUint8List(
            data.offsetInBytes,
            math.min(data.lengthInBytes, 10),
          );
        } else {
          final file = await File(source).open();
          try {
            bytes = await file.read(10);
          } finally {
            await file.close();
          }
        }
        final gif =
            bytes.length >= 6 &&
            bytes[0] == 71 &&
            bytes[1] == 73 &&
            bytes[2] == 70 &&
            bytes[3] == 56 &&
            (bytes[4] == 55 || bytes[4] == 57) &&
            bytes[5] == 97;
        double? aspect;
        if (gif && bytes.length >= 10) {
          final width = bytes[6] | (bytes[7] << 8);
          final height = bytes[8] | (bytes[9] << 8);
          if (width > 0 && height > 0) aspect = width / height;
        }
        result = GifHeader(gif, aspect);
      } catch (_) {
        // Same ordinary fallback as the previous six-byte GIF recognition.
        result = const GifHeader(false, null);
      }
      _known[key] = result;
      if (_known.length > 128) _known.remove(_known.keys.first);
      _pending.remove(key);
      return result;
    });
  }
}

typedef GifGeometryBuilderCallback =
    Widget Function(
      BuildContext context,
      bool fitWholeGif,
      double? naturalAspect,
    );

/// For unknown legacy .img files, use a safe contained placeholder until the
/// header identifies the real kind. Local import paths are immutable, unique
/// owned paths. Ignore stale async results if the row/account is replaced.
class GifGeometryBuilder extends StatefulWidget {
  const GifGeometryBuilder({
    super.key,
    required this.source,
    required this.builder,
  });
  final String source;
  final GifGeometryBuilderCallback builder;

  @override
  State<GifGeometryBuilder> createState() => _GifGeometryBuilderState();
}

class _GifGeometryBuilderState extends State<GifGeometryBuilder> {
  GifHeader? _header;
  int _generation = 0;
  bool get _asset =>
      widget.source.startsWith('asset:') || widget.source.startsWith('assets/');
  String get _source => widget.source.startsWith('asset:')
      ? widget.source.substring(6)
      : widget.source;
  bool get _candidate =>
      _source.toLowerCase().endsWith('.gif') ||
      (!_asset && _source.endsWith('.img'));

  void _resolve() {
    final generation = ++_generation;
    _header = _candidate
        ? GifHeaderProbe.cached(_source, asset: _asset)
        : const GifHeader(false, null);
    if (_header != null) return;
    GifHeaderProbe.read(_source, asset: _asset).then((header) {
      if (!mounted || generation != _generation) return;
      setState(() => _header = header);
    });
  }

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant GifGeometryBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) _resolve();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _candidate && (_header?.isGif ?? true),
    _header?.aspect,
  );
}

/// Fit the complete source within the existing media height budget. Very
/// slender images retain sufficient space for their original play/remove
/// controls, while BoxFit.contain still preserves all source pixels.
Size gifPreviewSize(double width, double maxHeight, double? naturalAspect) {
  final aspect =
      naturalAspect != null && naturalAspect.isFinite && naturalAspect > 0
      ? naturalAspect
      : 16 / 9;
  if (!width.isFinite || !maxHeight.isFinite || width <= 0 || maxHeight <= 0) {
    return Size(width, maxHeight);
  }
  final fitted = applyBoxFit(
    BoxFit.contain,
    Size(aspect, 1),
    Size(width, maxHeight),
  ).destination;
  return Size(
    math.max(fitted.width, math.min(width, 144)),
    math.max(fitted.height, math.min(maxHeight, 72)),
  );
}
