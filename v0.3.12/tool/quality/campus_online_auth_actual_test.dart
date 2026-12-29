// Actual production CampusOnlineApp/auth UI with controlled, injected
// synthetic service responses. No legacy ForumStore or genuine credentials.
// Real loopback wire protocol is independently exercised in twelve tests;
// controlled Future gates here test the real Flutter entry and lifecycle.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_online_app.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import '../quality/advanced_test_support.dart';

const _phone = '00000000000', _code = '000000', _name = '合成测试成员';
const _challenge = 'qa-service-challenge', _token = 'qa-not-real-token';
const _uid = 'qa-service-member-701';

class _Call {
  _Call(
    this.operation,
    this.body,
    this.accessToken,
    this.mutationId,
    this.cancellation,
  );
  final CampusOperation operation;
  final Map<String, Object?> body;
  final String? accessToken, mutationId;
  final CampusCancellation? cancellation;
  final response = Completer<Map<String, Object?>>();
}

class _UiService implements CampusBackend {
  final calls = <_Call>[];
  bool closed = false;
  @override
  bool get configured => !closed;
  @override
  Uri get origin => Uri.parse('https://qa.invalid'); // not contacted
  @override
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) {
    final c = _Call(
      operation,
      Map<String, Object?>.of(body),
      accessToken,
      mutationId,
      cancellation,
    );
    calls.add(c);
    // Deliberately don't auto-complete or cancel: product must ignore stale
    // responses itself even if the underlying test transport answers late.
    return c.response.future;
  }

  List<_Call> of(CampusOperation op) =>
      calls.where((c) => c.operation == op).toList();
  @override
  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    String? accessToken,
    CampusCancellation? cancellation,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  void close() {
    closed = true;
  }
}

Map<String, Object?> _ack({DateTime? expiry}) => {
  'accessToken': _token,
  'expiresAt': (expiry ?? DateTime.now().toUtc().add(const Duration(hours: 1)))
      .toIso8601String(),
  'member': {
    'id': _uid,
    'classId': 'qa-class',
    'name': '服务已匹配测试成员',
    'handle': 'qa-service-member',
    'role': 'teacher',
  },
  'capabilities': ['feed.read'],
};

// Test-only authenticated home injected into the actual production entry.
// It does not connect any service or seed sample content, and allows a real
// route+request to demonstrate Navigator teardown after authority changes.
class _AuthorityHome extends StatefulWidget {
  const _AuthorityHome(this.session);
  final CampusSessionController session;
  @override
  State<_AuthorityHome> createState() => _AuthorityHomeState();
}

class _AuthorityHomeState extends State<_AuthorityHome> {
  @override
  Widget build(BuildContext context) {
    final actual = CampusBackendScope.of(context);
    return Scaffold(
      key: const Key('qa-authority-home'),
      body: Column(
        children: [
          Text(actual.session!.memberId, key: const Key('qa-server-id')),
          Text('role:${actual.session!.role}'),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => _PrivateProbe(actual)),
            ),
            child: const Text('打开受保护测试页'),
          ),
        ],
      ),
    );
  }
}

class _PrivateProbe extends StatelessWidget {
  const _PrivateProbe(this.session);
  final CampusSessionController session;
  @override
  Widget build(BuildContext context) => Scaffold(
    key: const Key('qa-protected-route'),
    body: Column(
      children: [
        const Text('仅当前测试会话可见'),
        TextButton(
          onPressed: () async {
            try {
              await session.request(CampusOperation.feed);
            } on CampusApiFailure {
              /*actual shell reflects authority*/
            }
          },
          child: const Text('请求受保护内容'),
        ),
        TextButton(
          onPressed: () async {
            try {
              await session.signOut();
            } on CampusApiFailure {
              /*local UI must already be cleared*/
            }
          },
          child: const Text('退出登录'),
        ),
      ],
    ),
  );
}

Finder _key(String name) => find.byKey(Key('campus-sign-in-$name'));
Finder _native(String name) =>
    find.descendant(of: _key(name), matching: find.byType(TextField));
Finder _editable(String name) =>
    find.descendant(of: _key(name), matching: find.byType(EditableText));
