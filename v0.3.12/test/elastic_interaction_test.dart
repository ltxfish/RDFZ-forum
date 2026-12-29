import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';

Widget shell(Widget child, {bool reduced = false}) => MaterialApp(
  theme: buildXTheme(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  ),
);

class MountProbe extends StatefulWidget {
  const MountProbe({super.key, required this.onMount});
  final VoidCallback onMount;
  @override
  State<MountProbe> createState() => _MountProbeState();
}

class _MountProbeState extends State<MountProbe> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 80, height: 48);
}

void main() {
  testWidgets(
    'contact starts before tap, re-press preserves position and child',
    (tester) async {
      var mounts = 0, taps = 0;
      await tester.pumpWidget(
        shell(
          Center(
            child: GestureDetector(
              onTap: () => taps++,
              child: ElasticPress(
                tint: XColors.replySplash,
                child: MountProbe(onMount: () => mounts++),
              ),
            ),
          ),
        ),
      );
      final press = find.byType(ElasticPress);
      final render = tester.renderObject<RenderElasticPress>(press);
      double scale() => render.contactScale;
      Color fill() => render.contactColor;
      final target = tester.getRect(press);
      var contactBuilds = 0;
      final priorBuildHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        priorBuildHook?.call(element, builtOnce);
        if (element.widget is ElasticPress ||
            element.widget.runtimeType.toString() == '_ElasticSurface') {
          contactBuilds++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = priorBuildHook);
      final first = await tester.startGesture(tester.getCenter(press));
      await tester.pump();
      expect(fill().a, greaterThan(0));
      expect(scale(), lessThan(1));
      expect(taps, 0);
      await tester.pump(const Duration(milliseconds: 40));
      await first.up();
      await tester.pump(const Duration(milliseconds: 30));
      expect(taps, 1);
      final mid = scale();
      final second = await tester.startGesture(tester.getCenter(press));
      await tester.pump();
      expect((scale() - mid).abs(), lessThan(.025));
      await second.moveBy(const Offset(0, 60));
      await second.cancel();
      await tester.pumpAndSettle();
      expect(taps, 1, reason: 'scroll/cancel cannot trigger click');
      expect(mounts, 1);
      expect(contactBuilds, 0, reason: 'contact frames must only repaint');
      expect(tester.getRect(press), target);
      expect(tester.renderObject<RenderElasticPress>(press), same(render));
      expect(scale(), 1);
      expect(fill(), Colors.transparent);
    },
  );

  testWidgets('reduced motion uses immediate contact color and fixed size', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        const Center(
          child: ElasticPress(
            tint: XColors.replySplash,
            child: SizedBox(width: 80, height: 48),
          ),
        ),
        reduced: true,
      ),
    );
    final press = find.byType(ElasticPress);
    final gesture = await tester.startGesture(tester.getCenter(press));
    await tester.pump();
    final render = tester.renderObject<RenderElasticPress>(press);
    expect(render.contactColor, XColors.replySplash);
    expect(render.contactScale, 1);
    await gesture.up();
    await tester.pump();
    expect(render.contactColor, Colors.transparent);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('bottom selection can retarget in flight without jumping', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(
      shell(
        Align(
          alignment: Alignment.bottomCenter,
          child: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (_, i, _) => XBottomNav(
              currentIndex: i,
              onTap: (next) => index.value = next,
            ),
          ),
        ),
      ),
    );
    final pill = find
        .descendant(
          of: find.byType(AnimatedAlign),
          matching: find.byType(Container),
        )
        .first;
    final start = tester.getCenter(pill).dx;
    await tester.tap(find.bySemanticsLabel('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 55));
    final moving = tester.getCenter(pill).dx;
    expect(moving, greaterThan(start));
    expect(moving, lessThan(120));
    await tester.tap(find.bySemanticsLabel('我的'));
    await tester.pump();
    expect((tester.getCenter(pill).dx - moving).abs(), lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pill).dx, closeTo(280, 1));
    expect(
      tester.widget<Semantics>(find.bySemanticsLabel('我的')).properties.selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'section indicator uses the real pager animation and board accents',
    (tester) async {
      await tester.pumpWidget(
        shell(
          DefaultTabController(
            length: 3,
            child: Column(
              children: [
                const XHomeTabBar(tabs: ['为你推荐', '本班级', '全校']),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (int i = 0; i < 3; i++) Center(child: Text('页面$i')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      final indicator = bar.indicator! as XSelectionStroke;
      expect(indicator.position, isNotNull);
      expect(indicator.sectionColors, [
        XColors.schoolAccent,
        XColors.classAccent,
        XColors.schoolAccent,
      ]);
      await tester.tap(find.text('本班级'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(indicator.position!.value, inInclusiveRange(0.001, .999));
      await tester.tap(find.text('全校'));
      await tester.pumpAndSettle();
      expect(indicator.position!.value, 2);
      expect(find.text('页面2').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'like/unlike/like injects another spring without resetting scale',
    (tester) async {
      final toggles = <bool>[];
      await tester.pumpWidget(
        shell(
          PostTile(
            now: DateTime(2026, 12, 25),
            data: PostTileData(
              id: 'rapid',
              authorName: '同学',
              handle: 'class',
              text: '校园',
              time: DateTime(2026, 12, 25),
              likes: 14,
            ),
            onLike: toggles.add,
          ),
        ),
      );
      // The new painter owns one retargetable spring (not ScaleTransition).
      // Observe its actual animated coordinate/scale and hit geometry rather
      // than pinning the product to the previous widget implementation.
      final glyph = find.byKey(const ValueKey('heart-reaction'));
      ReactionShapePainter painted() =>
          tester.widget<CustomPaint>(glyph).painter! as ReactionShapePainter;
      final original = tester.getRect(glyph);
      expect(painted().progress, 0);
      expect(painted().scale, 1);

      await tester.tap(find.bySemanticsLabel('喜欢，14'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(find.bySemanticsLabel('喜欢，15'), findsOneWidget);
      final originalSpring = painted().position;
      expect(originalSpring, isNotNull);
      final beforeScale = painted().scale;
      final beforeInk = painted().progress;
      expect(beforeScale, greaterThan(1.01));
      expect(beforeInk, inExclusiveRange(0.0, 1.0));
      expect(tester.getRect(glyph), original);
      await tester.tap(find.bySemanticsLabel('喜欢，15'));
      await tester.pump();
      expect(find.bySemanticsLabel('喜欢，14'), findsOneWidget);
      expect(painted().position, same(originalSpring));
      expect((painted().scale - beforeScale).abs(), lessThan(.04));
      expect(painted().progress, closeTo(beforeInk, .12));
      expect(tester.getRect(glyph), original);
      await tester.tap(find.bySemanticsLabel('喜欢，14'));
      await tester.pump();
      expect(find.bySemanticsLabel('喜欢，15'), findsOneWidget);
      expect(painted().position, same(originalSpring));
      expect((painted().scale - beforeScale).abs(), lessThan(.04));
      expect(painted().progress, closeTo(beforeInk, .12));
      expect(tester.getRect(glyph), original);
      await tester.pumpAndSettle();
      expect(painted().scale, closeTo(1, .001));
      expect(painted().progress, 1);
      expect(tester.getRect(glyph), original);
      expect(toggles, [true, false, true]);
      expect(tester.takeException(), isNull);
    },
  );
}
