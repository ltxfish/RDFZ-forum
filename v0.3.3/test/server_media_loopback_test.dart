import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_repository.dart';
import 'package:tweaxy/direct_messages/server_direct_repository.dart';
import 'package:tweaxy/media/attachment_import.dart';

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
Map<String, Object?> _media(int length) => {
  'id': 'media-fixture',
  'kind': 'file',
  'name': '附件.txt',
  'mime': 'text/plain',
  'bytes': length,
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

class _Loopback {
  _Loopback(this.server);
  final HttpServer server;
  Map<String, Object?>? prepared, messageBody;
  List<int>? stored;
  final mutationHeaders = <String>[];
  final paths = <String>[];
  bool incorrectAck = false, incorrectLength = false;
  static Future<_Loopback> start() async {
    final fixture = _Loopback(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    fixture.server.listen(fixture._serve);
    return fixture;
  }

  Future<void> _serve(HttpRequest req) async {
    paths.add('${req.method} ${req.uri.path}');
    final path = req.uri.path;
    if (req.headers.value('Idempotency-Key') != null)
      mutationHeaders.add(req.headers.value('Idempotency-Key')!);
    final bytes = await req.fold<List<int>>(
      [],
      (all, data) => all..addAll(data),
    );
    Map<String, Object?> body() => bytes.isEmpty
        ? {}
        : Map<String, Object?>.from(jsonDecode(utf8.decode(bytes)) as Map);
    if (path != '/v1/auth/otp/verify' &&
        req.headers.value('Authorization') !=
            'Bearer fixture-access-token-never-real') {
      req.response.statusCode = 401;
      req.response.write(jsonEncode({'ok': false, 'code': 'AUTH'}));
      await req.response.close();
      return;
    }
    Map<String, Object?>? result;
    if (path == '/v1/auth/otp/verify') {
      result = _sessionData();
    } else if (path == '/v1/media/uploads' && req.method == 'POST') {
      prepared = body();
      result = {'uploadId': 'upload-fixture'};
    } else if (path == '/v1/media/uploads/upload-fixture/content') {
      stored = bytes;
      result = {
        'receivedBytes': incorrectLength ? bytes.length - 1 : bytes.length,
      };
    } else if (path == '/v1/media/uploads/upload-fixture/finalize') {
      result = {'media': _media(stored!.length)};
    } else if (path == '/v1/media/uploads/upload-fixture' &&
        req.method == 'DELETE') {
      result = {'cancelled': true};
    } else if (path == '/v1/conversations') {
      result = {
        'items': [_conversation()],
      };
    } else if (path == '/v1/conversations/conversation-fixture/messages' &&
        req.method == 'GET') {
      result = {'items': []};
    } else if (path == '/v1/conversations/conversation-fixture/messages' &&
        req.method == 'POST') {
      messageBody = body();
      result = {
        'accepted': !incorrectAck,
        'message': _message(
          'message-fixture',
          messageBody!['text'] as String,
          media: [_media(stored!.length)],
        ),
      };
    } else if (path == '/v1/media/media-fixture') {
      req.response.headers.contentType = ContentType.text;
      req.response.contentLength = stored!.length;
      req.response.add(stored!);
      await req.response.close();
      return;
    }
    if (result == null) {
      req.response.statusCode = 404;
      req.response.write(jsonEncode({'ok': false, 'code': 'NOT_IMPLEMENTED'}));
    } else {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'ok': true, 'data': result}));
    }
    await req.response.close();
  }

  Future<void> close() => server.close(force: true);
}