Future<void> _show(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    final scrollable = find.byType(Scrollable).hitTestable().first;
    await t.scrollUntilVisible(f, 140, scrollable: scrollable, maxScrolls: 18);
  } else if (f.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(f);
  }
  await qaSettle(t);
  expect(f.hitTestable(), findsOneWidget);
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await _show(t, f);
  await t.tap(f.hitTestable());
  await t.pump();
}

Future<void> _input(WidgetTester t, String field, String value) async {
  await _show(t, _native(field));
  await t.tap(_native(field).hitTestable());
  await t.pump();
  await t.enterText(_native(field), value);
  await t.pump();
  expect(t.widget<TextField>(_native(field)).controller!.text, value);
}

Future<void> _mount(
  WidgetTester t,
  GlobalKey root,
  AppearanceController appearance,
  CampusSessionController session, {
  bool nativeLaunch = false,
}) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: root,
      child: CampusOnlineApp(
        appearance: appearance,
        session: session,
        nativeLaunch: nativeLaunch,
        authenticatedBuilder: (_, s) => _AuthorityHome(s),
      ),
    ),
  );
  await qaSettle(t);
}

void _noDemo() {
  expect(find.byKey(const Key('campus-sign-in-local')), findsNothing);
  expect(find.textContaining('进入本机体验'), findsNothing);
  expect(find.textContaining('本机表单演示'), findsNothing);
  expect(find.byType(ForumScope), findsNothing);
  expect(find.text('光影社'), findsNothing);
}

void _assertUnauth() {
  expect(find.byType(CampusSignInPage), findsOneWidget);
  _noDemo();
  expect(find.byKey(const Key('qa-authority-home')), findsNothing);
  expect(find.byKey(const Key('qa-protected-route')), findsNothing);
  for (final s in ['name', 'phone', 'code']) {
    expect(_native(s), findsOneWidget);
    expect(_native(s).evaluate().single.widget, isA<TextField>());
    expect(
      (_native(s).evaluate().single.widget as TextField).controller!.text,
      isEmpty,
    );
  }
}

Future<void> _finish(
  WidgetTester t,
  AppearanceController a,
  CampusSessionController c,
) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  c.dispose();
  a.dispose();
}

