// Genuine ForumApp entry, actual editor/tap/readback. Native uncertainty is
// injected through the same method-channel reply; not an Apple SDK claim.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

void main() {
  for (final reply in [false, true]) {
    testWidgets(
      'actual ${reply ? 'reply' : 'publish'} unknown native commit blocks repeated save until true readback',
      (t) async {
        advancedViewport(t, narrow: reply);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        String raw = '{}';
        int saves = 0, reads = 0;
        bool unknown = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') {
            reads++;
            return raw;
          }
          if (call.method == 'readAppearance') return <String, Object?>{};
          if (call.method == 'save') {
            saves++;
            raw = call.arguments as String;
            if (unknown) {
              unknown = false;
              // Bytes really applied before the unverifiable native result.
              throw PlatformException(
                code: 'save-uncertain',
                message: '本机保存结果无法确认，请重新读取',
              );
            }
          }
          return null;
        });
        final appearance = AppearanceController(welcomePending: false);
        final store = ForumStore(channel: channel);
        await store.load();
        final root = GlobalKey();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = t.element(find.byType(HomeShell));
          if (reply) {
            unawaited(PostDetailScreen.open(home, 's4', focusReply: true));
          } else {
            unawaited(ComposeScreen.open(home));
          }
          await qaSettle(t);
          Finder input;
          Finder send;
          if (reply) {
            input = find
                .descendant(
                  of: find.byKey(const ValueKey('discussion-input')),
                  matching: find.byType(EditableText),
                )
                .hitTestable();
            send = find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == '保存回复',
            );
          } else {
            final page = find.byType(ComposeScreen);
            input = find
                .descendant(of: page, matching: find.byType(EditableText))
                .hitTestable();
            send = find.descendant(
              of: find.descendant(of: page, matching: find.byType(CdPill)),
              matching: find.byType(TextButton),
            );
          }
          expect(input, findsOneWidget);
          const text = '未知回执应保留原编辑内容';
          await t.enterText(input, text);
          await qaSettle(t);
          final prior = saves;
          unknown = true;
          await t.tap(send.hitTestable());
          await qaSettle(t);
          expect(saves, prior + 1);
          expect(store.saveOutcomeUncertain, isTrue);
          expect(store.loadError, contains('读取'));
          expect(t.widget<EditableText>(input).controller.text, text);
          if (reply) {
            expect(t.widget<IconButton>(send).onPressed, isNull);
          } else {
            expect(t.widget<TextButton>(send).onPressed, isNull);
          }
          await advancedShot(t, root, name: 'unknown-forum-edit-retained');
          await t.tap(send.hitTestable());
          await qaSettle(t);
          expect(
            saves,
            prior + 1,
            reason: 'no unsafe duplicate snapshot or fake acceptance',
          );
          // The existing close/explicit discard UI remains accessible. Only
          // synthetic fixture text is discarded here to reach real re-read.
          if (reply) {
            await t.tap(find.byTooltip('关闭讨论').hitTestable());
          } else {
            await t.tap(find.byTooltip('取消').hitTestable());
            await qaSettle(t);
            await t.tap(find.text('放弃这条帖子').hitTestable());
          }
          await qaSettle(t);
          final readButton = find.text('重新读取').hitTestable();
          expect(readButton, findsOneWidget);
          final priorReads = reads;
          await t.tap(readButton);
          await qaSettle(t);
          expect(reads, priorReads + 1);
          expect(
            saves,
            prior + 1,
            reason:
                'read recovery does not blindly write or repeat user operation',
          );
          expect(store.loadError, isNull);
          final saved = jsonDecode(raw) as Map;
          if (reply) {
            expect(
              store.replies.where((r) => r.postId == 's4' && r.body == text),
              hasLength(1),
            );
            expect(
              (saved['replies'] as List).where(
                (x) => (x as Map)['body'] == text,
              ),
              hasLength(1),
            );
          } else {
            expect(store.posts.where((p) => p.body == text), hasLength(1));
            expect(
              (saved['mine'] as List).where((x) => (x as Map)['body'] == text),
              hasLength(1),
            );
          }
          await advancedShot(
            t,
            root,
            name: 'authoritative-forum-read-restored',
          );
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      },
    );
  }
}
