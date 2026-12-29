import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';

/// Run this only against the *integrated* candidate which has replaced the
/// actual ComposeScreen and reply footer fields. It verifies the real home
/// entry point, not the independently rendered evidence fixture.
class _LocalOnlyChannel extends MethodChannel {
  const _LocalOnlyChannel() : super('campus.motion.integration.memory');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    if (method == 'read') return '{}' as T?;
    return null;
  }
}

Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets(
    'actual home post and discussion reply preserve native input and draft across real route',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final store = ForumStore(channel: const _LocalOnlyChannel());
      await store.load();
      await t.pumpWidget(ForumApp(store: store));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await settle(t);
      await t.tap(find.text('本班').hitTestable().first);
      await settle(t);
      await t.tap(find.byKey(const Key('nav-compose')).hitTestable().first);
      await settle(t);
      expect(find.byType(ComposeScreen), findsOneWidget);
      final composer = find.byType(MotionTextField);
      expect(composer, findsOneWidget);
      await t.showKeyboard(find.byType(TextField).last);
      await t.pump();
      await t.pump();
      final realEditor = t.state<EditableTextState>(
        find.byType(EditableText).last,
      );
      final field = t.widget<MotionTextField>(composer);
      void input(String s, {TextRange preedit = TextRange.empty}) {
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: s,
            selection: TextSelection.collapsed(offset: s.length),
            composing: preedit,
          ),
        );
      }

      input('yi', preedit: const TextRange(start: 0, end: 2));
      await t.pump();
      expect(
        field.controller.value.composing,
        const TextRange(start: 0, end: 2),
      );
      input('一起');
      await t.pump();
      const post = '一起去图书馆交换旧书📚';
      input(post);
      await t.pump();
      expect(field.controller.text, post);
      expect(
        t.state<EditableTextState>(find.byType(EditableText).last),
        same(realEditor),
      );

      // Exercise a true application guard, not a separate fake form. A real
      // device's IME consumes its own system back before the route callback;
      // this widget test intentionally invokes the app's visible cancel.
      final close = find.byTooltip('取消').hitTestable();
      expect(close, findsOneWidget);
      await t.tap(close);
      await settle(t);
      expect(find.text('继续编辑'), findsOneWidget);
      await t.tap(find.text('继续编辑'));
      await settle(t);
      expect(field.controller.text, post);
      expect(find.byType(ComposeScreen), findsOneWidget);
      await t.tap(find.text('发布').hitTestable().first);
      await settle(t);
      expect(store.feedFor('本班级').where((p) => p.body == post), hasLength(1));
      expect(find.byType(ComposeScreen), findsNothing);
      await t.tap(find.text(post).hitTestable().first);
      await settle(t);
      expect(find.byType(PostDetailScreen), findsOneWidget);
      final response = find.byType(MotionTextField).last;
      expect(response, findsOneWidget);
      final replyWidget = t.widget<MotionTextField>(response);
      await t.showKeyboard(find.byType(TextField).last);
      await t.pump();
      const reply = '周五带两本书。🙂';
      input(reply);
      await t.pump();
      expect(replyWidget.controller.text, reply);
      await t.tap(find.byTooltip('全屏回复').hitTestable().first);
      await settle(t);
      expect(find.byType(ComposeScreen), findsOneWidget);
      expect(
        t
            .widget<MotionTextField>(find.byType(MotionTextField).last)
            .controller
            .text,
        reply,
      );
      await t.tap(find.byTooltip('取消').hitTestable().first);
      await settle(t);
      await t.tap(find.text('放弃这条回复'));
      await settle(t);
      expect(find.byType(ComposeScreen), findsNothing);
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(replyWidget.controller.text, reply);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}
