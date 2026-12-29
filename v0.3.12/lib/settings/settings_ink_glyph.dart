// Original campus command badges, redrawn to match the user's TG reference.
// A fixed 30dp lane keeps every existing row/label/hit target unchanged.
// The measured reference is a 29dp rounded-square with top-to-bottom color,
// a fine illuminated rim, and a white solid 16-18dp function symbol.
// No Telegram asset or source is embedded. The campus mark is the existing
// project-owned mark; all other shapes are this project's own paths.
import 'package:flutter/material.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';

class SettingsInkGlyph extends StatelessWidget {
  const SettingsInkGlyph(this.icon, {super.key, this.seal = false});
  final IconData icon;
  // Preserve the existing constructor contract. There is now one treatment,
  // the user-requested colored badge, rather than competing seal alternatives.
  final bool seal;

  static const _drawn = <IconData>[
    Icons.person_outline,
    Icons.badge_outlined,
    Icons.palette_outlined,
    Icons.lock_outline,
    Icons.notifications_none,
    Icons.data_saver_on_outlined,
    Icons.schedule_outlined,
    Icons.speed_rounded,
    Icons.info_outline,
    Icons.logout,
    Icons.delete_outline,
    Icons.refresh,
  ];
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 30,
    child: ExcludeSemantics(
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _SettingsBadgePainter(icon)),
          if (!_drawn.contains(icon))
            Center(child: Icon(icon, size: 18, color: Colors.white)),
        ],
      ),
    ),
  );
}

class _SettingsBadgePainter extends CustomPainter {
  const _SettingsBadgePainter(this.icon);
  final IconData icon;

