import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';

Widget _app(Widget child, {double scale = 1, bool reduced = false}) =>
    MaterialApp(
      theme: buildXTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: Scaffold(body: child),
        ),
      ),
    );

final _post = PostTileData(
  id: 'campus-test',
  authorName: '人大附中非常长的校园社团名称',
  handle: 'a_very_long_school_handle_2026',
  text: '中文正文在窄屏和大字号下也能轻松阅读，不遮挡操作按钮。',
  verified: true,
  section: '本班级',
  time: DateTime(2022, 9, 1),
  replies: 123456789,
  likes: 987654321,
  reposts: 123456,
  views: 1850,
);

void main() {
  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x >= y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  test('shared typography and fills maintain legible contrast', () {
    expect(contrast(XColors.primaryText, XColors.background), greaterThan(7));
    expect(
      contrast(XColors.secondaryText, XColors.background),
      greaterThan(4.5),
    );
    expect(contrast(XColors.secondaryText, XColors.field), greaterThan(4.5));
    expect(
      contrast(XColors.secondaryText, XColors.raisedSurface),
      greaterThan(4.5),
    );
    expect(contrast(XColors.strongBorder, XColors.field), greaterThan(3));
    expect(contrast(XColors.onAccent, XColors.accentFill), greaterThan(4.5));
    expect(contrast(XColors.link, XColors.raisedSurface), greaterThan(4.5));
    for (final role in [
      CampusAccents.dark.school,
      CampusAccents.dark.ownClass,
      CampusAccents.dark.pending,
      CampusAccents.dark.danger,
      CampusAccents.dark.reaction,
    ]) {
      expect(contrast(role, XColors.field), greaterThan(4.5));
    }
    for (final role in [
      CampusAccents.light.school,
      CampusAccents.light.ownClass,
      CampusAccents.light.pending,
      CampusAccents.light.danger,
      CampusAccents.light.reaction,
    ]) {
      expect(contrast(role, Colors.white), greaterThan(4.5));
    }
  });

  testWidgets(
    '320dp 200% long names and counts have full tap and spoken labels',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var liked = false, more = 0;
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: PostTile(
              data: _post,
              now: DateTime(2026, 12, 25),
              onAvatarTap: () {},
              onReply: () {},
              onLike: (value) => liked = value,
              onMore: () => more++,
              onShare: () {},
              onRepost: (_) {},
              onBookmark: (_) {},
            ),
          ),
          scale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      final like = find.bySemanticsLabel('喜欢，987654321');
      expect(like, findsOneWidget);
      expect(tester.getSize(like).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(like).height, greaterThanOrEqualTo(48));
      final reply = find.bySemanticsLabel('回复，123456789');
      final share = find.bySemanticsLabel('分享');
      expect(
        tester.getCenter(share).dy,
        greaterThan(tester.getCenter(reply).dy),
      );
      expect(tester.getSize(share).shortestSide, greaterThanOrEqualTo(48));
      expect(
        find.bySemanticsLabel('@a_very_long_school_handle_2026 · 2022年9月1日'),
        findsOneWidget,
      );
      await tester.ensureVisible(like);
      await tester.tap(like);
      await tester.pumpAndSettle();
      expect(liked, isTrue);
      expect(find.bySemanticsLabel('喜欢，987654322'), findsOneWidget);
      await tester.ensureVisible(find.bySemanticsLabel('更多'));
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.pumpAndSettle();
      expect(more, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('standard-width feed keeps six actions in one stable row', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(396, 880);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        PostTile(data: _post, onReply: () {}, onShare: () {}, onMore: () {}),
      ),
    );
    final reply = find.bySemanticsLabel('回复，123456789');
    final share = find.bySemanticsLabel('分享');
    expect(tester.getCenter(reply).dy, closeTo(tester.getCenter(share).dy, .1));
    expect(tester.getSize(reply).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.getSize(share).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reaction starts immediately, pulses once and settles', (
    tester,
  ) async {
    var liked = false;
    await tester.pumpWidget(
      _app(PostTile(data: _post, onLike: (value) => liked = value)),
    );
    final glyph = find.byKey(const ValueKey('heart-reaction'));
    ReactionShapePainter painted() =>
        tester.widget<CustomPaint>(glyph).painter! as ReactionShapePainter;
    final target = tester.getRect(glyph);
    expect(painted().progress, 0);
    expect(painted().scale, 1);
    expect(painted().position, isNull);
    await tester.tap(find.bySemanticsLabel('喜欢，987654321'));
    expect(liked, isTrue);
    await tester.pump();
    final updated = find.bySemanticsLabel('喜欢，987654322');
    expect(updated, findsOneWidget);
    expect(painted().position, isNotNull);
    final spring = painted().position;
    await tester.pump(const Duration(milliseconds: 70));
    expect(painted().progress, inExclusiveRange(0.0, 1.0));
    expect(painted().scale, greaterThan(1));
    expect(tester.getRect(glyph), target);
    await tester.pumpAndSettle();
    expect(painted().position, same(spring));
    expect(painted().progress, 1);
    expect(painted().scale, closeTo(1, .001));
    expect(tester.getRect(glyph), target);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion updates the count without a pulse or slide', (
    tester,
  ) async {
    var liked = false;
    await tester.pumpWidget(
      _app(
        PostTile(data: _post, onLike: (value) => liked = value),
        reduced: true,
      ),
    );
    await tester.tap(find.bySemanticsLabel('喜欢，987654321'));
    await tester.pump();
    final updated = find.bySemanticsLabel('喜欢，987654322');
    expect(liked, isTrue);
    expect(updated, findsOneWidget);
    expect(
      find.descendant(of: updated, matching: find.byType(ScaleTransition)),
      findsNothing,
    );
    expect(
      find.descendant(of: updated, matching: find.byType(AnimatedSwitcher)),
      findsNothing,
    );
  });

  testWidgets('collapsed text reflows after width and scaler changes', (
    tester,
  ) async {
    final width = ValueNotifier(600.0);
    final scale = ValueNotifier(1.0);
    addTearDown(width.dispose);
    addTearDown(scale.dispose);
    final text = List.filled(9, '校园论坛').join();
    bool opened = false;
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: scale,
        builder: (_, value, _) => _app(
          Center(
            child: ValueListenableBuilder(
              valueListenable: width,
              builder: (_, value, _) => SizedBox(
                width: value,
                child: XExpandableText(
                  text: text,
                  style: XText.body,
                  moreColor: XColors.link,
                  maxLines: 2,
                  expanded: false,
                  onShowMore: () => opened = true,
                ),
              ),
            ),
          ),
          scale: value,
        ),
      ),
    );
    expect(find.text(text), findsOneWidget);
    width.value = 128;
    scale.value = 2;
    await tester.pumpAndSettle();
    final more = find.textContaining('显示更多', findRichText: true);
    expect(more, findsOneWidget);
    await tester.tap(more);
    expect(opened, isTrue);
    width.value = 600;
    scale.value = 1;
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lean action traversal keeps visible focus, Enter and Space', (
    tester,
  ) async {
    var toggles = 0;
    await tester.pumpWidget(
      _app(
        PostTile(
          data: _post,
          onLike: (_) => toggles++,
          // Other action cells are read-only in this fixture.
        ),
      ),
    );
    Finder like(int count) => find.bySemanticsLabel('喜欢，$count');
    RenderElasticPress paint(int count) =>
        tester.renderObject<RenderElasticPress>(
          find.descendant(of: like(count), matching: find.byType(ElasticPress)),
        );
    expect(
      find.descendant(
        of: find.bySemanticsLabel('浏览，1850'),
        matching: find.byType(Focus),
      ),
      findsNothing,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final semantics = tester.widget<Semantics>(like(987654321));
    expect(semantics.properties.focused, isTrue);
    expect(paint(987654321).hasFocusOutline, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(toggles, 1);
    expect(like(987654322), findsOneWidget);
    expect(paint(987654322).contactColor.a, greaterThan(0));
    await tester.pump(SceneMotion.feedback);
    // Physical contact responds immediately, approaches its target at the
    // previous 120ms feedback budget, and must finish exactly while held.
    // It no longer uses a fixed-duration tween.
    final targetColor = const PostTileStyle().pressHighlight;
    final held = paint(987654322).contactColor;
    expect(held.a, greaterThanOrEqualTo(targetColor.a * .85));
    expect(held.a, lessThanOrEqualTo(targetColor.a));
    expect(held.r, targetColor.r);
    expect(held.g, targetColor.g);
    expect(held.b, targetColor.b);
    expect(held.colorSpace, targetColor.colorSpace);
    expect(paint(987654322).hasFocusOutline, isTrue);
    expect(toggles, 1);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 16),
      EnginePhase.sendSemanticsUpdate,
      const Duration(milliseconds: 800),
    );
    expect(paint(987654322).contactColor, targetColor);
    expect(paint(987654322).hasFocusOutline, isTrue);
    expect(toggles, 1);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(toggles, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(paint(987654322).contactColor, Colors.transparent);
    expect(paint(987654322).hasFocusOutline, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(toggles, 2);
    expect(like(987654321), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'lean touch action paints press immediately without deep ink tree',
    (tester) async {
      var toggles = 0;
      await tester.pumpWidget(
        _app(PostTile(data: _post, onLike: (_) => toggles++), reduced: true),
      );
      final hit = find.bySemanticsLabel('喜欢，987654321');
      final gesture = await tester.startGesture(tester.getCenter(hit));
      await tester.pump(const Duration(milliseconds: 120));
      final pressed = tester.renderObject<RenderElasticPress>(
        find.descendant(of: hit, matching: find.byType(ElasticPress)),
      );
      expect(pressed.contactColor, const PostTileStyle().pressHighlight);
      expect(
        find.descendant(of: hit, matching: find.byType(InkWell)),
        findsNothing,
      );
      expect(toggles, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(toggles, 1);
      final updated = find.bySemanticsLabel('喜欢，987654322');
      expect(updated, findsOneWidget);
      expect(
        find.descendant(of: updated, matching: find.byType(ScaleTransition)),
        findsNothing,
      );
      final released = tester.renderObject<RenderElasticPress>(
        find.descendant(of: updated, matching: find.byType(ElasticPress)),
      );
      expect(released.contactColor, Colors.transparent);
      expect(released, same(pressed));
      expect(tester.takeException(), isNull);
    },
  );
}
