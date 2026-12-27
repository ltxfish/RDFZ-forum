// Independent cancellation seam; synthetic non-cooperative service/transport,
// no real networking, account, phone or access token.
import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';

const _mutation = 'qaLateCancel000001';
Matcher get _cancelled => throwsA(
  isA<CampusApiFailure>().having(
    (error) => error.kind,
    'kind',
    CampusFailureKind.cancelled,
  ),
);

Map<String, Object?> _syntheticMember() => {
  'accessToken': 'qa-not-a-real-token',
  'expiresAt': DateTime.now()
      .toUtc()
      .add(const Duration(hours: 1))
      .toIso8601String(),
  'member': {
    'id': 'qa-device-member',
    'classId': 'qa-test-class',
    'name': '合成测试',
    'handle': 'qa-test-member',
    'role': 'student',
  },
  'capabilities': ['feed.read'],
};

class _IgnoringBackend extends UnavailableCampusBackend {
  final reached = Completer<CampusCancellation?>();
  final lateAck = Completer<Map<String, Object?>>();
  @override
  bool get configured => true;
  @override
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (operation == CampusOperation.verifyOtp) return _syntheticMember();
    if (operation == CampusOperation.feed && !reached.isCompleted) {
      reached.complete(cancellation);
      return lateAck.future;
    }
    return {'fresh': true};
  }
}

class _IgnoringTransport implements CampusTransport {
  final reached = Completer<CampusWireRequest>();
  final lateAck = Completer<CampusWireResponse>();
  @override
  Future<CampusWireResponse> send(CampusWireRequest req) {
    reached.complete(req);
    return lateAck.future;
  }

  @override
  void close() {}
}

void main() {
  test(
    'explicit same-epoch cancellation rejects late custom backend ACK and keeps current login',
    () async {
      final b = _IgnoringBackend();
      final c = CampusSessionController(backend: b);
      addTearDown(c.dispose);
      final verified = await c.verifyOtp(
        name: '合成测试',
        phone: '00000000000',
        code: '000000',
        challengeId: 'qa-challenge',
        mutationId: _mutation,
      );
      final epoch = c.epoch;
      final signal = CampusCancellation();
      final pending = c.request(CampusOperation.feed, cancellation: signal);
      final assertion = expectLater(pending, _cancelled);
      expect(await b.reached.future, same(signal));
      signal.cancel();
      // Even a custom implementation ignoring cancel must not yield business data.
      b.lateAck.complete({'rows': <Object>[], 'stale': true});
      await assertion;
      expect(c.epoch, epoch);
      expect(c.session, same(verified));
      expect(await c.request(CampusOperation.feed), {'fresh': true});
    },
  );
  test(
    'explicit cancellation rejects a late successful JSON from non-cooperative injected transport',
    () async {
      final wire = _IgnoringTransport();
      final b = HttpCampusBackend(
        CampusServerConfig('https://qa.invalid'),
        resolve: proposedCampusV1,
        transport: wire,
      );
      addTearDown(b.close);
      final signal = CampusCancellation();
      final pending = b.request(
        CampusOperation.feed,
        accessToken: 'qa-not-a-real-token',
        cancellation: signal,
      );
      final assertion = expectLater(pending, _cancelled);
      final seen = await wire.reached.future;
      expect(seen.cancellation, same(signal));
      signal.cancel();
      wire.lateAck.complete(
        CampusWireResponse(200, const {
          'content-type': 'application/json',
        }, Stream.value(utf8.encode('{"ok":true,"data":{"stale":true}}'))),
      );
      await assertion;
    },
  );
}
