import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/direct_messages/server_direct_pages.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';

import 'advanced_test_support.dart';

Map<String, Object?> _sessionData() => {
  'accessToken': 'fixture-access-token-never-real',
  'member': {
    'id': 'fixture-member',
    'name': '开发夹具',
    'handle': 'fixture',
    'classId': 'fixture-class',
    'role': 'student',
  },
  'expiresAt': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
  'capabilities': ['sendPrivateMessage'],
};
Map<String, Object?> _conversation() => {
  'id': 'conversation-fixture',
  'peer': {'id': 'peer-fixture', 'name': '示例联系人'},
  'contact': 'accepted',
  'updatedAt': '2030-01-01T10:00:00Z',
};
Map<String, Object?> _message(
  String id,
  String text, {
  List<Object?> media = const [],
}) => {
  'id': id,
  'senderId': 'fixture-member',
  'text': text,
  'createdAt': '2030-01-01T10:00:00Z',
  'media': media,
};

Future<void> _login(CampusSessionController session) => session
    .verifyOtp(
      name: '开发测试',
      phone: 'fixture-phone',
      code: 'fixture-code',
      challengeId: 'fixture-challenge',
    )
    .then<void>((_) {});

class _GateBackend implements CampusBackend {
  final sentBodies = <Map<String, Object?>>[];
  final sentKeys = <String>[];
  Completer<Map<String, Object?>>? gate;
  @override
  bool get configured => true;
  @override
  Uri? get origin => null;
  @override
  Future<Map<String, Object?>> request(
    CampusOperation op, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (op == CampusOperation.verifyOtp) return _sessionData();
    if (op == CampusOperation.conversations)
      return {
        'items': [_conversation()],
      };
    if (op == CampusOperation.conversationMessages) return {'items': []};
    if (op == CampusOperation.sendMessage) {
      expect(accessToken, 'fixture-access-token-never-real');
      expect(resourceId, 'conversation-fixture');
      sentBodies.add(body);
      sentKeys.add(mutationId!);
      gate = Completer<Map<String, Object?>>();
      return gate!.future;
    }
    throw const CampusApiFailure(CampusFailureKind.unsupported);
  }

  @override
  Future<Map<String, Object?>> upload(
    String id,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  Future<CampusMediaStream> readMedia(
    String id, {
    String? accessToken,
    CampusCancellation? cancellation,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  void close() {}
}

void main() {
  testWidgets(
    'production private entry without backend has no local demo or sent messages',
    (t) async {
      final session = CampusSessionController(
        backend: const UnavailableCampusBackend(),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: ServerDirectMessagesPage(controller: session),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('私聊服务暂不可用'), findsOneWidget);
      expect(find.text('选择本机示例联系人'), findsNothing);
      expect(find.byTooltip('发送消息'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'actual production server private route waits for ACK, keeps failed draft, retries stable key and clears on logout',
    (t) async {
      advancedViewport(t, narrow: true);
      await advancedCjk(t);
      final backend = _GateBackend(),
          session = CampusSessionController(backend: backend);
      await _login(session);
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildXTheme(brightness: Brightness.light),
            home: ServerDirectMessagesPage(
              controller: session,
              peerId: 'peer-fixture',
            ),
          ),
        ),
      );
      await qaSettle(t);
      final input = find.descendant(
        of: find.byKey(const ValueKey('server-direct-message-draft')),
        matching: find.byType(EditableText),
      );
      expect(input, findsOneWidget);
      final send = find.byTooltip('发送消息');
      await t.enterText(input, '测试消息');
      await qaSettle(t);
      await t.tap(send.hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(backend.sentBodies, hasLength(1));
      final center = find.byKey(const ValueKey('send-outcome-feedback'));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.loading,
      );
      expect(find.text('正在加载'), findsOneWidget);
      expect(
        find.byType(SelectableText),
        findsNothing,
        reason: 'no fake message before authoritative ACK',
      );
      await advancedShot(
        t,
        root,
        name: 'server-direct-01-real-pending-fixture',
      );
      backend.gate!.complete({'accepted': false});
      await t.pump();
      await t.pump(const Duration(milliseconds: 420));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.failure,
      );
      expect(t.widget<EditableText>(input).controller.text, '测试消息');
      expect(
        find.textContaining('发送状态待确认'),
        findsNothing,
        reason:
            'explicit server rejection is not an ambiguous transport result',
      );
      expect(find.byType(SelectableText), findsNothing);
      await advancedShot(t, root, name: 'server-direct-02-rejected-fixture');
      await t.tap(send.hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      expect(backend.sentKeys.first, backend.sentKeys.last);
      backend.gate!.complete({
        'accepted': true,
        'message': _message('message-fixture', '测试消息'),
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 420));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.success,
      );
      expect(find.byType(SelectableText), findsOneWidget);
      expect(t.widget<EditableText>(input).controller.text, isEmpty);
      expect(find.text('发送成功'), findsOneWidget);
      expect(find.textContaining('本机'), findsNothing);
      await advancedShot(t, root, name: 'server-direct-03-accepted-fixture');
      session.clear();
      await t.pump();
      expect(find.byType(SelectableText), findsNothing);
      expect(find.text('测试消息'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}
