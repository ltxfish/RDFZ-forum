// Small shared widgets/helpers for compose + post detail.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cd_store.dart';
import 'cd_style.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// Count formatting matching the original app's feed ("128", "1.8k", "931")
/// and X Chinese for big numbers ("8.6万").
String cdCount(int n) {
  return fmt.xCount(n);
}

/// Detail timestamp (0.3.1): 24h like X's frame and fmt.xDetailTimestamp —
/// "13:48 · 2026年12月23日"; the " · N 浏览" tail is drawn by the detail page.
String cdStamp(DateTime t) => fmt.xDetailTimestamp(t);

class CdAvatar extends StatelessWidget {
  const CdAvatar(this.user, {super.key, this.size = CdDims.avatar});
  final CdUser user;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Monochrome glyph disc like the original app (colours from the data seed).
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: user.bg, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: user.glyph != null
          ? Icon(user.glyph, color: user.fg, size: size * 0.55)
          : Text(
              user.name.isEmpty ? '附' : user.name.characters.first,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: user.fg,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

/// Image from asset or file, always in full colour, with X-style fallback.
class CdImage extends StatelessWidget {
  const CdImage(this.path, {super.key, this.fit = BoxFit.cover, this.width, this.height});
  final String path;
  final BoxFit fit;
  final double? width, height;

  @override
  Widget build(BuildContext context) {
    Widget err(BuildContext c, Object e, StackTrace? s) => Container(
      width: width,
      height: height ?? 160,
      color: const Color(0xFF16181C),
      alignment: Alignment.center,
      child: const Text('图片读取失败', style: CdText.small),
    );
    if (path.startsWith('assets/')) {
      return Image.asset(path, fit: fit, width: width, height: height, errorBuilder: err);
    }
    return Image.file(
      File(path),
      cacheWidth: 1080,
      fit: fit,
      width: width,
      height: height,
      errorBuilder: err,
    );
  }
}

/// Rounded media card (X: radius 16, 1px divider border).
class CdMedia extends StatelessWidget {
  const CdMedia(this.path, {super.key, this.maxHeight = 510, this.onRemove});
  final String path;
  final double maxHeight;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(CdDims.imageRadius),
              border: Border.all(color: CdColors.divider, width: 0.8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CdDims.imageRadius),
              child: SizedBox(
                width: double.infinity,
                child: CdImage(path, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              color: const Color(0xBF0F1419),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.close, size: 18, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class CdVerified extends StatelessWidget {
  const CdVerified({super.key, this.size = 16});
  final double size;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Icon(Icons.verified, size: size, color: CdColors.blue),
  );
}

/// X character-limit ring: grey track + blue progress; ≤20 left shows the
/// remaining number and turns yellow; over the limit turns red with a
/// negative number (and 发帖 disables).
class CdCharRing extends StatelessWidget {
  const CdCharRing({super.key, required this.length, this.limit = CdDims.charLimit});
  final int length;
  final int limit;

  @override
  Widget build(BuildContext context) {
    if (length == 0) {
      return const SizedBox(width: CdDims.ring, height: CdDims.ring);
    }
    final left = limit - length;
    final showNum = left <= CdDims.ringWarnAt;
    final color = left < 0
        ? CdColors.error
        : (left <= CdDims.ringWarnAt ? CdColors.warn : CdColors.blue);
    final d = showNum ? CdDims.ring + 4 : CdDims.ring - 4; // X grows the ring when counting down
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: d,
      height: d,
      child: CustomPaint(
        painter: _RingPainter(
          progress: math.min(1.0, length / limit),
          color: color,
          hideArc: left <= -10, // X: past -10 only the number remains
        ),
        child: Center(
          child: showNum
              ? Text(
                  '$left',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    fontSize: 12,
                    color: left < 0 ? CdColors.error : CdColors.muted,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color, required this.hideArc});
  final double progress;
  final Color color;
  final bool hideArc;

  @override
  void paint(Canvas canvas, Size size) {
    if (hideArc) return;
    final r = Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = CdColors.divider;
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.progress != progress || o.color != color || o.hideArc != hideArc;
}

/// Rounded blue pill (发帖 / 回复), dimmed when disabled like X.
class CdPill extends StatelessWidget {
  const CdPill({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return SizedBox(
      height: CdDims.pillHeight,
      child: Material(
        color: enabled ? CdColors.blue : CdColors.blueDisabled,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: enabled ? Colors.white : const Color(0xFF808080),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void cdToast(BuildContext context, String msg) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(
            fontFamily: kXFont,
            fontFamilyFallback: kXFontFallback,
            color: Colors.white,
          ),
        ),
        backgroundColor: CdColors.blue,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}
