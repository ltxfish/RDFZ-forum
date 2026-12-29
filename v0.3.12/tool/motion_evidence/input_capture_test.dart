// Explicit Flutter evidence test outside the default regression directory.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/motion_attachment.dart';

class _Scene extends StatefulWidget {
  const _Scene({super.key, required this.controller, required this.focus});
  final TextEditingController controller;
  final FocusNode focus;
  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> {
  String? attachment = 'assets/campus.jpg';
  bool get hasAttachment => attachment != null;
  void remove() => setState(() => attachment = null);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        '输入组件验收',
        style: TextStyle(fontFamily: 'MotionEvidence', fontSize: 18, fontWeight: FontWeight.w600),
      ),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 21,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  child: const Text(
                    '我',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  '本班讨论',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const Spacer(),
                const Icon(Icons.lock_outline, size: 16),
                const SizedBox(width: 6),
                const Text('仅本班', style: TextStyle(fontSize: 13)),
              ],
            ),
            const SizedBox(height: 24),
            MotionTextField(
              key: const ValueKey('probe-input'),
              controller: widget.controller,
              focusNode: widget.focus,
              minLines: 3,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              cursorColor: const Color(0xff1089e8),
              cursorWidth: 2.4,
              cursorRadius: const Radius.circular(1.2),
              style: const TextStyle(
                fontFamily: 'MotionEvidence',
                fontFamilyFallback: ['MotionEmoji'],
                fontSize: 22,
                height: 1.46,
              ),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '附中有什么新鲜事？',
              ),
            ),
            MotionAttachment(
              identity: attachment,
              key: const ValueKey('attachment-probe'),
              topSpacing: 10,
              child: attachment == null
                  ? null
                  : Stack(
                      key: const ValueKey('real-photo'),
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.asset(
                            attachment!,
                            width: 350,
                            height: 180,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 7,
                          right: 7,
                          child: IconButton(
                            tooltip: '移除图片',
                            onPressed: remove,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                        ),
                      ],
                    ),
              onRemove: remove,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                IconButton(
                  tooltip: '添加示例图片',
                  onPressed: hasAttachment
                      ? null
                      : () => setState(() => attachment = 'assets/campus.jpg'),
                  icon: const Icon(Icons.photo_outlined),
                ),
                const Spacer(),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (context, value, _) => Text(
                    '${value.text.characters.length} / 280',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> loadEvidenceFonts(WidgetTester t) async {
  await t.runAsync(() async {
    const regular = String.fromEnvironment('MOTION_TEST_FONT');
    const emoji = String.fromEnvironment('MOTION_TEST_EMOJI');
    for (final (family, path) in [
      ('MotionEvidence', regular),
      ('MotionEmoji', emoji),
      (
        'MaterialIcons',
        'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
      ),
    ]) {
      if (path.isEmpty || !File(path).existsSync()) continue;
      final f = FontLoader(family)
        ..addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      await f.load();
    }
  });
}

void main() {
  testWidgets(
    'capture real Flutter caret, IME preedit and single attachment drag',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await loadEvidenceFonts(t);
      final c = TextEditingController.fromValue(
        const TextEditingValue(
          text: '校园讨论 ',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );
      final f = FocusNode();
      addTearDown(c.dispose);
      addTearDown(f.dispose);
      final root = GlobalKey();
      final scene = GlobalKey<_SceneState>();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: MaterialApp(
            theme: buildXTheme().copyWith(
              platform: TargetPlatform.android,
              textTheme: buildXTheme().textTheme.apply(
                fontFamily: 'MotionEvidence',
              ),
            ),
            home: _Scene(key: scene, controller: c, focus: f),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/campus.jpg'),
          scene.currentContext!,
        );
      });
      await t.showKeyboard(find.byType(TextField));
      await t.pump();
      await t.pump();
      final state = t.state<MotionTextFieldState>(
        find.byKey(const ValueKey('probe-input')),
      );
      final native = t.state<EditableTextState>(find.byType(EditableText));
      final dir = Directory('test/motion_evidence/frames');
      dir.createSync(recursive: true);
      int i = 0;
      final geometry = <Map<String, Object?>>[];
      Future<void> frame([int count = 1]) async {
        for (int j = 0; j < count; j++) {
          await t.pump(const Duration(milliseconds: 33));
          expect(t.takeException(), isNull);
          final selection = native.textEditingValue.selection;
          final target = selection.isValid && selection.isCollapsed
              ? native.renderEditable.getLocalRectForCaret(selection.extent)
              : null;
          geometry.add({
            'frame': i,
            'editorOriginX':native.renderEditable.localToGlobal(Offset.zero).dx,
            'editorOriginY':native.renderEditable.localToGlobal(Offset.zero).dy,
            'nativeCaretY':target?.top,
            'paintedCaretY':state.paintedCaretRect?.top,
            'nativeCaretX': target?.left,
            'paintedCaretX': state.paintedCaretRect?.left,
            'isMoving': state.isCaretMoving,
            'hasComposing':
                !c.value.composing.isCollapsed && c.value.composing.isValid,
          });
          final bytes = await t.runAsync(() async {
            final r =
                root.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final im = await r.toImage(pixelRatio: 2);
            final b = (await im.toByteData(format: ui.ImageByteFormat.png))!;
            im.dispose();
            return b.buffer.asUint8List();
          });
          File(
            '${dir.path}/${(i++).toString().padLeft(4, '0')}.png',
          ).writeAsBytesSync(bytes!);
        }
      }

      void input(String text, {TextRange composing = TextRange.empty}) {
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
            composing: composing,
          ),
        );
      }

      await frame(10);
      for (final ch in ['d', 'r', 'a', 'f', 't']) {
        input(c.text + ch);
        await frame(4);
      }
      expect(c.text, '校园讨论 draft');
      final base = c.text + ' ';
      input(
        base + 'zhong',
        composing: TextRange(start: base.length, end: base.length + 5),
      );
      await frame(14);
      expect(c.value.composing.isCollapsed, false);
      expect(state.isCaretMoving, false);
      input(
        base + 'zhongwen',
        composing: TextRange(start: base.length, end: base.length + 8),
      );
      await frame(13);
      input(base + '中文');
      await frame(12);
      input(c.text + ' 🙂');
      await frame(9);
      expect(c.value.composing, TextRange.empty);
      final draftText = c.text;
      final pos = native.renderEditable
          .getLocalRectForCaret(const TextPosition(offset: 7))
          .center;
      await t.longPressAt(native.renderEditable.localToGlobal(pos));
      await frame(14);
      expect(c.selection.isCollapsed, false);
      // dismiss the native toolbar without changing the real draft
      await t.tapAt(native.renderEditable.localToGlobal(const Offset(15, 35)));
      await frame(6);
      final center = t.getCenter(find.byKey(const ValueKey('real-photo')));
      final cancel = await t.startGesture(center);
      for (int x = 0; x < 6; x++) {
        await cancel.moveBy(const Offset(-13, 0));
        await frame();
      }
      await cancel.cancel();
      await frame(8);
      expect(scene.currentState!.hasAttachment, true);
      expect(c.text, draftText);
      final gesture = await t.startGesture(center);
      for (int x = 0; x < 11; x++) {
        await gesture.moveBy(const Offset(-23, 0));
        await frame();
      }
      await gesture.up();
      await frame(15);
      expect(scene.currentState!.hasAttachment, false);
      expect(c.text, draftText);
      expect(
        t.state<EditableTextState>(find.byType(EditableText)),
        same(native),
      );
      await frame(8);
      expect(geometry.where((v) => v['isMoving'] == true), isNotEmpty);
      expect(
        geometry.where(
          (v) => v['hasComposing'] == true && v['isMoving'] == true,
        ),
        isEmpty,
      );
      File(
        'test/motion_evidence/caret-geometry.json',
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(geometry));
      print('ACTUAL_FLUTTER_FRAMES=$i');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
