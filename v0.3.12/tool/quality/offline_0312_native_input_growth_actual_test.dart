// Actual production offline inputs. Measure native RenderEditable's own glyph
// boxes and actual root raster before any elapsed growth animation. No text
// heuristics, no simulated messages or second editable widget.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/cd_style.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_NATIVE_GROWTH'] != '0';

class _LocalDisk implements DirectMessageStorage {
  String? raw;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async => raw = json;
}

Finder growth(Finder native) =>
    find.ancestor(of: native, matching: find.byType(ComposerInputGrowth)).first;

class _LineSample {
  const _LineSample(
    this.inside,
    this.ink,
    this.frame,
    this.line,
    this.nativeHeight,
  );
  final List<bool> inside;
  final List<int> ink;
  final Rect frame;
  final double line, nativeHeight;
}

Future<_LineSample> lineSample(
  WidgetTester t,
  GlobalKey root,
  Finder native,
  String name, {
  required bool dark,
  required List<String> lines,
}) async {
  expect(native, findsOneWidget);
  final state = t.state<EditableTextState>(native);
  final render = state.renderEditable;
  final frame = t.getRect(growth(native));
  final raster = await advancedShot(t, root, name: name);
  final painted = <bool>[], ink = <int>[];
  var offset = 0;
  for (final line in lines) {
    final boxes = render.getBoxesForSelection(
      TextSelection(baseOffset: offset, extentOffset: offset + line.length),
    );
    expect(boxes, isNotEmpty, reason: 'actual native line glyph boxes');
    final rect = boxes
        .map(
          (b) => MatrixUtils.transformRect(
            render.getTransformTo(null),
            b.toRect(),
          ),
        )
        .reduce((a, b) => a.expandToInclude(b));
    final visible =
        frame.inflate(.85).contains(rect.topLeft) &&
        frame.inflate(.85).contains(rect.bottomRight);
    painted.add(visible);
    final overlap = frame.intersect(rect);
    var count = 0;
    if (!overlap.isEmpty) {
      for (var y = overlap.top.ceil(); y < overlap.bottom.floor(); y++) {
        for (var x = overlap.left.ceil(); x < overlap.right.floor(); x++) {
          final l = raster.lumaOf(Offset(x + .5, y + .5));
          if (dark ? l > .6 : l < .24) count++;
        }
      }
    }
    ink.add(count);
    offset += line.length + 1;
  }
  final caret = MatrixUtils.transformRect(
    render.getTransformTo(null),
    render.getLocalRectForCaret(state.widget.controller.selection.extent),
  );
  print(
    'NATIVE_GROWTH $name frame=$frame nativeHeight=${render.size.height} '
    'line=${render.preferredLineHeight} contained=$painted ink=$ink caret=$caret',
  );
  if (strict) {
    expect(
      painted.every((v) => v),
      isTrue,
      reason:
          'native existing and new glyphs must fit the very first real frame',
    );
    expect(
      ink.every((v) => v >= 8),
      isTrue,
      reason: 'actual root raster, not just the unclipped native layout',
    );
    expect(frame.inflate(1).contains(caret.center), isTrue);
  }
  return _LineSample(
    painted,
    ink,
    frame,
    render.preferredLineHeight,
    render.size.height,
  );
}

void nativeValue(
  WidgetTester t,
  String value, {
  TextSelection? selection,
  TextRange composing = TextRange.empty,
}) {
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: value,
      selection: selection ?? TextSelection.collapsed(offset: value.length),
      composing: composing,
    ),
  );
}

Future<void> focusNative(WidgetTester t, Finder finder) async {
  final field = find
      .ancestor(of: finder, matching: find.byType(TextField))
      .first;
  await t.showKeyboard(field);
  await t.pump();
}

