import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

Future<Object?> _platformBack(
  String method, [
  Map<String, Object?>? args,
]) async {
  final codec = const StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (data) => reply = data,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

Map<String, Object?> _event(double progress, {required int edge}) => {
  'touchOffset': <double>[edge == 0 ? 5 : 795, 300],
  'progress': progress,
  'swipeEdge': edge,
};

class _Probe extends StatelessWidget {
  const _Probe({this.guard = false, this.onBlocked});
  final bool guard;
  final VoidCallback? onBlocked;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !guard,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onBlocked?.call();
    },
    child: const Scaffold(
      body: Center(child: TextField(key: Key('draft'))),
    ),
  );
}

void main() {
  testWidgets(
    'actual platform channel left/right gestures preview, reverse, cancel, commit without app edge capture',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              systemGestureInsets: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: Center(child: Text('source', key: Key('source'))),
          ),
        ),
      );
      final source = find.byKey(const Key('source'), skipOffstage: false);
      final origin = t.getCenter(source);
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(builder: (_) => const _Probe()),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('draft')), 'retain this');
      t.testTextInput.hide();
      await t.pumpAndSettle();
      final page = find.byType(_Probe);
      final editor = t.element(find.byType(TextField));
      // No competing app-side Cupertino drag when Android reserved the edge.
      final pointer = await t.startGesture(const Offset(2, 220));
      await pointer.moveBy(const Offset(650, 0));
      await pointer.up();
      await t.pumpAndSettle();
      expect(page, findsOneWidget);

      for (final edge in [0, 1]) {
        expect(
          await _platformBack('startBackGesture', _event(0, edge: edge)),
          true,
        );
        await t.pump();
        expect(nav.currentState!.userGestureInProgress, isTrue);
        await _platformBack(
          'updateBackGestureProgress',
          _event(.45, edge: edge),
        );
        await t.pump();
        final at = t.getTopLeft(page).dx;
        // A wide display caps the reference travel at 14% of 520dp.
        expect(at, closeTo(32.1, .25));
        final behind = t.getCenter(source).dx;
        // Same platform gesture can reverse; no jump or route replacement.
        await _platformBack(
          'updateBackGestureProgress',
          _event(.20, edge: edge),
        );
        await t.pump();
        expect(t.getTopLeft(page).dx, closeTo(15.52, .25));
        // The lower scene stays parked until the OS commits the return.
        expect(t.getCenter(source).dx, closeTo(behind, .01));
        // Hold at the OS maximum, then pull the same route back twice.
        // No dismissed frame or detached editor until commit.
        for (final progress in [.62, .96, 1.0, 1.0, .39, .98, .20]) {
          await _platformBack(
            'updateBackGestureProgress',
            _event(progress, edge: edge),
          );
          await t.pump(const Duration(milliseconds: 8));
          final x = t.getTopLeft(page).dx;
          expect(x, inInclusiveRange(0.0, 55.0));
          if (progress == .20) expect(x, closeTo(15.52, .25));
          if (progress == .62) expect(x, closeTo(41.3, .25));
          if (progress == 1) expect(x, closeTo(54.98, .25));
          expect(t.element(find.byType(TextField)), same(editor));
          expect(nav.currentState!.userGestureInProgress, isTrue);
        }
        final animation = ModalRoute.of(t.element(page))!.animation!;
        var ticks = 0;
        void changed() => ticks++;
        animation.addListener(changed);
        for (final p in [.24, .30, .37, .33, .33]) {
          await _platformBack(
            'updateBackGestureProgress',
            _event(p, edge: edge),
          );
        }
        await t.pump(const Duration(milliseconds: 8));
        animation.removeListener(changed);
        expect(ticks, 1);
        expect(t.getTopLeft(page).dx, closeTo(24.57, .25));
        final before = t.getTopLeft(page).dx;
        await _platformBack('updateBackGestureProgress', _event(1, edge: edge));
        await _platformBack('cancelBackGesture');
        await t.pump();
        expect(t.getTopLeft(page).dx, closeTo(before, 1));
        await t.pumpAndSettle();
        expect(nav.currentState!.userGestureInProgress, isFalse);
        expect(t.getTopLeft(page), Offset.zero);
        expect(t.element(find.byType(TextField)), same(editor));
        expect(find.text('retain this'), findsOneWidget);
      }

      expect(await _platformBack('startBackGesture', _event(0, edge: 1)), true);
      await _platformBack('updateBackGestureProgress', _event(.78, edge: 1));
      await t.pump();
      await _platformBack('commitBackGesture');
      await t.pumpAndSettle();
      expect(find.byType(_Probe), findsNothing);
      expect(t.getCenter(source), origin);
      expect(nav.currentState!.userGestureInProgress, isFalse);
    },
  );

  testWidgets(
    'predictive system events do not bypass PopScope, button event falls back',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      int blocked = 0;
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(),
        ),
      );
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(
          builder: (_) => _Probe(guard: true, onBlocked: () => blocked++),
        ),
      );
      await t.pumpAndSettle();
      expect(
        await _platformBack('startBackGesture', _event(0, edge: 1)),
        false,
      );
      await _platformBack('commitBackGesture');
      await t.pumpAndSettle();
      expect(blocked, 1);
      expect(find.byType(_Probe), findsOneWidget);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(builder: (_) => const _Probe()),
      );
      await t.pumpAndSettle();
      expect(
        await _platformBack('startBackGesture', {
          'progress': 0.0,
          'swipeEdge': 0,
          'touchOffset': null,
        }),
        false,
      );
      await _platformBack('commitBackGesture');
      await t.pumpAndSettle();
      expect(find.byType(_Probe), findsNothing);
    },
  );

  testWidgets(
    'reduced motion still processes real system cancel/commit without moving surface',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(),
        ),
      );
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(builder: (_) => const _Probe()),
      );
      await t.pumpAndSettle();
      expect(await _platformBack('startBackGesture', _event(0, edge: 0)), true);
      await _platformBack('updateBackGestureProgress', _event(.5, edge: 0));
      await t.pump();
      expect(t.getTopLeft(find.byType(_Probe)), Offset.zero);
      await _platformBack('cancelBackGesture');
      await t.pumpAndSettle();
      expect(find.byType(_Probe), findsOneWidget);
      expect(await _platformBack('startBackGesture', _event(0, edge: 1)), true);
      await _platformBack('updateBackGestureProgress', _event(.6, edge: 1));
      await _platformBack('commitBackGesture');
      await t.pumpAndSettle();
      expect(find.byType(_Probe), findsNothing);
    },
  );
}
