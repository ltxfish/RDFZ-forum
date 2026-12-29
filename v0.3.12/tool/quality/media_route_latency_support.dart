// Real route latency measured on virtual 16.667 ms Flutter-engine frames.
// Not physical device FPS, hardware decoder speed, or wall-clock IO.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'advanced_test_support.dart';

const _step = Duration(microseconds: 16667);

class ActualMediaRouteTiming {
  const ActualMediaRouteTiming({
    required this.route,
    required this.firstMove,
    required this.firstVisibleHit,
    required this.completeFrame,
  });
  final ModalRoute<dynamic> route;
  final int firstMove, firstVisibleHit, completeFrame;
}

bool _realCloseVisible(String tooltip) {
  final hit = find.byTooltip(tooltip).hitTestable();
  if (hit.evaluate().isEmpty) return false;
  var opacity = 1.0;
  for (final e
      in find
          .ancestor(of: hit, matching: find.byType(FadeTransition))
          .evaluate()) {
    opacity *= (e.widget as FadeTransition).opacity.value;
  }
  // We count the first actual visibly inked AND hit-testable close control,
  // not an invisible target with zero opacity.
  return opacity >= .15;
}

Future<ActualMediaRouteTiming> captureMediaOpen(
  WidgetTester t,
  GlobalKey root, {
  required String prefix,
  required String closeTooltip,
  required int expectedMs,
  required Rect origin,
  required Finder movingSurface,
}) async {
  final close = find.byTooltip(closeTooltip, skipOffstage: false);
  for (int i = 0; i < 4 && close.evaluate().isEmpty; i++) {
    await t.pump(Duration.zero);
  }
  expect(close, findsOneWidget);
  final route = ModalRoute.of(t.element(close))!;
  expect(route.isCurrent, true);
  int moved = -1, firstHit = -1, completed = -1;
  await advancedShot(t, root, name: '$prefix-open-000');
  for (int i = 1; i <= 32; i++) {
    await t.pump(_step);
    if (moved < 0) {
      for (final e in movingSurface.evaluate()) {
        final box = e.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        if ((rect.center - origin.center).distance > .5 ||
            (rect.height - origin.height).abs() > .5 ||
            (rect.width - origin.width).abs() > .5) {
          moved = i;
          break;
        }
      }
    }
    if (firstHit < 0 && _realCloseVisible(closeTooltip)) firstHit = i;
    await advancedShot(
      t,
      root,
      name: '${prefix}-open-${i.toString().padLeft(3, '0')}',
    );
    if (route.animation!.status == AnimationStatus.completed) {
      completed = i;
      break;
    }
  }
  expect(moved, greaterThan(0), reason: 'actual media transform moved');
  expect(
    moved,
    lessThanOrEqualTo(3),
    reason: 'first actual spatial response remains immediate',
  );
  expect(firstHit, greaterThan(0));
  expect(firstHit, lessThanOrEqualTo(completed));
  expect(
    completed * _step.inMicroseconds / 1000,
    closeTo(expectedMs, 18),
    reason: 'actual route settled measured in real engine samples',
  );
  debugPrint(
    'MEDIA_ROUTE_ACTUAL prefix=$prefix firstMoveFrame=$moved firstVisibleHitFrame=$firstHit completedFrame=$completed stepUs=16667 durationConfiguredMs=$expectedMs',
  );
  return ActualMediaRouteTiming(
    route: route,
    firstMove: moved,
    firstVisibleHit: firstHit,
    completeFrame: completed,
  );
}

Future<int> captureMediaClose(
  WidgetTester t,
  GlobalKey root, {
  required String prefix,
  required String closeTooltip,
  required ModalRoute<dynamic> route,
  required int expectedMs,
}) async {
  await t.tap(find.byTooltip(closeTooltip).hitTestable());
  await t.pump(Duration.zero);
  expect(route.isCurrent, false, reason: 'actual close commits immediately');
  expect(route.animation!.status, AnimationStatus.reverse);
  final animation = route.animation!;
  await advancedShot(t, root, name: '$prefix-return-000');
  int dismissed = -1;
  for (int i = 1; i <= 32; i++) {
    await t.pump(_step);
    await advancedShot(
      t,
      root,
      name: '${prefix}-return-${i.toString().padLeft(3, '0')}',
    );
    if (animation.status == AnimationStatus.dismissed) {
      dismissed = i;
      break;
    }
  }
  expect(dismissed, greaterThan(0));
  expect(dismissed * _step.inMicroseconds / 1000, closeTo(expectedMs, 18));
  debugPrint(
    'MEDIA_ROUTE_CLOSE_ACTUAL prefix=$prefix firstDispatch=0 dismissedFrame=$dismissed stepUs=16667 durationConfiguredMs=$expectedMs',
  );
  return dismissed;
}
