import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';

const channel = MethodChannel('campus.local');
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('real app blocks posting until slow read completes', (t) async {
    final pending = Completer<String?>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? pending.future : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    unawaited(store.load());
    await t.pumpWidget(ForumApp(store: store));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('把熟悉的校园画进一张明信片'), findsNothing);
    pending.complete('{}');
    await t.pumpAndSettle();
    expect(store.loaded, isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });
  testWidgets('real app offers recovery instead of mutable seeds on failure', (
    t,
  ) async {
    String raw = '{invalid';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? raw : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    await t.pumpWidget(ForumApp(store: store));
    await t.pumpAndSettle();
    expect(find.text('重新读取'), findsOneWidget);
    expect(find.textContaining('把熟悉的校园画进一张明信片'), findsNothing);
    raw = '{}';
    await t.tap(find.text('重新读取'));
    await t.pumpAndSettle();
    expect(store.loadError, isNull);
    expect(find.text('重新读取'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });
  testWidgets('image action instantly reflects injected store', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    final p = store.postById('s1')!;
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openImage(context, store, p),
                child: const Text('图片'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('图片'));
    await t.pumpAndSettle();
    // The A2 viewer now draws the same actual Like control with
    // ReactionGlyph instead of a material icon. Exercise real hit, toggled
    // semantics, and actual painter state; keep the original store/count.
    Finder actualLike(String label, bool toggled) => find
        .byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == label &&
              w.properties.button == true &&
              w.properties.toggled == toggled,
        )
        .hitTestable();
    final initial = actualLike('喜欢，128', false);
    expect(initial, findsOneWidget);
    expect(t.getSize(initial).shortestSide, greaterThanOrEqualTo(47.999));
    final initialGlyph = find.descendant(
      of: initial,
      matching: find.byType(ReactionGlyph),
    );
    expect(initialGlyph, findsOneWidget);
    expect(t.widget<ReactionGlyph>(initialGlyph).active, isFalse);
    await t.tap(initial);
    await t.pumpAndSettle();
    expect(p.liked, isTrue);
    final active = actualLike('喜欢，129', true);
    expect(active, findsOneWidget);
    final activeGlyph = find.descendant(
      of: active,
      matching: find.byType(ReactionGlyph),
    );
    expect(activeGlyph, findsOneWidget);
    expect(t.widget<ReactionGlyph>(activeGlyph).active, isTrue);
    expect(find.text('129'), findsOneWidget);
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
  testWidgets('expanded reply retains draft until successful save', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: const MaterialApp(
          home: PostDetailScreen(postId: 's2', focusReply: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '保留我的回复草稿');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('全屏回复'));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '保留我的回复草稿',
    );
    await t.tap(find.text('回复').last);
    await t.pumpAndSettle();
    expect(store.replies.where((r) => r.body == '保留我的回复草稿'), hasLength(1));
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });
}
