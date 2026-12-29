// Actual 0.3.12 expanded reply. The original quote author and handle are
// readable at system 200% without changing their authority or identity ink.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;
import 'offline_0312_discussion_identity_test.dart' as identity;

bool get strict => Platform.environment['OFFLINE_QUOTE_ID_REFLOW'] == '1';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      '0312 ${narrow ? "320/200 dark" : "396 light"} actual reply quote full identity and native handoff',
      (t) async {
        final (store, appearance, root, _) = await actual.mount(
          t,
          narrow: narrow,
          reduced: narrow,
        );
        final pre = narrow ? 'narrow' : 'ordinary';
        try {
          appearance.setMode(
            narrow ? CampusAppearanceMode.dark : CampusAppearanceMode.light,
          );
          await qaSettle(t);
          await actual.openReply(t, half: false);
          final compact = t.state<EditableTextState>(actual.nativeCompact);
          await t.enterText(actual.nativeCompact, '原来的真草稿');
          await qaSettle(t);
          await t.tap(find.byTooltip('全屏回复').hitTestable());
          await qaSettle(t);
          final composer = find.byType(ComposeScreen);
          expect(composer, findsOneWidget);
          final native = t.state<EditableTextState>(actual.nativeExpanded);
          expect(native.widget.controller.text, '原来的真草稿');
          final author = find.descendant(
            of: composer,
            matching: find.text('翻页的人'),
          );
          final handle = find.descendant(
            of: composer,
            matching: find.textContaining('@read'),
          );
          expect(author, findsOneWidget);
          expect(handle, findsOneWidget);
          final real = t.renderObject<RenderParagraph>(handle);
          final string = real.text.toPlainText();
          final index = string.indexOf('@read');
          expect(index, greaterThanOrEqualTo(0));
          final endBoxes = real.getBoxesForSelection(
            TextSelection(baseOffset: index + 4, extentOffset: index + 5),
          );
          final full =
              !real.didExceedMaxLines &&
              endBoxes.isNotEmpty &&
              endBoxes.every(
                (b) =>
                    b.right <= real.size.width + 1 &&
                    b.bottom <= real.size.height + 1,
              );
          final palette = CampusPalette.of(t.element(handle));
          expect(identity.renderedInk(t, author, '翻页的人'), palette.identityText);
          expect(
            identity.renderedInk(t, handle, '@read'),
            palette.identityText,
          );
          expect(identity.renderedInk(t, handle, '·'), palette.secondaryText);
          print(
            'R10_QUOTE $pre full=$full overflow=${real.didExceedMaxLines} endBoxes=${endBoxes.length} author=${t.getRect(author)} handle=${t.getRect(handle)}',
          );
          if (strict) {
            expect(full, true);
            if (narrow)
              expect(
                t.getRect(handle).top,
                greaterThanOrEqualTo(t.getRect(author).bottom - .5),
              );
          }
          expect(
            t.getSize(actual.submitButton).shortestSide,
            greaterThanOrEqualTo(48),
          );
          await advancedShot(t, root, name: '$pre-01-quote-identity');
          // Real native keyboard metrics and controller; the taller quote
          // never replaces the underlying text editor or loses its draft.
          await t.tap(actual.nativeExpanded.hitTestable());
          t.view.viewInsets = FakeViewPadding(bottom: narrow ? 640 : 480);
          await qaSettle(t);
          expect(
            t.state<EditableTextState>(actual.nativeExpanded),
            same(native),
          );
          expect(native.widget.controller.text, '原来的真草稿');
          expect(native.widget.focusNode.hasFocus, true);
          await t.enterText(actual.nativeExpanded, '保留完整ID后的真草稿');
          await qaSettle(t);
          await advancedShot(t, root, name: '$pre-02-real-ime-draft');
          t.view.viewInsets = const FakeViewPadding();
          await qaSettle(t);
          expect(find.byTooltip('收起回复').hitTestable(), findsOneWidget);
          await t.tap(find.byTooltip('收起回复').hitTestable());
          await qaSettle(t);
          expect(composer, findsNothing);
          expect(
            t.state<EditableTextState>(actual.nativeCompact),
            same(compact),
          );
          expect(compact.widget.controller.text, '保留完整ID后的真草稿');
          expect(
            store.replies.where((r) => r.postId == actual.postId),
            hasLength(2),
          );
          await advancedShot(t, root, name: '$pre-03-returned-draft');
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}
