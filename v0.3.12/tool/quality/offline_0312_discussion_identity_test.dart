// Actual offline reader, author identities and private contact routes, with
// the global identity palette. Same before/after source fixture, no remote
// lookup, no caller-granted roles or spoofed authorization.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_IDENTITY_COLOR'] == '1';

class _Disk implements DirectMessageStorage {
  String? data;
  @override
  Future<String?> read(String account) async => data;
  @override
  Future<void> write(String account, String json) async {
    data = json;
  }
}

Color? renderedInk(WidgetTester t, Finder finder, String token) {
  final render = t.renderObject<RenderParagraph>(finder);
  Color? found;
  void traverse(InlineSpan span, Color? inherited) {
    final color = span.style?.color ?? inherited;
    if (span is TextSpan) {
      if (span.text?.contains(token) ?? false) found = color;
      for (final child in span.children ?? const <InlineSpan>[]) {
        traverse(child, color);
      }
    }
  }

  traverse(render.text, null);
  return found;
}

void identity(WidgetTester t, Finder finder, String token, String label) {
  expect(finder, findsOneWidget);
  final p = CampusPalette.of(t.element(finder));
  final actualInk = renderedInk(t, finder, token);
  print(
    'OFF0312_IDENTITY $label dark=${p.isDark} actual=${actualInk?.toARGB32().toRadixString(16)} expected=${p.identityText.toARGB32().toRadixString(16)}',
  );
  expect(actualInk, isNotNull);
  if (strict)
    expect(
      actualInk,
      p.identityText,
      reason: 'actual username or handle must be pure neutral',
    );
}

