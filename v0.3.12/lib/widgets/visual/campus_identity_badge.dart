import 'package:flutter/material.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Bound to the current account, not to a user-editable handle or name.
class CampusIdentityScope extends InheritedNotifier<CampusIdentityDirectory> {
  const CampusIdentityScope({
    super.key,
    required this.viewerId,
    CampusIdentityDirectory? directory,
    required super.child,
  }) : super(notifier: directory);

  final String viewerId;

  static CampusVerifiedRole? roleOf(BuildContext context, String? authorId) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<CampusIdentityScope>();
    if (scope == null) return null;
    return scope.notifier?.value.roleFor(
      currentViewerId: scope.viewerId,
      authorId: authorId,
    );
  }

  @override
  bool updateShouldNotify(covariant CampusIdentityScope oldWidget) =>
      viewerId != oldWidget.viewerId || super.updateShouldNotify(oldWidget);
}

/// Compact verified role mark. The inactive state takes no layout space and
/// has no semantics. Teacher = blue book seal; school leader = amber shield.
/// Colour is supplemental to the distinct silhouettes and accessible labels.
class CampusIdentityBadge extends StatelessWidget {
  const CampusIdentityBadge({
    super.key,
    required this.authorId,
    this.size = 16,
    this.showLabel = false,
    this.verifiedRole,
  });

  final String? authorId;
  final double size;
  final bool showLabel;

  /// Only for a role decoded from a verified authenticated service projection.
  /// Never infer from the author name or editable profile.
  final CampusVerifiedRole? verifiedRole;

  @override
  Widget build(BuildContext context) {
    final role = verifiedRole ?? CampusIdentityScope.roleOf(context, authorId);
    if (role == null || role == CampusVerifiedRole.student) {
      return const SizedBox.shrink();
    }
    final leader = role == CampusVerifiedRole.schoolLeader;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = leader ? '已核验校领导' : '已核验教师';
    final ink = leader
        ? (dark ? const Color(0xFFE7BE73) : const Color(0xFF805615))
        : (dark ? const Color(0xFF91C5F4) : const Color(0xFF235C91));
    final cut = dark
        ? (leader ? const Color(0xFF352207) : const Color(0xFF172534))
        : Colors.white;
    return Semantics(
      container: true,
      key: ValueKey('campus-identity-$authorId-${role.name}'),
      label: label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: Size.square(size),
                  painter: _RoleMark(leader: leader, ink: ink, cut: cut),
                ),
                if (showLabel) ...[
                  const SizedBox(width: 4),
                  Text(
                    leader ? '校领导' : '教师',
                    style: TextStyle(
                      color: ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleMark extends CustomPainter {
  const _RoleMark({required this.leader, required this.ink, required this.cut});
  final bool leader;
  final Color ink, cut;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 16, size.height / 16);
    final fill = Paint()..color = ink;
    final line = Paint()
      ..color = cut
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (leader) {
      // A separate shield silhouette is still distinguishable in greyscale.
      final shield = Path()
        ..moveTo(8, .6)
        ..lineTo(14.4, 3)
        ..lineTo(14.1, 8.2)
        ..quadraticBezierTo(13.6, 12.6, 8, 15.4)
        ..quadraticBezierTo(2.4, 12.6, 1.9, 8.2)
        ..lineTo(1.6, 3)
        ..close();
      canvas.drawPath(shield, fill);
      canvas.drawPath(
        Path()
          ..moveTo(4.7, 7.5)
          ..lineTo(7.2, 9.9)
          ..lineTo(11.4, 5.7),
        line,
      );
    } else {
      // Teacher: an academic book seal instead of the generic X rosette.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(.7, .7, 14.6, 14.6),
          const Radius.circular(4),
        ),
        fill,
      );
      final book = Path()
        ..moveTo(8, 5.5)
        ..quadraticBezierTo(5.7, 4, 3.4, 4.8)
        ..lineTo(3.4, 10.4)
        ..quadraticBezierTo(5.7, 9.6, 8, 11.1)
        ..quadraticBezierTo(10.3, 9.6, 12.6, 10.4)
        ..lineTo(12.6, 4.8)
        ..quadraticBezierTo(10.3, 4, 8, 5.5)
        ..close();
      canvas.drawPath(book, line);
      canvas.drawLine(const Offset(8, 5.5), const Offset(8, 11.1), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RoleMark oldDelegate) =>
      leader != oldDelegate.leader ||
      ink != oldDelegate.ink ||
      cut != oldDelegate.cut;
}