void main() {
  test(
    'actual loopback HTTP: selected bytes -> complete server ACK -> message IDs only -> authenticated file stream, cleanup and rejected receipt',
    () async {
      final fixture = await _Loopback.start();
      final backend = HttpCampusBackend(
        CampusServerConfig.loopbackTest(
          'http://127.0.0.1:${fixture.server.port}',
        ),
        resolve: proposedCampusV1,
      );
      final session = CampusSessionController(backend: backend);
      final dir = await Directory.systemTemp.createTemp('rdfz-loopback-media');
      addTearDown(() async {
        session.dispose();
        await fixture.close();
        await dir.delete(recursive: true);
      });
      await _login(session);
      final mediaDir = await Directory('${dir.path}/forum_media').create();
      final content = utf8.encode('actual selected bytes: fixture only');
      final file = await File(
        '${mediaDir.path}/file123.bin',
      ).writeAsBytes(content);
      final candidate = await CampusUploadCandidate.fromForum(
        path: file.path,
        kind: AttachmentKind.file,
        name: '附件.txt',
        mime: 'text/plain',
        bytes: content.length,
        discard: () => file.delete().then<void>((_) {}),
      );
      final progress = <CampusTransferProgress>[];
      final repo = CampusMediaRepository(session);
      final mutation = newCampusMutationId();
      final ref = await repo.upload(
        candidate,
        purpose: CampusUploadPurpose.directMessage,
        targetId: 'conversation-fixture',
        mutationId: mutation,
        onProgress: progress.add,
      );
      expect(ref.id, 'media-fixture');
      expect(fixture.stored, content);
      expect(fixture.prepared, {
        'name': '附件.txt',
        'mime': 'text/plain',
        'bytes': content.length,
        'kind': 'file',
        'purpose': 'direct_message',
        'targetId': 'conversation-fixture',
      });
      expect(fixture.prepared.toString(), isNot(contains(file.path)));
      expect(
        fixture.mutationHeaders,
        containsAll([
          '$mutation-prepare',
          '$mutation-bytes',
          '$mutation-finalize',
        ]),
      );
      expect(progress.first.phase, CampusTransferPhase.preparing);
      expect(progress.last.phase, CampusTransferPhase.verifying);
      final direct = ServerDirectRepository(session);
      expect((await direct.conversations()).items.single.canSend, isTrue);
      final id = newCampusMutationId();
      fixture.incorrectAck = true;
      await expectLater(
        direct.send(
          conversationId: 'conversation-fixture',
          text: '夹具消息',
          media: [ref],
          mutationId: id,
        ),
        throwsA(isA<CampusApiFailure>()),
      );
      fixture.incorrectAck = false;
      final message = await direct.send(
        conversationId: 'conversation-fixture',
        text: '夹具消息',
        media: [ref],
        mutationId: id,
      );
      expect(message.id, 'message-fixture');
      expect(fixture.messageBody, {
        'text': '夹具消息',
        'mediaIds': ['media-fixture'],
      });
      expect(fixture.mutationHeaders.where((v) => v == id), hasLength(2));
      final cache = CampusMediaCache(session);
      final opened = await repo.materialize(ref, cache: cache);
      final path = opened.path!;
      expect(await File(path).readAsBytes(), content);
      final idOnly = await repo.materializeTextId(ref.id, cache: cache);
      final secondPath = idOnly.path!;
      expect(await File(secondPath).readAsBytes(), content);
      expect(
        fixture.paths.where((p) => p == 'GET /v1/media/media-fixture'),
        hasLength(2),
      );
      session.clear();
      expect(opened.path, isNull);
      await cache.close();
      expect(await File(path).exists(), isFalse);
      expect(await File(secondPath).exists(), isFalse);
      await candidate.discard();
      expect(await file.exists(), isFalse);
    },
  );

  test(
    'actual loopback HTTP short upload ACK cannot produce a media reference',
    () async {
      final fixture = await _Loopback.start()
        ..incorrectLength = true;
      final backend = HttpCampusBackend(
        CampusServerConfig.loopbackTest(
          'http://127.0.0.1:${fixture.server.port}',
        ),
        resolve: proposedCampusV1,
      );
      final session = CampusSessionController(backend: backend);
      final dir = await Directory.systemTemp.createTemp('rdfz-loopback-short');
      addTearDown(() async {
        session.dispose();
        await fixture.close();
        await dir.delete(recursive: true);
      });
      await _login(session);
      final md = await Directory('${dir.path}/forum_media').create();
      final f = await File('${md.path}/file123.bin').writeAsBytes([1, 2, 3]);
      final candidate = await CampusUploadCandidate.fromForum(
        path: f.path,
        kind: AttachmentKind.file,
        name: 'sample.bin',
        discard: () => f.delete().then<void>((_) {}),
      );
      await expectLater(
        CampusMediaRepository(session).upload(
          candidate,
          purpose: CampusUploadPurpose.post,
          mutationId: newCampusMutationId(),
        ),
        throwsA(isA<CampusApiFailure>()),
      );
      expect(fixture.paths.any((p) => p.contains('/finalize')), isFalse);
      expect(await f.exists(), isTrue);
      await candidate.discard();
    },
  );
}