void main() {
  testWidgets(
    'production welcome, unconfigured sign-in disables actual fields and cannot enter seeded legacy or fake SMS',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final a = AppearanceController.memory(
        initialDark: false,
        welcomePending: true,
      );
      final c = CampusSessionController(
        backend: const UnavailableCampusBackend(),
      );
      final root = GlobalKey();
      try {
        await _mount(t, root, a, c);
        expect(find.byType(CampusWelcome), findsOneWidget);
        expect(find.textContaining('本机体验版'), findsNothing);
        expect(find.textContaining('当前未连接审核服务'), findsNothing);
        await advancedShot(t, root, name: 'online-01-production-welcome');
        await _tap(t, find.byKey(const Key('welcome-complete')));
        await qaSettle(t);
        _assertUnauth();
        expect(c.session, isNull);
        expect(find.text('服务暂不可用'), findsOneWidget);
        for (final s in ['name', 'phone', 'code']) {
          final native = t.widget<TextField>(_native(s));
          expect(native.enabled, isFalse);
          expect(native.enableIMEPersonalizedLearning, isFalse);
        }
        expect(t.widget<TextButton>(_key('sms')).onPressed, isNull);
        expect(t.widget<TextButton>(_key('submit')).onPressed, isNull);
        await advancedShot(t, root, name: 'online-02-unconfigured-gate');
        await _tap(t, find.text('服务连接'));
        await qaSettle(t);
        expect(find.text('未配置服务'), findsOneWidget);
        final actualCheck = find.byKey(const Key('campus-service-check'));
        expect(actualCheck, findsOneWidget);
        expect(t.widget<OutlinedButton>(actualCheck).onPressed, isNull);
        await advancedShot(t, root, name: 'online-03-unconfigured-service');
        await _tap(t, find.byTooltip('Back'));
        await qaSettle(t);
        _assertUnauth();
        expect(c.session, isNull);
      } finally {
        await _finish(t, a, c);
      }
    },
  );

  for (final narrow in [false, true]) {
    testWidgets(
      'actual ${narrow ? '320dp 200% reduced' : 'ordinary'} server login: ACK-only timer/authority and 401 clears entire real Navigator',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final a = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final service = _UiService();
        final c = CampusSessionController(backend: service);
        final root = GlobalKey();
        final tag = narrow ? 'narrow' : 'ordinary';
        try {
          await _mount(t, root, a, c);
          _assertUnauth();
          // Real native focus, Chinese composition and commit at system text
          // scale; no fake caret/IME. Field policy remains privacy-safe.
          await _show(t, _native('name'));
          await t.tap(_native('name').hitTestable());
          await t.pump();
          final nameState = t.state<EditableTextState>(_editable('name'));
          final native = t.widget<TextField>(_native('name'));
          expect(native.enableIMEPersonalizedLearning, isFalse);
          expect(native.autofillHints, isNull);
          expect(native.autocorrect, isFalse);
          expect(native.enableSuggestions, isFalse);
          if (narrow) {
            t.view.viewInsets = const FakeViewPadding(bottom: 440);
            await t.pump();
            expect(
              t.getSize(_key('name')).height,
              greaterThanOrEqualTo(47.999),
            );
          }
          t.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'ce',
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange(start: 0, end: 2),
            ),
          );
          await t.pump();
          expect(
            nameState.widget.controller.value.composing,
            const TextRange(start: 0, end: 2),
          );
          t.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: _name,
              selection: TextSelection.collapsed(offset: _name.length),
            ),
          );
          await t.pump();
          expect(nameState.widget.controller.text, _name);
          final caret = nameState.renderEditable.localToGlobal(
            nameState.renderEditable
                .getLocalRectForCaret(
                  nameState.textEditingValue.selection.extent,
                )
                .center,
          );
          final visibleBottom =
              t.view.physicalSize.height / t.view.devicePixelRatio -
              (narrow ? 220 : 0);
          expect(caret.dy, lessThan(visibleBottom));
          expect(caret.dy, greaterThanOrEqualTo(0));
          final hits = HitTestResult();
          t.binding.hitTestInView(hits, caret, t.view.viewId);
          expect(
            hits.path.any((x) => identical(x.target, nameState.renderEditable)),
            isTrue,
          );
          await advancedShot(t, root, name: '$tag-online-native-IME');
          if (narrow) {
            t.view.viewInsets = FakeViewPadding.zero;
            await t.pump();
          }
          await _input(t, 'phone', _phone);
          await _input(t, 'code', _code);
          await _tap(t, _key('submit'));
          await t.pump();
          expect(service.of(CampusOperation.verifyOtp), isEmpty);
          expect(find.text('请先获取验证码'), findsOneWidget);
          // Real pending challenge, no fake timer or authority before ACK.
          await _tap(t, _key('sms'));
          await t.pump();
          expect(service.of(CampusOperation.requestOtp), hasLength(1));
          expect(c.session, isNull);
          expect(t.widget<TextButton>(_key('sms')).onPressed, isNull);
          expect(t.widget<TextButton>(_key('submit')).onPressed, isNull);
          expect(find.text('正在加载'), findsOneWidget);
          expect(find.text('2 s'), findsNothing);
          final first = service.of(CampusOperation.requestOtp).single;
          expect(first.body, {'phone': _phone});
          expect(first.accessToken, isNull);
          expect(first.mutationId, isNotEmpty);
          first.response.complete({
            'accepted': false,
            'challengeId': _challenge,
          });
          await t.pump();
          await qaSettle(t);
          expect(c.session, isNull);
          expect(t.widget<TextButton>(_key('sms')).onPressed, isNotNull);
          expect(find.text('2 s'), findsNothing);
          await _tap(t, _key('sms'));
          await t.pump();
          final retry = service.of(CampusOperation.requestOtp).last;
          expect(service.of(CampusOperation.requestOtp), hasLength(2));
          expect(retry.mutationId, first.mutationId);
          retry.response.complete({
            'accepted': true,
            'challengeId': _challenge,
            'retryAfterSeconds': 2,
          });
          await t.pump();
          expect(find.text('2 s'), findsOneWidget);
          expect(find.text('验证码请求已受理'), findsOneWidget);
          expect(t.widget<TextButton>(_key('sms')).onPressed, isNull);
          expect(c.session, isNull);
          await advancedShot(t, root, name: '$tag-online-ack-timer');
          await t.pump(const Duration(seconds: 1));
          expect(find.text('1 s'), findsOneWidget);
          await t.pump(const Duration(seconds: 1));
          expect(t.widget<TextButton>(_key('sms')).onPressed, isNotNull);
          expect(service.of(CampusOperation.requestOtp), hasLength(2));
          await _input(t, 'code', _code);
          await _tap(t, _key('submit'));
          await t.pump();
          expect(service.of(CampusOperation.verifyOtp), hasLength(1));
          expect(c.session, isNull);
          expect(find.byKey(const Key('qa-authority-home')), findsNothing);
          final verify = service.of(CampusOperation.verifyOtp).single;
          expect(verify.body, {
            'name': _name,
            'phone': _phone,
            'code': _code,
            'challengeId': _challenge,
          });
          expect(verify.accessToken, isNull);
          expect(verify.mutationId, isNotEmpty);
          verify.response.complete(_ack());
          await t.pump();
          await qaSettle(t);
          expect(c.session!.memberId, _uid);
          expect(c.session!.role, 'teacher');
          expect(find.byKey(const Key('qa-authority-home')), findsOneWidget);
          expect(find.byType(CampusSignInPage), findsNothing);
          expect(find.text(_uid), findsOneWidget);
          expect(find.text('role:teacher'), findsOneWidget);
          _noDemo();
          await advancedShot(t, root, name: '$tag-online-auth-verified');
          await _tap(t, find.text('打开受保护测试页'));
          await qaSettle(t);
          expect(find.byKey(const Key('qa-protected-route')), findsOneWidget);
          await _tap(t, find.text('请求受保护内容'));
          await t.pump();
          final protected = service.of(CampusOperation.feed).single;
          expect(protected.accessToken, _token);
          protected.response.completeError(
            const CampusApiFailure(
              CampusFailureKind.unauthenticated,
              status: 401,
            ),
          );
          await t.pump();
          await qaSettle(t);
          expect(c.session, isNull);
          _assertUnauth();
          expect(find.text('仅当前测试会话可见'), findsNothing);
          expect(find.text(_uid), findsNothing);
          await advancedShot(t, root, name: '$tag-online-401-sign-in');
        } finally {
          await _finish(t, a, c);
        }
      },
    );
  }

  for (final expiry in [false, true]) {
    testWidgets(
      'actual production navigator ${expiry ? 'expires' : 'signs out'} before access to prior route, no legacy fallback',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final a = AppearanceController.memory(
              initialDark: false,
              welcomePending: false,
            ),
            s = _UiService();
        final c = CampusSessionController(backend: s);
        final root = GlobalKey();
        try {
          final auth = c.verifyOtp(
            name: _name,
            phone: _phone,
            code: _code,
            challengeId: _challenge,
            mutationId: 'qaDirectVerify001',
          );
          final expires = DateTime.now().toUtc().add(
            expiry ? const Duration(minutes: 1) : const Duration(hours: 1),
          );
          s
              .of(CampusOperation.verifyOtp)
              .single
              .response
              .complete(_ack(expiry: expires));
          await auth;
          await _mount(t, root, a, c);
          expect(find.byKey(const Key('qa-authority-home')), findsOneWidget);
          await _tap(t, find.text('打开受保护测试页'));
          await qaSettle(t);
          expect(find.byKey(const Key('qa-protected-route')), findsOneWidget);
          if (expiry) {
            await t.pump(const Duration(minutes: 1, seconds: 1));
            await qaSettle(t);
          } else {
            await _tap(t, find.text('退出登录'));
            await t.pump();
            await qaSettle(t);
            expect(s.of(CampusOperation.logout), hasLength(1));
            final logout = s.of(CampusOperation.logout).single;
            expect(logout.accessToken, _token);
            expect(c.session, isNull);
            _assertUnauth();
            logout.response.complete({'ok': true});
            await t.pump();
            await qaSettle(t);
          }
          expect(c.session, isNull);
          _assertUnauth();
          expect(find.text('仅当前测试会话可见'), findsNothing);
          await advancedShot(
            t,
            root,
            name: expiry
                ? 'online-expired-cleared-route'
                : 'online-logout-cleared-route',
          );
        } finally {
          await _finish(t, a, c);
        }
      },
    );
  }
}
