import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/splash/splash_reveal.dart';

Widget _shell(Widget child, {bool reduced = false, double scale = 1}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(body: child),
        ),
      ),
    );

void main() {
  testWidgets('the first tap dismisses the cover without activating the feed', (
    tester,
  ) async {
    var finishes = 0, presses = 0;
    final child = Center(
      child: TextButton(onPressed: () => presses++, child: const Text('发帖')),
    );
    await tester.pumpWidget(
      _shell(SplashReveal(onFinished: () => finishes++, child: child)),
    );
    expect(find.bySemanticsLabel('人大附中论坛，跳过开屏'), findsOneWidget);
    expect(find.bySemanticsLabel('发帖'), findsNothing);
    await tester.tapAt(tester.getCenter(find.text('发帖')));
    await tester.pump();
    expect(presses, 0);
    expect(finishes, 1);
    await tester.tap(find.text('发帖'));
    await tester.pumpAndSettle();
    expect(presses, 1);
    expect(finishes, 1);
  });

  testWidgets('reduced motion skips the splash on the first frame', (
    tester,
  ) async {
    var finishes = 0;
    await tester.pumpWidget(
      _shell(
        SplashReveal(onFinished: () => finishes++, child: const Text('课堂')),
        reduced: true,
      ),
    );
    expect(
      find
          .byType(AbsorbPointer)
          .evaluate()
          .where((e) => (e.widget as AbsorbPointer).absorbing),
      isEmpty,
    );
    expect(
      find
          .byType(CustomPaint)
          .evaluate()
          .where(
            (e) => (e.widget as CustomPaint).painter is SplashRevealPainter,
          ),
      isEmpty,
    );
    expect(finishes, 1);
  });

  testWidgets('animated cover completes without input and calls back once', (
    tester,
  ) async {
    var finishes = 0;
    await tester.pumpWidget(
      _shell(
        SplashReveal(onFinished: () => finishes++, child: const Text('课堂')),
      ),
    );
    await tester.pump();
    await tester.pump(SplashTiming.total + const Duration(milliseconds: 1));
    expect(finishes, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(finishes, 1);
  });

  testWidgets(
    'minimal mark fits a narrow phone at 200% text and keeps controls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var home = 0, menu = 0, search = 0;
      await tester.pumpWidget(
        _shell(
          XHomeHeader(
            onMarkTap: () => home++,
            onAvatarTap: () => menu++,
            onSearchTap: () => search++,
          ),
          scale: 2,
        ),
      );
      expect(find.byType(HeaderMark), findsOneWidget);
      expect(tester.takeException(), isNull);
      final mark = find.byTooltip('人大附中论坛，回到顶部');
      expect(tester.getSize(mark).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(mark);
      await tester.tap(find.byTooltip('打开个人菜单'));
      await tester.tap(find.byTooltip('搜索'));
      expect([home, menu, search], [1, 1, 1]);
    },
  );

  testWidgets('class and school channel labels keep distinct callbacks', (
    tester,
  ) async {
    int? chosen;
    await tester.pumpWidget(
      _shell(
        DefaultTabController(
          length: 3,
          child: XHomeTabBar(
            tabs: const ['为你推荐', '本班级', '全校'],
            onTabTap: (i) => chosen = i,
          ),
        ),
      ),
    );
    expect(find.text('为你推荐'), findsOneWidget);
    await tester.tap(find.text('本班级'));
    await tester.pumpAndSettle();
    expect(chosen, 1);
    await tester.tap(find.text('全校'));
    await tester.pumpAndSettle();
    expect(chosen, 2);
  });
  testWidgets('all six channels remain tappable at 200% on a narrow phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final selected = <int>[];
    await tester.pumpWidget(
      _shell(
        DefaultTabController(
          length: kRdfzHomeTabs.length,
          child: XHomeTabBar(onTabTap: selected.add),
        ),
        scale: 2,
      ),
    );
    for (var i = 0; i < kRdfzHomeTabs.length; i++) {
      final tab = find.text(kRdfzHomeTabs[i]);
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(selected, [0, 1, 2, 3, 4, 5]);
  });

  SplashRevealPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is SplashRevealPainter,
                ),
              )
              .painter!
          as SplashRevealPainter;

  double anchorOpacity(WidgetTester tester) => tester
      .widget<Opacity>(
        find
            .descendant(
              of: find.byType(SplashBrandAnchor),
              matching: find.byType(Opacity),
            )
            .first,
      )
      .opacity;

  testWidgets('measured destination matches final untransformed mark', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    var finished = 0;
    final header = Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 24),
        child: XHomeHeader(onMarkTap: () {}),
      ),
    );
    await tester.pumpWidget(
      _shell(SplashReveal(onFinished: () => finished++, child: header)),
    );
    await tester.pump();
    await tester.pump(SplashTiming.hold + const Duration(milliseconds: 1));
    final target = painter(tester).destination?.call();
    expect(target, isNotNull);
    expect(anchorOpacity(tester), 0);
    expect(SplashTiming.planeScale(0), lessThan(1));
    expect(SplashTiming.planeOffset(0), greaterThan(0));
    expect(SplashTiming.planeScale(1), 1);
    expect(SplashTiming.planeOffset(1), 0);
    await tester.pump(SplashTiming.reveal + const Duration(milliseconds: 1));
    final landed = tester.getRect(find.byType(HeaderMark));
    expect((target!.center - landed.center).distance, lessThan(.5));
    expect((target.width - landed.width).abs(), lessThan(.5));
    expect((target.height - landed.height).abs(), lessThan(.5));
    expect(anchorOpacity(tester), 1);
    expect(finished, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late header does not switch destination mid-flight', (
    tester,
  ) async {
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    await tester.pumpWidget(
      _shell(
        SplashReveal(
          child: ValueListenableBuilder<bool>(
            valueListenable: loaded,
            builder: (_, ready, _) => ready
                ? Align(
                    alignment: Alignment.topCenter,
                    child: XHomeHeader(onMarkTap: () {}),
                  )
                : const Center(child: Text('加载中')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(SplashTiming.hold + const Duration(milliseconds: 10));
    expect(painter(tester).destination?.call(), isNull);
    loaded.value = true;
    await tester.pump(const Duration(milliseconds: 80));
    expect(painter(tester).destination?.call(), isNull);
    expect(anchorOpacity(tester), 1);
    await tester.pump(SplashTiming.total);
    expect(anchorOpacity(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing after the anchor is captured ends cleanly', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.reset);
    var finished = 0;
    await tester.pumpWidget(
      _shell(
        SplashReveal(
          onFinished: () => finished++,
          child: Align(
            alignment: Alignment.topCenter,
            child: XHomeHeader(onMarkTap: () {}),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(SplashTiming.hold + const Duration(milliseconds: 1));
    expect(painter(tester).destination?.call(), isNotNull);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    expect(finished, 1);
    expect(anchorOpacity(tester), 1);
    await tester.pump(SplashTiming.total);
    expect(finished, 1);
    expect(tester.takeException(), isNull);
  });

  test('spatial mark motion reaches its measured destination exactly', () {
    final start = SplashRevealPainter.initialMarkRect(const Size(390, 840));
    const target = Rect.fromLTWH(181, 40, 28, 20.34);
    expect(SplashTiming.brandRect(start, target, 0), start);
    final mid = SplashTiming.brandRect(start, target, .5);
    expect(mid.center.dy, lessThan(start.center.dy));
    expect(mid.center.dy, greaterThan(target.center.dy));
    expect(mid.width, lessThan(start.width));
    expect(mid.width, greaterThan(target.width));
    expect(SplashTiming.brandRect(start, target, 1), target);
  });
}
