import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/theme/x_theme.dart';

void main() {
  testWidgets(
    'welcome follows live finger, cancels without jumping and keeps CTA fixed',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(396, 880);
      addTearDown(t.view.reset);
      var finish = 0, skip = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: CampusWelcome(onComplete: () => finish++, onSkip: () => skip++),
        ),
      );
      final cta = find.byKey(const Key('welcome-complete'));
      final original = t.getRect(cta);
      final page = find.byKey(const Key('welcome-page'));
      final glyph = find.byKey(const Key('welcome-glyph'));
      CampusWelcomeGlyphPainter painter() =>
          t.widget<CustomPaint>(glyph).painter! as CampusWelcomeGlyphPainter;
      expect(painter().position, 0);
      final gesture = await t.startGesture(t.getCenter(page));
      await gesture.moveBy(const Offset(-150, 0));
      await t.pump();
      expect(painter().position, greaterThan(0));
      expect(painter().position, lessThan(1));
      expect(t.getRect(cta), original);
      await gesture.moveBy(const Offset(150, 0));
      await gesture.up();
      await t.pumpAndSettle();
      expect(painter().position, 0);
      await t.drag(page, const Offset(-320, 0));
      await t.pumpAndSettle();
      expect(painter().position, closeTo(1, .001));
      expect(find.text('本班交流'), findsOneWidget);
      expect(t.getRect(cta), original);
      await t.tap(find.byKey(const ValueKey('welcome-dot-2')));
      await t.pumpAndSettle();
      expect(painter().position, 2);
      expect(find.text('全校投稿'), findsOneWidget);
      expect(t.getRect(cta), original);
      await t.tap(cta);
      await t.tap(find.byKey(const Key('welcome-skip')));
      expect(finish, 1);
      expect(skip, 1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('320dp large text, reduced motion and real theme anchor', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    Offset? origin;
    await t.pumpWidget(
      MaterialApp(
        theme: buildXTheme(brightness: Brightness.light),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: const TextScaler.linear(2),
            ),
            child: CampusWelcome(
              onComplete: () {},
              onSkip: () {},
              onThemeToggle: (point) => origin = point,
            ),
          ),
        ),
      ),
    );
    final cta = find.byKey(const Key('welcome-complete'));
    final rect = t.getRect(cta);
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(rect.bottom, lessThanOrEqualTo(640));
    await t.tap(find.byKey(const ValueKey('welcome-dot-2')));
    await t.pump();
    final painter =
        t.widget<CustomPaint>(find.byKey(const Key('welcome-glyph'))).painter!
            as CampusWelcomeGlyphPainter;
    expect(painter.reduced, true);
    expect(painter.position, 2);
    expect(t.getRect(cta), rect);
    final toggle = find.byKey(const Key('welcome-theme'));
    await t.tap(toggle);
    await t.pump();
    expect(origin, isNotNull);
    expect(t.getRect(toggle).contains(origin!), isTrue);
    expect(t.takeException(), isNull);
  });
}