Future<void> reveal(WidgetTester t, Finder target, Finder owner) async {
  if (target.hitTestable().evaluate().isNotEmpty) return;
  if (target.evaluate().isNotEmpty) {
    await t.ensureVisible(target);
    await qaSettle(t);
    return;
  }
  final scroll = find
      .descendant(
        of: owner,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Scrollable &&
              (w.axisDirection == AxisDirection.down ||
                  w.axisDirection == AxisDirection.up),
        ),
      )
      .first;
  await t.scrollUntilVisible(target, 110, scrollable: scroll);
  await qaSettle(t);
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      '0312 ${dark ? 'dark 320/200' : 'light'} actual user names, handles, private contacts use neutral identity ink',
      (t) async {
        final (store, appearance, root, _) = await actual.mount(
          t,
          narrow: dark,
        );
        final pre = dark ? 'dark' : 'light';
        final semantics = t.ensureSemantics();
        try {
          appearance.setMode(
            dark ? CampusAppearanceMode.dark : CampusAppearanceMode.light,
          );
          await qaSettle(t);
          await actual.openReply(t, half: false);
          final detail = find.byType(PostDetailScreen);
          final author = find
              .descendant(of: detail, matching: find.text('翻页的人'))
              .first;
          identity(t, author, '翻页的人', '$pre detail author');
          final reply = find
              .descendant(of: detail, matching: find.text('球场边见'))
              .first;
          await reveal(t, reply, detail);
          identity(t, reply, '球场边见', '$pre detail reply');
          await advancedShot(t, root, name: '$pre-01-detail-identities');
          await actual.expand(t, root, '$pre-quote', motion: true);
          final composer = find.byType(ComposeScreen);
          final quote = find.descendant(
            of: composer,
            matching: find.text('翻页的人'),
          );
          final handle = find.descendant(
            of: composer,
            matching: find.textContaining('@read'),
          );
          identity(t, quote, '翻页的人', '$pre composer quoted author');
          identity(t, handle, '@read', '$pre composer quoted handle');
          final p = CampusPalette.of(t.element(handle));
          final meta = renderedInk(t, handle, '·');
          expect(
            meta,
            p.secondaryText,
            reason: 'timestamp remains metadata, not user id',
          );
          await advancedShot(t, root, name: '$pre-02-compose-quote-handle');
          await t.tap(find.byTooltip('收起回复').hitTestable());
          await qaSettle(t);
          expect(composer, findsNothing);
          Navigator.of(t.element(detail)).pop();
          await qaSettle(t);
          await actual.openReply(t, half: true);
          final sheet = actual.sheet;
          if (dark) {
            // With 200% fonts, the middle detent cannot show every real
            // reply and the original-post row simultaneously. Physically
            // lift the actual grab to its existing maximum detent first,
            // just as a reader can, rather than inspect an offscreen row.
            final grab = find.byKey(const ValueKey('discussion-grab'));
            final g = await t.startGesture(t.getCenter(grab));
            for (var i = 0; i < 20; i++) {
              await g.moveBy(const Offset(0, -17));
              await t.pump(const Duration(milliseconds: 30));
            }
            await g.up();
            await qaSettle(t);
            final detent = t.widget<DraggableScrollableSheet>(
              find.byKey(const ValueKey('discussion-detents')),
            );
            expect(detent.controller!.size, closeTo(.96, .02));
          }
          final sheetAuthor = find.descendant(
            of: find.byKey(const ValueKey('discussion-source')),
            matching: find.text('翻页的人'),
          );
          if (dark) {
            final list = find.byKey(const ValueKey('discussion-list'));
            for (var i = 0; i < 4 && sheetAuthor.evaluate().isEmpty; i++) {
              await t.drag(list.hitTestable(), const Offset(0, 110));
              await qaSettle(t);
            }
          }
          await reveal(t, sheetAuthor, sheet);
          identity(t, sheetAuthor, '翻页的人', '$pre discussion quoted author');
          final sheetReply = find
              .descendant(of: sheet, matching: find.text('球场边见'))
              .first;
          await reveal(t, sheetReply, sheet);
          identity(t, sheetReply, '球场边见', '$pre discussion reply');
          await advancedShot(t, root, name: '$pre-03-discussion-identities');
          await t.tap(find.byTooltip('关闭讨论').hitTestable());
          await qaSettle(t);
          expect(sheet, findsNothing);

          // Use the same real DirectMessages facade used by the production
          // profile/drawer, with an explicit fixture disk, no real server.
          unawaited(
            DirectMessages.open(
              t.element(find.byType(HomeShell)),
              storage: _Disk(),
            ),
          );
          await qaSettle(t);
          final inbox = find.byType(DirectMessagesPage);
          expect(inbox, findsOneWidget);
          final search = find.descendant(
            of: find.byKey(const Key('direct-search')),
            matching: find.byType(EditableText),
          );
          await t.enterText(search, '@orbit');
          await qaSettle(t);
          final contactRow = find.descendant(
            of: inbox,
            matching: find.byWidgetPredicate(
              (w) => w is MediaContactRow && w.label == '晚风与星轨',
            ),
          );
          final person = find.descendant(
            of: contactRow,
            matching: find.text('晚风与星轨'),
          );
          final userId = find.descendant(
            of: contactRow,
            matching: find.text('@orbit'),
          );
          await reveal(t, person, inbox);
          identity(t, person, '晚风与星轨', '$pre contact label');
          identity(t, userId, '@orbit', '$pre contact handle');
          await advancedShot(t, root, name: '$pre-04-contact-name-handle');
          await t.tap(person.hitTestable());
          await qaSettle(t);
          final dm = find.byType(DirectThreadPage);
          expect(dm, findsOneWidget);
          final title = find.descendant(of: dm, matching: find.text('晚风与星轨'));
          identity(t, title, '晚风与星轨', '$pre thread title');
          expect(find.text('尚未记录联系请求'), findsOneWidget);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          expect(
            t.widget<DirectThreadPage>(dm).store.thread('orbit')!.contact,
            DirectContact.localRequest,
          );
          final contactStatus = dark
              ? find.text('联系请求未发送')
              : find.textContaining('对方未收到');
          expect(contactStatus, findsOneWidget);
          final statusPalette = CampusPalette.of(t.element(contactStatus));
          expect(
            renderedInk(t, contactStatus, dark ? '联系请求未发送' : '对方未收到'),
            statusPalette.secondaryText,
          );
          // Compact text is intentional at 200%; the full privacy label
          // remains on the actual Semantics node in both modes.
          expect(find.bySemanticsLabel('本机联系请求 · 对方未收到、未同意'), findsOneWidget);
          await advancedShot(t, root, name: '$pre-05-private-title-state');
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(inbox, findsOneWidget);
          final row = find.descendant(of: inbox, matching: find.text('晚风与星轨'));
          await reveal(t, row, inbox);
          identity(t, row, '晚风与星轨', '$pre saved conversation label');
          final status = find.descendant(
            of: inbox,
            matching: find.text('联系请求未发送'),
          );
          expect(status, findsOneWidget);
          final dp = CampusPalette.of(t.element(status));
          expect(renderedInk(t, status, '联系请求未发送'), dp.secondaryText);
          await advancedShot(t, root, name: '$pre-06-conversation-name-status');
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
        } finally {
          semantics.dispose();
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}
