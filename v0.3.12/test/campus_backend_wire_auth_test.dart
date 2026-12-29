// Actual loopback HTTP protocol fixture for the proposed RDFZ contract.
// No real URL, phone, OTP, student information, credential, or SMS provider.
// A simulated server ACK here verifies the client protocol, not deployment.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';

const _syntheticPhone = '00000000000';
const _syntheticOtp = '000000';
const _syntheticToken = 'qa-loopback-token-not-a-real-credential';
const _challenge = 'qa-synthetic-challenge';
const _mutation = 'qaMutationId000001';

class _SeenRequest {
  _SeenRequest(HttpRequest request, this.bytes)
    : method = request.method,
      uri = request.uri,
      authorization = request.headers.value(HttpHeaders.authorizationHeader),
      idempotency = request.headers.value('Idempotency-Key'),
      contentType = request.headers.value(HttpHeaders.contentTypeHeader),
      accept = request.headers.value(HttpHeaders.acceptHeader),
      contentLength = request.contentLength;
  final String method;
  final Uri uri;
  final String? authorization, idempotency, contentType, accept;
  final int contentLength;
  final List<int> bytes;
  Map<String, dynamic> get json =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

typedef _Responder =
    Future<void> Function(HttpRequest request, _SeenRequest seen);

class _Loopback {
  _Loopback(this.server);
  final HttpServer server;
  final requests = <_SeenRequest>[];
  final unexpected = <Object>[];
  late _Responder respond;
  late StreamSubscription<HttpRequest> _listener;
  String get base => 'http://127.0.0.1:${server.port}/campus';
  static Future<_Loopback> launch() async {
    final f = _Loopback(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    f.respond = (request, _) => _answer(request, 200, <String, Object?>{});
    f._listener = f.server.listen((req) {
      unawaited(f._serve(req));
    });
    return f;
  }

  Future<void> _serve(HttpRequest req) async {
    try {
      final b = await req.fold<List<int>>(
        <int>[],
        (all, next) => all..addAll(next),
      );
      final entry = _SeenRequest(req, b);
      requests.add(entry);
      await respond(req, entry);
    } on HttpException {
      // Our timeout/cancellation probes can terminate a socket before the
      // deliberately delayed server reply. Never turn that into an ACK.
    } on SocketException {
    } catch (e) {
      unexpected.add(e);
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    await server.close(force: true);
    await _listener.cancel();
  }
}

Future<void> _answer(
  HttpRequest request,
  int status,
  Map<String, Object?> data, {
  bool ok = true,
  String? code,
}) async {
  final res = request.response;
  res.statusCode = status;
  res.headers.contentType = ContentType.json;
  res.write(
    jsonEncode({'ok': ok, 'data': data, if (code != null) 'code': code}),
  );
  await res.close();
}

Map<String, Object?> _verifiedSession({
  String role = 'teacher',
  DateTime? expiry,
}) => {
  'accessToken': _syntheticToken,
  'expiresAt': (expiry ?? DateTime.now().toUtc().add(const Duration(hours: 1)))
      .toIso8601String(),
  'member': {
    'id': 'qa-member-1',
    'classId': 'qa-class-1',
    'name': '测试成员',
    'handle': 'qa-member',
    'role': role,
  },
  'capabilities': ['feed.read', 'post.write'],
};

Matcher _failure(CampusFailureKind kind) =>
    throwsA(isA<CampusApiFailure>().having((e) => e.kind, 'kind', kind));

HttpCampusBackend _realClient(
  _Loopback host, {
  Duration timeout = const Duration(seconds: 2),
}) {
  // Explicit loopback-only fixture; production CampusServerConfig rejects HTTP.
  final http = HttpClient()..findProxy = (_) => 'DIRECT';
  return HttpCampusBackend(
    CampusServerConfig.loopbackTest(host.base),
    resolve: proposedCampusV1,
    transport: HttpCampusTransport(client: http, timeout: timeout),
  );
}

Future<CampusRemoteSession> _authenticate(CampusSessionController c) async {
  final accepted = await c.requestOtp(_syntheticPhone, mutationId: _mutation);
  expect(accepted['challengeId'], _challenge);
  return c.verifyOtp(
    name: '测试成员',
    phone: _syntheticPhone,
    code: _syntheticOtp,
    challengeId: _challenge,
    mutationId: 'qaMutationVerify01',
  );
}

void main() {
  test(
    'no endpoint or explicit protocol means fail closed, never demo authentication',
    () async {
      final disabled = buildConfiguredCampusBackend();
      expect(disabled.configured, isFalse);
      expect(disabled.origin, isNull);
      final c = CampusSessionController(backend: disabled);
      addTearDown(c.dispose);
      await expectLater(
        c.requestOtp(_syntheticPhone),
        _failure(CampusFailureKind.unconfigured),
      );
      expect(c.session, isNull);
      await expectLater(
        c.verifyOtp(
          name: '测试成员',
          phone: _syntheticPhone,
          code: _syntheticOtp,
          challengeId: _challenge,
        ),
        _failure(CampusFailureKind.unconfigured),
      );
      expect(c.session, isNull);
      expect(
        () => CampusServerConfig('http://127.0.0.1:9999'),
        _failure(CampusFailureKind.unconfigured),
      );
      for (final bad in [
        'http://example.invalid',
        'https://qa:pass@example.invalid',
        'https://example.invalid/?x=y',
        'https://example.invalid/#fragment',
        'file:///tmp/qa',
      ]) {
        expect(
          () => CampusServerConfig(bad),
          _failure(CampusFailureKind.unconfigured),
        );
      }
      expect(
        () => CampusServerConfig.loopbackTest('http://example.invalid'),
        _failure(CampusFailureKind.unconfigured),
      );
    },
  );

  test(
    'actual loopback OTP request + verify: exact wire body, no auth leak, real server-issued session',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, seen) async {
        switch (seen.uri.path) {
          case '/campus/v1/auth/otp/request':
            await _answer(req, 200, {
              'accepted': true,
              'challengeId': _challenge,
              'retryAfterSeconds': 40,
            });
          case '/campus/v1/auth/otp/verify':
            await _answer(req, 200, _verifiedSession());
          case '/campus/v1/feed':
            await _answer(req, 200, {'items': <Object?>[]});
          default:
            await _answer(req, 404, {}, ok: false);
        }
      };
      expect(c.session, isNull);
      final verified = await _authenticate(c);
      expect(c.session, same(verified));
      expect(verified.memberId, 'qa-member-1');
      expect(verified.classId, 'qa-class-1');
      expect(verified.role, 'teacher');
      expect(verified.capabilities, contains('feed.read'));
      expect(verified.accessToken, _syntheticToken);
      expect(host.requests, hasLength(2));
      final otp = host.requests.first, verify = host.requests.last;
      expect(otp.method, 'POST');
      expect(otp.uri.path, '/campus/v1/auth/otp/request');
      expect(otp.authorization, isNull);
      expect(otp.idempotency, _mutation);
      expect(otp.json, {'phone': _syntheticPhone});
      expect(otp.contentType, startsWith('application/json'));
      expect(otp.contentLength, otp.bytes.length);
      expect(verify.authorization, isNull);
      expect(verify.idempotency, 'qaMutationVerify01');
      expect(verify.json, {
        'name': '测试成员',
        'phone': _syntheticPhone,
        'code': _syntheticOtp,
        'challengeId': _challenge,
      });
      final data = await c.request(
        CampusOperation.feed,
        query: {'cursor': 'qa opaque / next'},
      );
      expect(data['items'], isEmpty);
      final feed = host.requests.last;
      expect(feed.method, 'GET');
      expect(feed.uri.queryParameters, {'cursor': 'qa opaque / next'});
      expect(feed.authorization, 'Bearer $_syntheticToken');
      expect(feed.bytes, isEmpty);
      expect(host.unexpected, isEmpty);
    },
  );

