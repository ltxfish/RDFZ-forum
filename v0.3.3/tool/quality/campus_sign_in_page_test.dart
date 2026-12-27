// The current build has no identity gateway. Only synthetic values are used.
// These are actual native TextFields and route/control tests, not fake auth.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

Finder element(String suffix) => find.byKey(Key('campus-sign-in-$suffix'));
Finder field(String suffix) =>
    find.descendant(of: element(suffix), matching: find.byType(TextField));
TextField input(WidgetTester t, String suffix) =>
    t.widget<TextField>(field(suffix));

Future<void> tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await t.tap(target);
  await t.pump();
}

Future<void> enter(WidgetTester t, String suffix, String text) async {
  await tap(t, field(suffix));
  await t.enterText(field(suffix), text);
  await t.pump();
}

Future<void> capture(WidgetTester t, GlobalKey key, String file) async {
  final dir = Platform.environment['SIGN_IN_CAPTURE_DIR'];
  if (dir == null) return;
  Directory(dir).createSync(recursive: true);
  final rb = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$file.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

void main() {
  for (final tag in ['light', 'dark', 'narrow']) {
    final dark = tag == 'dark', narrow = tag == 'narrow';
    testWidgets(
      'real $tag sign-in form: ephemeral inputs, truthful unavailable SMS and login',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final messages = <String>[];
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          messages.add(call.method);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final root = GlobalKey();
        var entered = 0, back = 0;
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(
                brightness: dark ? Brightness.dark : Brightness.light,
              ).copyWith(platform: TargetPlatform.android),
              home: CampusSignInPage(
                onLocalExperience: () => entered++,
                onBack: () => back++,
              ),
            ),
          ),
        );
        await qaSettle(t);
        expect(find.byType(CampusSignInPage), findsOneWidget);
        expect(find.text('本机表单演示，未接入身份服务。请勿填写真实个人信息。'), findsOneWidget);
        expect(find.text('教师登录'), findsNothing);
        expect(find.text('学生登录'), findsNothing);
        expect(find.text('校领导'), findsNothing);
        for (final s in ['name', 'phone', 'code']) {
          final ctl = input(t, s);
          expect(ctl.enableIMEPersonalizedLearning, isFalse);
          expect(ctl.enableSuggestions, isFalse);
          expect(ctl.autocorrect, isFalse);
          expect(ctl.autofillHints, isNull);
          expect(ctl.controller!.text, isEmpty);
          await t.ensureVisible(field(s));
          await qaSettle(t);
          final size = t.getSize(field(s));
          expect(size.width, greaterThanOrEqualTo(48 - 1e-6));
          expect(size.height, greaterThanOrEqualTo(48 - 1e-6));
        }
        expect(input(t, 'name').keyboardType, TextInputType.name);
        expect(input(t, 'phone').keyboardType, TextInputType.phone);
        expect(input(t, 'code').keyboardType, TextInputType.number);
        await t.ensureVisible(element('back'));
        await qaSettle(t);
        await capture(t, root, '$tag-01-entry');

        for (final s in ['sms', 'submit', 'local', 'back']) {
          await t.ensureVisible(element(s));
          await qaSettle(t);
          final size = t.getSize(element(s));
          expect(size.width, greaterThanOrEqualTo(48 - 1e-6));
          expect(size.height, greaterThanOrEqualTo(48 - 1e-6));
          expect(element(s).hitTestable(), findsOneWidget);
        }
        // Verify a real error and focused field when data is missing.
        await tap(t, element('submit'));
        await qaSettle(t);
        expect(input(t, 'name').focusNode!.hasFocus, isTrue);
        expect(find.text('请输入姓名'), findsOneWidget);
        expect(entered, 0);

        // A real native IME preedit is not mistaken for an authenticated name.
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'yan',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 0, end: 3),
          ),
        );
        await t.pump();
        expect(
          input(t, 'name').controller!.value.composing,
          const TextRange(start: 0, end: 3),
        );
        await enter(t, 'name', '演示甲');
        await t.testTextInput.receiveAction(TextInputAction.next);
        await t.pump();
        expect(input(t, 'phone').focusNode!.hasFocus, isTrue);

        // The all-zero fixture is deliberately not a real phone subscriber.
        await enter(t, 'phone', '00000000000');
        await tap(t, element('sms'));
        await qaSettle(t);
        expect(find.text('身份服务未连接，短信未发送。'), findsOneWidget);
        expect(entered, 0);
        expect(messages, isEmpty);
        await tap(t, element('sms'));
        await qaSettle(t);
        expect(find.text('身份服务未连接，短信未发送。'), findsOneWidget);
        expect(find.textContaining('秒后'), findsNothing);
        expect(messages, isEmpty);
        await capture(t, root, '$tag-02-sms-unavailable');

        // FakeViewPadding is an actual Flutter window-inset dispatch; no OS
        // keyboard image is generated and no SMS/real identity is supplied.
        t.view.viewInsets = const FakeViewPadding(bottom: 440);
        await t.pump();
        await enter(t, 'code', '000000');
        await qaSettle(t);
        expect(input(t, 'code').controller!.text, '000000');
        expect(input(t, 'code').focusNode!.hasFocus, isTrue);
        await t.ensureVisible(field('code'));
        await qaSettle(t);
        final available =
            (t.view.physicalSize.height - t.view.viewInsets.bottom) /
            t.view.devicePixelRatio;
        expect(
          t.getRect(field('code')).bottom,
          lessThanOrEqualTo(available + .5),
        );
        await capture(t, root, '$tag-03-ime-geometry');
        expect(t.takeException(), isNull);

        await tap(t, element('submit'));
        t.view.viewInsets = const FakeViewPadding();
        await qaSettle(t);
        expect(find.text('身份服务未连接，无法验证或登录。'), findsOneWidget);
        expect(find.byType(CampusSignInPage), findsOneWidget);
        expect(entered, 0);
        expect(messages, isEmpty);
        await capture(t, root, '$tag-04-login-unavailable');
        await tap(t, element('local'));
        await qaSettle(t);
        expect(entered, 1);
        for (final s in ['name', 'phone', 'code']) {
          expect(input(t, s).controller!.text, isEmpty);
        }
        expect(messages, isEmpty);
        expect(back, 0);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'actual existing local forum settings opens sign-in, reopens empty and preserves local identity',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      const channel = MethodChannel('campus.local');
      final methods = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        return call.method == 'read' ? '{}' : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(),
          appearance = AppearanceController.memory(welcomePending: false);
      await t.runAsync(store.load);
      final before = store.me;
      await t.pumpWidget(ForumApp(store: store, appearance: appearance));
      await qaSettle(t);
      expect(find.byType(HomeShell), findsOneWidget);
      await t.tap(qaSemanticButton('我的').last);
      await qaSettle(t);
      await t.tap(qaSemanticButton('更多').first);
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      final count = methods.length;
      final launch = find.text('校园身份登录').hitTestable();
      expect(launch, findsOneWidget);
      await tap(t, launch);
      await qaSettle(t);
      expect(find.byType(CampusSignInPage), findsOneWidget);
      await enter(t, 'name', '演示乙');
      await enter(t, 'phone', '00000000000');
      await tap(t, element('sms'));
      await qaSettle(t);
      expect(find.text('身份服务未连接，短信未发送。'), findsOneWidget);
      await tap(t, element('back'));
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      expect(find.byType(CampusSignInPage), findsNothing);
      expect(identical(before, store.me), isTrue);
      await tap(t, find.text('校园身份登录').hitTestable());
      await qaSettle(t);
      for (final s in ['name', 'phone', 'code']) {
        expect(input(t, s).controller!.text, isEmpty);
      }
      await enter(t, 'name', '演示丙');
      // The real route back destroys the ephemeral form; reopening is empty.
      await Navigator.of(t.element(find.byType(CampusSignInPage))).maybePop();
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      await tap(t, find.text('校园身份登录').hitTestable());
      await qaSettle(t);
      for (final s in ['name', 'phone', 'code']) {
        expect(input(t, s).controller!.text, isEmpty);
      }
      await enter(t, 'code', '000000');
      await tap(t, element('local'));
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      expect(identical(before, store.me), isTrue);
      expect(methods.length, count);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      appearance.dispose();
      store.dispose();
    },
  );
}