Future<void> verifyGrowth(
  WidgetTester t,
  GlobalKey root,
  Finder native,
  String name, {
  required bool dark,
  required bool expanded,
}) async {
  await focusNative(t, native);
  final state = t.state<EditableTextState>(native);
  final controller = state.widget.controller;
  const one = '第一行';
  const two = ['第一行', '第二行'];
  const three = ['第一行', '第二行', '第三行'];
  nativeValue(t, one);
  await qaSettle(t);
  final single = await lineSample(
    t,
    root,
    native,
    '$name-00-one',
    dark: dark,
    lines: [one],
  );
  if (expanded) {
    final visual = t.getRect(
      find.descendant(of: actual.expanded, matching: find.byType(CdInputFrame)),
    );
    print(
      'EXPANDED_ONE $name visual=${visual.height} native=${single.nativeHeight} actualLine=${single.line}',
    );
    if (strict) {
      expect(visual.height, greaterThanOrEqualTo(48));
      expect(
        single.nativeHeight,
        lessThan(single.line * 1.8),
        reason:
            'the full-screen reply must not reserve an empty second native line',
      );
      // The 48dp surface is not a fake visual minimum: real padding
      // outside the short native line still focuses that exact editor.
      state.widget.focusNode.unfocus();
      await t.pump();
      await t.tapAt(visual.bottomCenter - const Offset(0, 2));
      await t.pump();
      expect(state.widget.focusNode.hasFocus, isTrue);
      expect(t.state<EditableTextState>(native), same(state));
      expect(controller.text, one);
      await qaSettle(t);
    }
  }
  nativeValue(t, two.join('\n'));
  await t.pump(); // zero virtual time; actual first render of the new line
  final firstTwo = await lineSample(
    t,
    root,
    native,
    '$name-01-add-first',
    dark: dark,
    lines: two,
  );
  expect(t.state<EditableTextState>(native), same(state));
  expect(controller.text, two.join('\n'));
  await t.pump(const Duration(milliseconds: 16));
  await lineSample(
    t,
    root,
    native,
    '$name-02-add-16ms',
    dark: dark,
    lines: two,
  );
  await qaSettle(t);
  final settledTwo = await lineSample(
    t,
    root,
    native,
    '$name-03-add-settled',
    dark: dark,
    lines: two,
  );
  if (strict) {
    for (var i = 0; i < 2; i++) {
      expect(
        firstTwo.ink[i],
        greaterThanOrEqualTo((settledTwo.ink[i] * .72).floor()),
      );
    }
  }
  if (expanded) {
    nativeValue(t, three.join('\n'));
    await t.pump();
    final firstThree = await lineSample(
      t,
      root,
      native,
      '$name-04-third-first',
      dark: dark,
      lines: three,
    );
    await qaSettle(t);
    final settled = await lineSample(
      t,
      root,
      native,
      '$name-05-third-settled',
      dark: dark,
      lines: three,
    );
    if (strict) {
      for (var i = 0; i < 3; i++) {
        expect(
          firstThree.ink[i],
          greaterThanOrEqualTo((settled.ink[i] * .72).floor()),
        );
      }
    }
  }
  // Genuine rapid deletion / re-insertion: no replacement native element or
  // hidden first line. Only surrounding visual space may settle.
  nativeValue(t, one);
  await t.pump();
  await lineSample(
    t,
    root,
    native,
    '$name-06-delete-first',
    dark: dark,
    lines: [one],
  );
  await t.pump(const Duration(milliseconds: 32));
  nativeValue(t, two.join('\n'));
  await t.pump();
  await lineSample(
    t,
    root,
    native,
    '$name-07-reverse-first',
    dark: dark,
    lines: two,
  );
  expect(t.state<EditableTextState>(native), same(state));
  // A real native composing range and middle selection bypass any optional
  // visual growth cue. The candidate never commits preedit or changes caret.
  const composition = '第一行\n候选';
  const sel = TextSelection.collapsed(offset: 5);
  const pre = TextRange(start: 4, end: 6);
  nativeValue(t, composition, selection: sel, composing: pre);
  await t.pump();
  expect(controller.value.composing, pre);
  expect(controller.selection, sel);
  expect(controller.text, composition);
  expect(t.state<EditableTextState>(native), same(state));
  if (expanded) expect(t.widget<CdPill>(actual.submit).onTap, isNull);
  await advancedShot(t, root, name: '$name-08-native-composition');
  // Finish composing without sending, retain one-line draft for next real
  // fullscreen handoff.
  nativeValue(t, one);
  await qaSettle(t);
  expect(controller.text, one);
  if (strict) {
    // True Flutter metrics change on the current real editor. No painted
    // imitation keyboard and no replacement native lease.
    final inset = t.view.viewInsets;
    final bottom = dark ? 380.0 : 520.0;
    t.view.viewInsets = FakeViewPadding(bottom: bottom);
    await t.pump(const Duration(milliseconds: 16));
    nativeValue(t, two.join('\n'));
    await t.pump();
    await lineSample(
      t,
      root,
      native,
      '$name-09-real-ime-first-grow',
      dark: dark,
      lines: two,
    );
    expect(t.state<EditableTextState>(native), same(state));
    t.view.viewInsets = inset;
    await t.pump(const Duration(milliseconds: 16));
    nativeValue(t, one);
    await qaSettle(t);
    expect(controller.text, one);
  }
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'real offline compact and expanded native growth ${narrow ? '320/200' : '396'}',
      (t) async {
        final (store, appearance, root, _) = await actual.mount(
          t,
          narrow: narrow,
        );
        final tag = narrow ? 'narrow-dark' : 'light';
        try {
          if (!narrow) {
            appearance.setMode(CampusAppearanceMode.light);
            await qaSettle(t);
          }
          await actual.openReply(t, half: false);
          await verifyGrowth(
            t,
            root,
            actual.nativeCompact,
            '$tag-compact',
            dark: narrow,
            expanded: false,
          );
          final open = find.byTooltip('全屏回复').hitTestable();
          expect(t.getSize(open).shortestSide, greaterThanOrEqualTo(48));
          await t.tap(open);
          await qaSettle(t);
          expect(
            t.widget<EditableText>(actual.nativeExpanded).controller.text,
            '第一行',
          );
          await verifyGrowth(
            t,
            root,
            actual.nativeExpanded,
            '$tag-expanded',
            dark: narrow,
            expanded: true,
          );
          expect(
            t.getSize(actual.submitButton).height,
            greaterThanOrEqualTo(48),
          );
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
    testWidgets(
      'real offline private native growth ${narrow ? '320/200' : '396'}',
      (t) async {
        final (store, appearance, root, _) = await actual.mount(
          t,
          narrow: narrow,
        );
        final tag = narrow ? 'narrow-dark' : 'light';
        try {
          if (!narrow) {
            appearance.setMode(CampusAppearanceMode.light);
            await qaSettle(t);
          }
          unawaited(
            DirectMessages.open(
              t.element(find.byType(HomeShell)),
              peerId: 'orbit',
              storage: _LocalDisk(),
            ),
          );
          await qaSettle(t);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final native = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          await verifyGrowth(
            t,
            root,
            native,
            '$tag-private',
            dark: narrow,
            expanded: false,
          );
          final send = find.descendant(
            of: find.byKey(const ValueKey('direct-message-save-local')),
            matching: find.byType(IconButton),
          );
          expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(48));
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}