  test(
    'actual unaccepted or malformed OTP acknowledgement and invalid verify never authenticate',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) =>
          _answer(req, 200, {'accepted': false, 'challengeId': _challenge});
      await expectLater(
        c.requestOtp(_syntheticPhone, mutationId: _mutation),
        _failure(CampusFailureKind.rejected),
      );
      host.respond = (req, _) =>
          _answer(req, 200, {'accepted': true, 'challengeId': 18});
      await expectLater(
        c.requestOtp(_syntheticPhone, mutationId: _mutation),
        _failure(CampusFailureKind.rejected),
      );
      host.respond = (req, _) => _answer(
        req,
        200,
        _verifiedSession(
          expiry: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
        ),
      );
      await expectLater(
        c.verifyOtp(
          name: '测试成员',
          phone: _syntheticPhone,
          code: _syntheticOtp,
          challengeId: _challenge,
          mutationId: _mutation,
        ),
        _failure(CampusFailureKind.invalidResponse),
      );
      host.respond = (req, _) => _answer(req, 200, {
        'accessToken': _syntheticToken,
        'member': {'role': 'schoolLeader'},
      });
      await expectLater(
        c.verifyOtp(
          name: '测试成员',
          phone: _syntheticPhone,
          code: _syntheticOtp,
          challengeId: _challenge,
          mutationId: _mutation,
        ),
        _failure(CampusFailureKind.invalidResponse),
      );
      expect(c.session, isNull);
      expect(host.requests, hasLength(4));
      expect(host.unexpected, isEmpty);
    },
  );

  test(
    'real auth error mapping 403/429/500 and 401 invalidates session before any next wire request',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) =>
          _answer(req, 200, _verifiedSession(role: 'pretended-admin'));
      final verified = await c.verifyOtp(
        name: '测试成员',
        phone: _syntheticPhone,
        code: _syntheticOtp,
        challengeId: _challenge,
        mutationId: _mutation,
      );
      expect(verified.role, 'none');
      expect(c.session, isNotNull);
      for (final entry in <int, CampusFailureKind>{
        403: CampusFailureKind.forbidden,
        429: CampusFailureKind.rateLimited,
        500: CampusFailureKind.network,
      }.entries) {
        host.respond = (req, _) => _answer(
          req,
          entry.key,
          {'privateSyntheticValue': _syntheticToken},
          ok: false,
          code: 'QA_DENIED',
        );
        await expectLater(
          c.request(CampusOperation.feed),
          _failure(entry.value),
        );
        expect(c.session, same(verified));
      }
      host.respond = (req, _) => _answer(
        req,
        401,
        {'sensitiveSyntheticBody': _syntheticToken},
        ok: false,
        code: 'EXPIRED',
      );
      await expectLater(
        c.request(CampusOperation.feed),
        _failure(CampusFailureKind.unauthenticated),
      );
      expect(c.session, isNull);
      final count = host.requests.length;
      await expectLater(
        c.request(CampusOperation.feed),
        _failure(CampusFailureKind.unauthenticated),
      );
      expect(host.requests, hasLength(count));
      expect(host.unexpected, isEmpty);
    },
  );

  test(
    'real HTTP mutations require auth/valid idempotency before I/O; repeated request same intent deduplicates in fixture',
    () async {
      final host = await _Loopback.launch();
      final b = _realClient(host);
      addTearDown(() async {
        b.close();
        await host.close();
      });
      await expectLater(
        b.request(
          CampusOperation.publishPost,
          body: {'text': '合成测试'},
          mutationId: _mutation,
        ),
        _failure(CampusFailureKind.unauthenticated),
      );
      await expectLater(
        b.request(
          CampusOperation.publishPost,
          body: {'text': '合成测试'},
          accessToken: _syntheticToken,
        ),
        _failure(CampusFailureKind.rejected),
      );
      expect(host.requests, isEmpty);
      final created = <String, String>{};
      host.respond = (req, seen) async {
        final key = seen.idempotency!;
        final id = created.putIfAbsent(
          key,
          () => 'qa-server-post-${created.length + 1}',
        );
        await _answer(req, 200, {'id': id});
      };
      final first = await b.request(
        CampusOperation.publishPost,
        body: {'text': '合成测试'},
        accessToken: _syntheticToken,
        mutationId: _mutation,
      );
      final retry = await b.request(
        CampusOperation.publishPost,
        body: {'text': '合成测试'},
        accessToken: _syntheticToken,
        mutationId: _mutation,
      );
      expect(first['id'], retry['id']);
      expect(created, hasLength(1));
      expect(host.requests, hasLength(2));
      expect(
        host.requests.every(
          (r) =>
              r.method == 'POST' &&
              r.uri.path == '/campus/v1/posts' &&
              r.idempotency == _mutation &&
              r.authorization == 'Bearer $_syntheticToken',
        ),
        isTrue,
      );
      expect(host.requests.every((r) => r.json['text'] == '合成测试'), isTrue);
    },
  );

  test(
    'real HTTP malformed success, server rejection, oversized response and redirect fail closed without returning private body',
    () async {
      final host = await _Loopback.launch();
      final b = _realClient(host);
      addTearDown(() async {
        b.close();
        await host.close();
      });
      Future<Map<String, Object?>> feed() =>
          b.request(CampusOperation.feed, accessToken: _syntheticToken);
      host.respond = (req, _) async {
        req.response.write('{"ok":true,"data":[]}');
        await req.response.close();
      };
      await expectLater(feed(), _failure(CampusFailureKind.invalidResponse));
      host.respond = (req, _) => _answer(
        req,
        200,
        {'secret': _syntheticToken},
        ok: false,
        code: 'bad:qa private',
      );
      try {
        await feed();
        fail('A rejected server result cannot become success');
      } on CampusApiFailure catch (e) {
        expect(e.kind, CampusFailureKind.rejected);
        expect(e.toString(), isNot(contains(_syntheticToken)));
        expect(e.code, isNull);
      }
      host.respond = (req, _) async {
        req.response.write('x' * (1024 * 1024 + 1));
        await req.response.close();
      };
      await expectLater(feed(), _failure(CampusFailureKind.invalidResponse));
      host.respond = (req, _) async {
        req.response.statusCode = 302;
        req.response.headers.set(
          HttpHeaders.locationHeader,
          '${host.base}/must-not-follow',
        );
        await req.response.close();
      };
      final n = host.requests.length;
      await expectLater(feed(), _failure(CampusFailureKind.rejected));
      expect(host.requests, hasLength(n + 1));
      expect(
        host.requests.where((r) => r.uri.path.endsWith('must-not-follow')),
        isEmpty,
      );
    },
  );

  test(
    'real loopback slow response times out, and clear invalidates late verification without authenticating',
    () async {
      final host = await _Loopback.launch();
      final fastTimeout = _realClient(
        host,
        timeout: const Duration(milliseconds: 500),
      );
      final reached = Completer<void>(), release = Completer<void>();
      host.respond = (req, _) async {
        if (!reached.isCompleted) reached.complete();
        await release.future;
        await _answer(req, 200, {'items': []});
      };
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        fastTimeout.close();
        await host.close();
      });
      final future = fastTimeout.request(
        CampusOperation.feed,
        accessToken: _syntheticToken,
      );
      final checked = expectLater(future, _failure(CampusFailureKind.timeout));
      await reached.future.timeout(const Duration(seconds: 2));
      await checked;
      release.complete();
      final controller = CampusSessionController(backend: _realClient(host));
      addTearDown(controller.dispose);
      final verifyReached = Completer<void>(),
          verifyRelease = Completer<void>();
      host.respond = (req, _) async {
        if (!verifyReached.isCompleted) verifyReached.complete();
        await verifyRelease.future;
        await _answer(req, 200, _verifiedSession());
      };
      final pending = controller.verifyOtp(
        name: '测试成员',
        phone: _syntheticPhone,
        code: _syntheticOtp,
        challengeId: _challenge,
        mutationId: _mutation,
      );
      final cancelled = expectLater(
        pending,
        _failure(CampusFailureKind.cancelled),
      );
      await verifyReached.future.timeout(const Duration(seconds: 2));
      final generation = controller.epoch;
      controller.clear();
      expect(controller.epoch, greaterThan(generation));
      expect(controller.session, isNull);
      verifyRelease.complete();
      await cancelled;
      expect(controller.session, isNull);
    },
  );

  test(
    'actual streaming upload content length, progress and authorized read media; no invented real server bytes',
    () async {
      final host = await _Loopback.launch();
      final b = _realClient(host);
      addTearDown(() async {
        b.close();
        await host.close();
      });
      final bytes = <int>[1, 2, 3, 4, 5, 6, 7, 8, 9];
      host.respond = (req, seen) async {
        if (seen.method == 'PUT') {
          await _answer(req, 200, {
            'uploadId': 'qa-upload-id',
            'receivedBytes': seen.bytes.length,
          });
          return;
        }
        req.response.headers.contentType = ContentType.binary;
        req.response.contentLength = bytes.length;
        req.response.add(bytes);
        await req.response.close();
      };
      final progress = <int>[];
      final ack = await b.upload(
        'qa-upload-id',
        Stream<List<int>>.fromIterable([
          bytes.sublist(0, 3),
          bytes.sublist(3, 6),
          bytes.sublist(6),
        ]),
        bytes.length,
        accessToken: _syntheticToken,
        mutationId: _mutation,
        onProgress: (n, total) {
          expect(total, bytes.length);
          progress.add(n);
        },
      );
      expect(ack['receivedBytes'], bytes.length);
      expect(progress, [3, 6, 9]);
      final sent = host.requests.single;
      expect(sent.method, 'PUT');
      expect(sent.uri.path, '/campus/v1/media/uploads/qa-upload-id/content');
      expect(sent.contentType, 'application/octet-stream');
      expect(sent.contentLength, bytes.length);
      expect(sent.bytes, bytes);
      expect(sent.authorization, 'Bearer $_syntheticToken');
      expect(sent.idempotency, _mutation);
      final stream = await b.readMedia(
        'qa-media-id',
        accessToken: _syntheticToken,
      );
      expect(stream.length, bytes.length);
      expect(stream.contentType, 'application/octet-stream');
      expect(
        await stream.bytes.fold<List<int>>(
          [],
          (all, next) => all..addAll(next),
        ),
        bytes,
      );
      final download = host.requests.last;
      expect(download.method, 'GET');
      expect(download.authorization, 'Bearer $_syntheticToken');
      expect(download.accept, '*/*');
      expect(download.uri.path, '/campus/v1/media/qa-media-id');
      expect(host.unexpected, isEmpty);
    },
  );
  test(
    'actual session expiry notifies listeners and rejects further wire operations',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) => _answer(
        req,
        200,
        _verifiedSession(
          expiry: DateTime.now().toUtc().add(const Duration(seconds: 2)),
        ),
      );
      final loggedOut = Completer<void>();
      var wasSignedIn = false;
      c.addListener(() {
        if (c.session != null)
          wasSignedIn = true;
        else if (wasSignedIn && !loggedOut.isCompleted)
          loggedOut.complete();
      });
      await c.verifyOtp(
        name: '测试成员',
        phone: _syntheticPhone,
        code: _syntheticOtp,
        challengeId: _challenge,
        mutationId: _mutation,
      );
      expect(c.session, isNotNull);
      expect(wasSignedIn, isTrue);
      final generation = c.epoch;
      await loggedOut.future.timeout(const Duration(seconds: 5));
      expect(c.session, isNull);
      expect(c.epoch, greaterThan(generation));
      final before = host.requests.length;
      await expectLater(
        c.request(CampusOperation.feed),
        _failure(CampusFailureKind.unauthenticated),
      );
      expect(host.requests, hasLength(before));
    },
  );

  test(
    'actual signOut clears previous account before real delayed server acknowledgement, uses bearer only for logout',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) => _answer(req, 200, _verifiedSession());
      await c.verifyOtp(
        name: '测试成员',
        phone: _syntheticPhone,
        code: _syntheticOtp,
        challengeId: _challenge,
        mutationId: _mutation,
      );
      final reached = Completer<void>(), release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      host.respond = (req, _) async {
        reached.complete();
        await release.future;
        await _answer(req, 200, {'acknowledged': true});
      };
      final done = c.signOut();
      expect(c.session, isNull);
      await reached.future.timeout(const Duration(seconds: 2));
      final wire = host.requests.last;
      expect(wire.uri.path, '/campus/v1/auth/logout');
      expect(wire.authorization, 'Bearer $_syntheticToken');
      expect(wire.idempotency, isNotEmpty);
      final count = host.requests.length;
      await expectLater(
        c.request(CampusOperation.feed),
        _failure(CampusFailureKind.unauthenticated),
      );
      expect(host.requests, hasLength(count));
      release.complete();
      await done;
      expect(c.session, isNull);
      expect(host.unexpected, isEmpty);
    },
  );
  test(
    'actual controller media stream withholds late private bytes after account clear, even before subscription',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) => _answer(req, 200, _verifiedSession());
      Future<void> login() async {
        await c.verifyOtp(
          name: '测试成员',
          phone: _syntheticPhone,
          code: _syntheticOtp,
          challengeId: _challenge,
          mutationId: _mutation,
        );
      }

      await login();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      host.respond = (req, seen) async {
        if (seen.uri.path.endsWith('/verify')) {
          await _answer(req, 200, _verifiedSession());
          return;
        }
        final res = req.response;
        res.bufferOutput = false;
        res.headers.contentType = ContentType.binary;
        res.contentLength = 6;
        res.add([10, 20, 30]);
        await res.flush();
        await release.future;
        res.add([40, 50, 60]);
        await res.close();
      };
      final media = await c.readMedia('qa-private-media');
      final got = <int>[];
      final first = Completer<void>(), done = Completer<Object?>();
      final sub = media.bytes.listen(
        (chunk) {
          got.addAll(chunk);
          if (!first.isCompleted) first.complete();
        },
        onError: (Object e) {
          if (!done.isCompleted) done.complete(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(null);
        },
      );
      addTearDown(sub.cancel);
      await first.future.timeout(const Duration(seconds: 3));
      expect(got, [10, 20, 30]);
      c.clear();
      expect(c.session, isNull);
      release.complete();
      final terminal = await done.future.timeout(const Duration(seconds: 3));
      expect(
        terminal,
        isA<CampusApiFailure>().having(
          (e) => e.kind,
          'kind',
          CampusFailureKind.cancelled,
        ),
      );
      expect(got, [10, 20, 30]);
      // A new account/session can read a fresh resource, but an unconsumed
      // stream handed to the old account must never supply even its first byte.
      await login();
      final secondRelease = Completer<void>();
      addTearDown(() {
        if (!secondRelease.isCompleted) secondRelease.complete();
      });
      host.respond = (req, seen) async {
        final res = req.response;
        res.bufferOutput = false;
        res.headers.contentType = ContentType.binary;
        res.contentLength = 6;
        res.add([70, 80, 90]);
        await res.flush();
        await secondRelease.future;
        res.add([91, 92, 93]);
        await res.close();
      };
      final unconsumed = await c.readMedia('qa-second-private-media');
      c.clear();
      secondRelease.complete();
      final received = <int>[];
      await expectLater(
        unconsumed.bytes.forEach(received.addAll),
        _failure(CampusFailureKind.cancelled),
      );
      expect(received, isEmpty);
    },
  );

  test(
    'actual controller upload late ACK after account clear cannot acknowledge old media or emit stale progress',
    () async {
      final host = await _Loopback.launch();
      final c = CampusSessionController(backend: _realClient(host));
      addTearDown(() async {
        c.dispose();
        await host.close();
      });
      host.respond = (req, _) => _answer(req, 200, _verifiedSession());
      await c.verifyOtp(
        name: '测试成员',
        phone: _syntheticPhone,
        code: _syntheticOtp,
        challengeId: _challenge,
        mutationId: _mutation,
      );
      final reached = Completer<void>(), release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      host.respond = (req, seen) async {
        reached.complete();
        await release.future;
        await _answer(req, 200, {
          'uploadId': 'qa-late-media',
          'receivedBytes': seen.bytes.length,
        });
      };
      final progress = <int>[];
      final pending = c.upload(
        'qa-upload-old-account',
        Stream<List<int>>.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        4,
        mutationId: _mutation,
        onProgress: (done, total) {
          expect(total, 4);
          progress.add(done);
        },
      );
      final cancelled = expectLater(
        pending,
        _failure(CampusFailureKind.cancelled),
      );
      await reached.future.timeout(const Duration(seconds: 3));
      expect(host.requests.last.authorization, 'Bearer $_syntheticToken');
      expect(progress, [2, 4]);
      c.clear();
      expect(c.session, isNull);
      final stopped = List<int>.of(progress);
      release.complete();
      await cancelled;
      expect(progress, stopped);
    },
  );
}