  (Color, Color) get colors {
    switch (icon) {
      case Icons.person_outline:
        return (const Color(0xFF1AA1E8), const Color(0xFF158AE2));
      case Icons.badge_outlined:
        return (const Color(0xFF30BBCB), const Color(0xFF1E9EC6));
      case Icons.palette_outlined:
        return (const Color(0xFFEC9C19), const Color(0xFFE28B12));
      case Icons.lock_outline:
        return (const Color(0xFF51C644), const Color(0xFF2CB536));
      case Icons.notifications_none:
        return (const Color(0xFFF14F54), const Color(0xFFDF3B54));
      case Icons.data_saver_on_outlined:
        return (const Color(0xFF4D82F2), const Color(0xFF376AE8));
      case Icons.schedule_outlined:
        return (const Color(0xFFEE862F), const Color(0xFFE26717));
      case Icons.speed_rounded:
        return (const Color(0xFF30BBCB), const Color(0xFF1E9EC6));
      case Icons.info_outline:
        return (const Color(0xFFBF6AEF), const Color(0xFFA356E0));
      case Icons.logout:
        return (const Color(0xFF8599AB), const Color(0xFF6F8499));
      case Icons.delete_outline:
        return (const Color(0xFFF14F54), const Color(0xFFDF3B54));
      case Icons.refresh:
        return (const Color(0xFF1AA1E8), const Color(0xFF158AE2));
      default:
        return (const Color(0xFF8599AB), const Color(0xFF6F8499));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 30, size.height / 30);
    const bounds = Rect.fromLTWH(.5, .5, 29, 29);
    final shape = RRect.fromRectAndRadius(bounds, const Radius.circular(10.8));
    final (top, bottom) = colors;
    canvas.drawRRect(
      shape,
      Paint()
        ..isAntiAlias = true
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(bounds),
    );
    // A thin lit upper edge and subdued lower edge create the reference's
    // small material depth. No drop-shadow or layer outside the badge.
    canvas.drawRRect(
      shape.deflate(.45),
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x73FFFFFF), Color(0x21FFFFFF), Color(0x09FFFFFF)],
          stops: [0, .48, 1],
        ).createShader(bounds),
    );
    canvas.translate(4, 4);
    final white = Paint()
      ..color = Colors.white
      ..isAntiAlias = true;
    void solid(Path path) => canvas.drawPath(path, white);
    void stroke(Path path, double width) => canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
    switch (icon) {
      case Icons.person_outline:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11, 2)
            ..cubicTo(15.97, 2, 20, 6.03, 20, 11)
            ..cubicTo(20, 15.97, 15.97, 20, 11, 20)
            ..cubicTo(6.03, 20, 2, 15.97, 2, 11)
            ..cubicTo(2, 6.03, 6.03, 2, 11, 2)
            ..close()
            ..moveTo(11, 5.1)
            ..cubicTo(12.75, 5.1, 13.92, 6.52, 13.92, 8.25)
            ..cubicTo(13.92, 10.01, 12.68, 11.4, 11, 11.4)
            ..cubicTo(9.32, 11.4, 8.08, 10.01, 8.08, 8.25)
            ..cubicTo(8.08, 6.52, 9.25, 5.1, 11, 5.1)
            ..close()
            ..moveTo(5.9, 16.05)
            ..cubicTo(6.35, 13.75, 8.50, 12.8, 11, 12.8)
            ..cubicTo(13.5, 12.8, 15.65, 13.75, 16.1, 16.05)
            ..cubicTo(14.72, 17.52, 12.97, 18.25, 11, 18.25)
            ..cubicTo(9.03, 18.25, 7.28, 17.52, 5.9, 16.05)
            ..close(),
        );
        break;
      case Icons.badge_outlined:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(4.65, 4.6)
            ..lineTo(17.35, 4.6)
            ..quadraticBezierTo(20, 4.6, 20, 7.25)
            ..lineTo(20, 14.75)
            ..quadraticBezierTo(20, 17.4, 17.35, 17.4)
            ..lineTo(4.65, 17.4)
            ..quadraticBezierTo(2, 17.4, 2, 14.75)
            ..lineTo(2, 7.25)
            ..quadraticBezierTo(2, 4.6, 4.65, 4.6)
            ..close()
            ..moveTo(7.6, 7.25)
            ..cubicTo(8.7, 7.25, 9.45, 8.1, 9.45, 9.1)
            ..cubicTo(9.45, 10.17, 8.7, 11, 7.6, 11)
            ..cubicTo(6.5, 11, 5.75, 10.17, 5.75, 9.1)
            ..cubicTo(5.75, 8.1, 6.5, 7.25, 7.6, 7.25)
            ..close()
            ..moveTo(4.75, 14.45)
            ..quadraticBezierTo(4.75, 12.1, 7.6, 12.1)
            ..quadraticBezierTo(10.45, 12.1, 10.45, 14.45)
            ..lineTo(4.75, 14.45)
            ..close()
            ..moveTo(12.9, 8.25)
            ..lineTo(17.25, 8.25)
            ..quadraticBezierTo(18, 8.25, 18, 9)
            ..quadraticBezierTo(18, 9.75, 17.25, 9.75)
            ..lineTo(12.9, 9.75)
            ..quadraticBezierTo(12.15, 9.75, 12.15, 9)
            ..quadraticBezierTo(12.15, 8.25, 12.9, 8.25)
            ..close()
            ..moveTo(12.9, 12)
            ..lineTo(16.1, 12)
            ..quadraticBezierTo(16.85, 12, 16.85, 12.75)
            ..quadraticBezierTo(16.85, 13.5, 16.1, 13.5)
            ..lineTo(12.9, 13.5)
            ..quadraticBezierTo(12.15, 13.5, 12.15, 12.75)
            ..quadraticBezierTo(12.15, 12, 12.9, 12)
            ..close(),
        );
        break;
      case Icons.palette_outlined:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11, 2.5)
            ..cubicTo(16.25, 2.5, 20.2, 6.08, 20.2, 10.88)
            ..cubicTo(20.2, 15.65, 16.32, 19.2, 11, 19.2)
            ..cubicTo(9.36, 19.2, 7.87, 18.92, 6.60, 18.38)
            ..quadraticBezierTo(4.60, 20, 2.8, 20)
            ..quadraticBezierTo(4.30, 18.20, 4.44, 16.85)
            ..cubicTo(2.80, 15.28, 1.8, 13.20, 1.8, 10.88)
            ..cubicTo(1.8, 6.08, 5.75, 2.5, 11, 2.5)
            ..close()
            ..moveTo(7.15, 8.35)
            ..lineTo(15.05, 8.35)
            ..quadraticBezierTo(16.0, 8.35, 16.0, 9.3)
            ..quadraticBezierTo(16.0, 10.25, 15.05, 10.25)
            ..lineTo(7.15, 10.25)
            ..quadraticBezierTo(6.2, 10.25, 6.2, 9.3)
            ..quadraticBezierTo(6.2, 8.35, 7.15, 8.35)
            ..close()
            ..moveTo(7.15, 12.2)
            ..lineTo(13.10, 12.2)
            ..quadraticBezierTo(14.05, 12.2, 14.05, 13.15)
            ..quadraticBezierTo(14.05, 14.1, 13.10, 14.1)
            ..lineTo(7.15, 14.1)
            ..quadraticBezierTo(6.2, 14.1, 6.2, 13.15)
            ..quadraticBezierTo(6.2, 12.2, 7.15, 12.2)
            ..close(),
        );
        break;
      case Icons.lock_outline:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(14.2, 2.6)
            ..cubicTo(17.75, 2.6, 20.3, 5.25, 20.3, 8.55)
            ..cubicTo(20.3, 12.0, 17.62, 14.58, 14.22, 14.58)
            ..quadraticBezierTo(12.82, 14.58, 11.78, 14.12)
            ..lineTo(8.35, 17.6)
            ..lineTo(6.2, 17.6)
            ..lineTo(6.2, 19.8)
            ..lineTo(2.2, 19.8)
            ..lineTo(2.2, 16)
            ..lineTo(8.78, 9.42)
            ..quadraticBezierTo(8.2, 8.7, 8.2, 8.05)
            ..cubicTo(8.2, 4.96, 10.88, 2.6, 14.2, 2.6)
            ..close()
            ..moveTo(15.42, 5.78)
            ..cubicTo(16.55, 5.78, 17.42, 6.65, 17.42, 7.78)
            ..cubicTo(17.42, 8.89, 16.55, 9.76, 15.42, 9.76)
            ..cubicTo(14.3, 9.76, 13.43, 8.89, 13.43, 7.78)
            ..cubicTo(13.43, 6.65, 14.3, 5.78, 15.42, 5.78)
            ..close(),
        );
        break;
      case Icons.notifications_none:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(3.4, 8)
            ..lineTo(6.35, 8)
            ..lineTo(10.48, 4.7)
            ..quadraticBezierTo(11.8, 3.7, 12.05, 5.05)
            ..lineTo(12.05, 16.95)
            ..quadraticBezierTo(11.8, 18.30, 10.48, 17.30)
            ..lineTo(6.35, 14)
            ..lineTo(3.4, 14)
            ..quadraticBezierTo(2, 14, 2, 12.6)
            ..lineTo(2, 9.4)
            ..quadraticBezierTo(2, 8, 3.4, 8)
            ..close(),
        );
        stroke(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(14.7, 7.1)
            ..quadraticBezierTo(19, 11, 14.7, 14.9)
            ..moveTo(17.35, 3.9)
            ..quadraticBezierTo(24, 11, 17.35, 18.1),
          1.7,
        );
        break;
      case Icons.data_saver_on_outlined:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(9.95, 2.05)
            ..cubicTo(5.31, 2.52, 2, 6.50, 2, 11)
            ..cubicTo(2, 15.5, 5.31, 19.48, 9.95, 19.95)
            ..quadraticBezierTo(10.45, 19.95, 10.45, 19.35)
            ..lineTo(10.45, 2.65)
            ..quadraticBezierTo(10.45, 2.05, 9.95, 2.05)
            ..close()
            ..moveTo(12.45, 2.1)
            ..cubicTo(16.45, 2.64, 19.36, 5.63, 19.94, 9.55)
            ..quadraticBezierTo(20.0, 10, 19.45, 10)
            ..lineTo(12.45, 10)
            ..close()
            ..moveTo(12.45, 12)
            ..lineTo(19.45, 12)
            ..quadraticBezierTo(20, 12, 19.94, 12.45)
            ..cubicTo(19.36, 16.37, 16.45, 19.36, 12.45, 19.9)
            ..close(),
        );
        break;
      case Icons.schedule_outlined:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11, 2.2)
            ..cubicTo(15.87, 2.2, 19.8, 6.13, 19.8, 11)
            ..cubicTo(19.8, 15.87, 15.87, 19.8, 11, 19.8)
            ..cubicTo(6.13, 19.8, 2.2, 15.87, 2.2, 11)
            ..cubicTo(2.2, 6.13, 6.13, 2.2, 11, 2.2)
            ..close()
            ..moveTo(10.02, 6.25)
            ..quadraticBezierTo(10.02, 5.3, 11, 5.3)
            ..quadraticBezierTo(11.98, 5.3, 11.98, 6.25)
            ..lineTo(11.98, 10.5)
            ..lineTo(15.24, 12.38)
            ..quadraticBezierTo(16.05, 12.85, 15.58, 13.66)
            ..quadraticBezierTo(15.11, 14.47, 14.30, 14.0)
            ..lineTo(10.48, 11.8)
            ..quadraticBezierTo(10.02, 11.55, 10.02, 11)
            ..lineTo(10.02, 6.25)
            ..close(),
        );
        break;
      case Icons.speed_rounded:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(2, 13.2)
            ..cubicTo(2, 7.76, 5.91, 3.55, 11, 3.55)
            ..cubicTo(16.09, 3.55, 20, 7.76, 20, 13.2)
            ..lineTo(20, 15.8)
            ..quadraticBezierTo(20, 17.35, 18.45, 17.35)
            ..lineTo(3.55, 17.35)
            ..quadraticBezierTo(2, 17.35, 2, 15.8)
            ..lineTo(2, 13.2)
            ..close()
            ..moveTo(4.4, 13.05)
            ..lineTo(4.4, 14.85)
            ..lineTo(17.6, 14.85)
            ..lineTo(17.6, 13.05)
            ..cubicTo(17.6, 9.00, 14.83, 6.05, 11, 6.05)
            ..cubicTo(7.17, 6.05, 4.4, 9.00, 4.4, 13.05)
            ..close(),
        );
        stroke(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11, 13.3)
            ..lineTo(14.65, 8.85),
          1.9,
        );
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11, 11.9)
            ..cubicTo(11.77, 11.9, 12.4, 12.53, 12.4, 13.3)
            ..cubicTo(12.4, 14.07, 11.77, 14.7, 11, 14.7)
            ..cubicTo(10.23, 14.7, 9.6, 14.07, 9.6, 13.3)
            ..cubicTo(9.6, 12.53, 10.23, 11.9, 11, 11.9)
            ..close(),
        );
        break;
      case Icons.info_outline:
        canvas.drawPath(
          RdfzMark.markPathCentered(const Offset(11, 11), 18.2),
          white,
        );
        break;
      case Icons.logout:
        stroke(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(11.6, 4.1)
            ..lineTo(5.6, 4.1)
            ..quadraticBezierTo(3.65, 4.1, 3.65, 6.05)
            ..lineTo(3.65, 15.95)
            ..quadraticBezierTo(3.65, 17.9, 5.6, 17.9)
            ..lineTo(11.6, 17.9)
            ..moveTo(9.4, 11)
            ..lineTo(19.2, 11)
            ..moveTo(15.2, 7)
            ..lineTo(19.2, 11)
            ..lineTo(15.2, 15),
          2.05,
        );
        break;
      case Icons.delete_outline:
        solid(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(5.7, 8.0)
            ..lineTo(16.3, 8.0)
            ..lineTo(15.5, 17.9)
            ..quadraticBezierTo(15.4, 19.3, 13.95, 19.3)
            ..lineTo(8.05, 19.3)
            ..quadraticBezierTo(6.6, 19.3, 6.5, 17.9)
            ..lineTo(5.7, 8.0)
            ..close()
            ..moveTo(9.0, 10.6)
            ..quadraticBezierTo(8.45, 10.6, 8.5, 11.2)
            ..lineTo(8.9, 16.35)
            ..quadraticBezierTo(8.95, 16.9, 9.55, 16.9)
            ..quadraticBezierTo(10.1, 16.9, 10.05, 16.3)
            ..lineTo(9.65, 11.15)
            ..quadraticBezierTo(9.6, 10.6, 9.0, 10.6)
            ..close()
            ..moveTo(13, 10.6)
            ..quadraticBezierTo(12.4, 10.6, 12.35, 11.15)
            ..lineTo(11.95, 16.3)
            ..quadraticBezierTo(11.9, 16.9, 12.45, 16.9)
            ..quadraticBezierTo(13.05, 16.9, 13.1, 16.35)
            ..lineTo(13.5, 11.2)
            ..quadraticBezierTo(13.55, 10.6, 13, 10.6)
            ..close(),
        );
        stroke(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(4.2, 6)
            ..lineTo(17.8, 6)
            ..moveTo(8.5, 6)
            ..lineTo(8.5, 3.6)
            ..lineTo(13.5, 3.6)
            ..lineTo(13.5, 6),
          2.0,
        );
        break;
      case Icons.refresh:
        stroke(
          Path()
            ..fillType = PathFillType.evenOdd
            ..moveTo(18.45, 8.2)
            ..cubicTo(17.45, 4.78, 14.8, 3.5, 11.0, 3.5)
            ..cubicTo(6.6, 3.5, 3.3, 6.9, 3.3, 11.1)
            ..cubicTo(3.3, 15.3, 6.6, 18.5, 11, 18.5)
            ..quadraticBezierTo(15.7, 18.5, 18.2, 14.7)
            ..moveTo(18.6, 3.75)
            ..lineTo(18.6, 8.6)
            ..lineTo(13.85, 8.6),
          2.25,
        );
        break;
      default:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsBadgePainter oldDelegate) =>
      oldDelegate.icon != icon;
}
