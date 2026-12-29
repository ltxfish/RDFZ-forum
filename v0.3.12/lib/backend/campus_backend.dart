import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// The operation vocabulary is independent of any particular deployed URL.
/// [ProposedCampusRoutes] is a documented integration proposal, NOT a
/// discovered live service protocol. Supply a confirmed resolver for a real
/// backend, or explicitly opt into v1 if the server implements that contract.
enum CampusOperation {
  health,
  requestOtp,
  verifyOtp,
  me,
  logout,
  feed,
  postDetail,
  postReplies,
  publishPost,
  publishReply,
  editPost,
  deletePost,
  deleteReply,
  setReaction,
  setBookmark,
  setFollowing,
  following,
  search,
  profile,
  updateProfile,
  myCommunities,
  discoverCommunities,
  communityDetail,
  communityMembers,
  communityPosts,
  createCommunity,
  updateCommunity,
  joinCommunity,
  leaveCommunity,
  deleteCommunity,
  prepareUpload,
  uploadBytes,
  finalizeUpload,
  cancelUpload,
  openMedia,
  conversations,
  conversationMessages,
  sendMessage,
  requestContact,
  respondContact,
  setBlock,
  report,
  restrictions,
}

enum CampusFailureKind {
  unconfigured,
  unauthenticated,
  forbidden,
  rejected,
  rateLimited,
  timeout,
  network,
  invalidResponse,
  unsupported,
  cancelled,
}

/// Never includes a response body, a phone number, an OTP or a bearer token.
class CampusApiFailure implements Exception {
  const CampusApiFailure(this.kind, {this.status, this.code});
  final CampusFailureKind kind;
  final int? status;
  final String? code;
  String get message => switch (kind) {
    CampusFailureKind.unconfigured => '服务暂不可用。',
    CampusFailureKind.unauthenticated => '请重新登录。',
    CampusFailureKind.forbidden => '当前操作不可用。',
    CampusFailureKind.rateLimited => '操作过于频繁，请稍后重试。',
    CampusFailureKind.timeout => '请求超时，请重试。',
    CampusFailureKind.network => '网络连接失败，请重试。',
    CampusFailureKind.invalidResponse => '服务返回异常。',
    CampusFailureKind.unsupported => '服务暂不支持该操作。',
    CampusFailureKind.cancelled => '操作已取消。',
    CampusFailureKind.rejected => '操作失败，请重试。',
  };
  @override
  String toString() =>
      'CampusApiFailure(${kind.name}, status=${status ?? "-"})';
}

class CampusCancellation {
  bool _cancelled = false;
  final Set<VoidCallback> _listeners = {};
  bool get isCancelled => _cancelled;
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final f in List<VoidCallback>.of(_listeners)) {
      f();
    }
    _listeners.clear();
  }

  void addListener(VoidCallback f) {
    if (_cancelled) {
      f();
    } else {
      _listeners.add(f);
    }
  }

  void removeListener(VoidCallback f) => _listeners.remove(f);
  void check() {
    if (_cancelled) throw const CampusApiFailure(CampusFailureKind.cancelled);
  }
}

String newCampusMutationId() {
  final random = Random.secure();
  return base64Url
      .encode(List<int>.generate(18, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// Secure production configuration. An HTTP loopback exception exists ONLY
/// for explicit contract tests; it cannot be selected by production env.
class CampusServerConfig {
  CampusServerConfig(String base) : uri = _validate(base, false);
  @visibleForTesting
  CampusServerConfig.loopbackTest(String base) : uri = _validate(base, true);
  final Uri uri;
  static Uri _validate(String value, bool localTest) {
    final parsed = Uri.tryParse(value.trim());
    if (parsed == null ||
        !parsed.hasAuthority ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        (parsed.scheme != 'https' &&
            !(localTest &&
                parsed.scheme == 'http' &&
                (parsed.host == '127.0.0.1' ||
                    parsed.host == 'localhost' ||
                    parsed.host == '::1')))) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    if (parsed.pathSegments.any((s) => s == '.' || s == '..')) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    return parsed;
  }
}

class CampusRoute {
  const CampusRoute(
    this.method,
    this.segments, {
    this.auth = true,
    this.mutation = false,
  });
  final String method;
  final List<String> segments;
  final bool auth, mutation;
}

typedef CampusRouteResolver =
    CampusRoute Function(CampusOperation op, String? resourceId);

String _id(String? id) {
  if (id == null ||
      !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$').hasMatch(id) ||
      id.contains('..') ||
      RegExp(
        r'^(?:file|content|http|https|data|blob|asset):',
        caseSensitive: false,
      ).hasMatch(id)) {
    throw const CampusApiFailure(
      CampusFailureKind.rejected,
      code: 'INVALID_ID',
    );
  }
  return id;
}

CampusRoute proposedCampusV1(CampusOperation op, String? id) {
  List<String> path(List<String> s) => ['v1', ...s];
  CampusRoute get(List<String> s, {bool auth = true}) =>
      CampusRoute('GET', path(s), auth: auth);
  CampusRoute post(List<String> s, {bool auth = true, bool mutation = true}) =>
      CampusRoute('POST', path(s), auth: auth, mutation: mutation);
  CampusRoute put(List<String> s) =>
      CampusRoute('PUT', path(s), mutation: true);
  CampusRoute patch(List<String> s) =>
      CampusRoute('PATCH', path(s), mutation: true);
  CampusRoute del(List<String> s) =>
      CampusRoute('DELETE', path(s), mutation: true);
  switch (op) {
    case CampusOperation.health:
      return const CampusRoute('GET', ['health'], auth: false);
    case CampusOperation.requestOtp:
      return post(['auth', 'otp', 'request'], auth: false);
    case CampusOperation.verifyOtp:
      return post(['auth', 'otp', 'verify'], auth: false);
    case CampusOperation.me:
      return get(['me']);
    case CampusOperation.logout:
      return post(['auth', 'logout']);
    case CampusOperation.feed:
      return get(['feed']);
    case CampusOperation.postDetail:
      return get(['posts', _id(id)]);
    case CampusOperation.postReplies:
      return get(['posts', _id(id), 'replies']);
    case CampusOperation.publishPost:
      return post(['posts']);
    case CampusOperation.publishReply:
      return post(['posts', _id(id), 'replies']);
    case CampusOperation.editPost:
      return patch(['posts', _id(id)]);
    case CampusOperation.deletePost:
      return del(['posts', _id(id)]);
    case CampusOperation.deleteReply:
      return del(['replies', _id(id)]);
    case CampusOperation.setReaction:
      return put(['posts', _id(id), 'reaction']);
    case CampusOperation.setBookmark:
      return put(['posts', _id(id), 'bookmark']);
    case CampusOperation.setFollowing:
      return put(['users', _id(id), 'follow']);
    case CampusOperation.following:
      return get(['following']);
    case CampusOperation.search:
      return get(['search']);
    case CampusOperation.profile:
      return get(['users', _id(id)]);
    case CampusOperation.updateProfile:
      return patch(['me']);
    case CampusOperation.myCommunities:
      return get(['communities', 'mine']);
    case CampusOperation.discoverCommunities:
      return get(['communities', 'discover']);
    case CampusOperation.communityDetail:
      return get(['communities', _id(id)]);
    case CampusOperation.communityMembers:
      return get(['communities', _id(id), 'members']);
    case CampusOperation.communityPosts:
      return get(['communities', _id(id), 'posts']);
    case CampusOperation.createCommunity:
      return post(['communities']);
    case CampusOperation.updateCommunity:
      return patch(['communities', _id(id)]);
    case CampusOperation.joinCommunity:
      return post(['communities', _id(id), 'join']);
    case CampusOperation.leaveCommunity:
      return post(['communities', _id(id), 'leave']);
    case CampusOperation.deleteCommunity:
      return del(['communities', _id(id)]);
    case CampusOperation.prepareUpload:
      return post(['media', 'uploads']);
    case CampusOperation.uploadBytes:
      return put(['media', 'uploads', _id(id), 'content']);
    case CampusOperation.finalizeUpload:
      return post(['media', 'uploads', _id(id), 'finalize']);
    case CampusOperation.cancelUpload:
      return del(['media', 'uploads', _id(id)]);
    case CampusOperation.openMedia:
      return get(['media', _id(id)]);
    case CampusOperation.conversations:
      return get(['conversations']);
    case CampusOperation.conversationMessages:
      return get(['conversations', _id(id), 'messages']);
    case CampusOperation.sendMessage:
      return post(['conversations', _id(id), 'messages']);
    case CampusOperation.requestContact:
      return post(['contacts', 'requests']);
    case CampusOperation.respondContact:
      return post(['contacts', 'requests', _id(id), 'respond']);
    case CampusOperation.setBlock:
      return put(['users', _id(id), 'block']);
    case CampusOperation.report:
      return post(['reports']);
    case CampusOperation.restrictions:
      return get(['me', 'restrictions']);
  }
}

typedef CampusUploadProgress = void Function(int transferred, int total);

class CampusMediaStream {
  const CampusMediaStream(this.bytes, this.length, this.contentType);
  final Stream<List<int>> bytes;
  final int? length;
  final String? contentType;
}

/// Injectable contract shared by all product entry points. A successful
/// transport envelope alone is not a business acknowledgement; repositories
/// must validate returned IDs, permissions and actual operation state.
abstract class CampusBackend {
  bool get configured;
  Uri? get origin;
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  });
  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  });
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    String? accessToken,
    CampusCancellation? cancellation,
  });
  void close();
}

class UnavailableCampusBackend implements CampusBackend {
  const UnavailableCampusBackend();
  @override
  bool get configured => false;
  @override
  Uri? get origin => null;
  @override
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async => throw const CampusApiFailure(CampusFailureKind.unconfigured);
  @override
  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async => throw const CampusApiFailure(CampusFailureKind.unconfigured);
  @override
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    String? accessToken,
    CampusCancellation? cancellation,
  }) async => throw const CampusApiFailure(CampusFailureKind.unconfigured);
  @override
  void close() {}
}

class CampusWireRequest {
  const CampusWireRequest({
    required this.uri,
    required this.method,
    required this.headers,
    this.body,
    this.length,
    this.cancellation,
  });
  final Uri uri;
  final String method;
  final Map<String, String> headers;
  final Stream<List<int>>? body;
  final int? length;
  final CampusCancellation? cancellation;
}

class CampusWireResponse {
  const CampusWireResponse(this.status, this.headers, this.body);
  final int status;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

abstract class CampusTransport {
  Future<CampusWireResponse> send(CampusWireRequest request);
  void close();
}

class HttpCampusTransport implements CampusTransport {
  HttpCampusTransport({
    HttpClient? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? HttpClient() {
    _client.connectionTimeout = timeout;
  }
  final HttpClient _client;
  final Duration timeout;
  @override
  Future<CampusWireResponse> send(CampusWireRequest wire) async {
    final cancel = wire.cancellation;
    cancel?.check();
    HttpClientRequest? request;
    void abort() =>
        request?.abort(const CampusApiFailure(CampusFailureKind.cancelled));
    cancel?.addListener(abort);
    var handedOff = false;
    try {
      request = await _client.openUrl(wire.method, wire.uri).timeout(timeout);
      cancel?.check();
      request.followRedirects = false;
      request.maxRedirects = 0;
      for (final e in wire.headers.entries) {
        request.headers.set(e.key, e.value);
      }
      if (wire.length != null) request.contentLength = wire.length!;
      if (wire.body != null) {
        await request.addStream(wire.body!).timeout(timeout);
      }
      cancel?.check();
      final response = await request.close().timeout(timeout);
      cancel?.check();
      final headers = <String, String>{};
      response.headers.forEach(
        (name, values) => headers[name.toLowerCase()] = values.join(','),
      );
      // The returned media can be rejected on headers alone. Cancellation
      // therefore owns the actual response subscription even before a read
      // starts; it is not merely a check between received chunks.
      late final StreamController<List<int>> output;
      StreamSubscription<List<int>>? subscription;
      bool finished = false;
      late final VoidCallback cancelResponse;
      void finish([CampusApiFailure? failure]) {
        if (finished) return;
        finished = true;
        cancel?.removeListener(cancelResponse);
        if (failure != null) output.addError(failure);
        unawaited(output.close());
      }

      cancelResponse = () {
        if (finished) return;
        final active = subscription ??= response.listen((_) {});
        unawaited(active.cancel());
        finish(const CampusApiFailure(CampusFailureKind.cancelled));
      };
      output = StreamController<List<int>>(
        onListen: () {
          if (finished) return;
          subscription = response
              .timeout(timeout)
              .listen(
                output.add,
                onError: (Object error, StackTrace stack) {
                  unawaited(subscription?.cancel());
                  finish(
                    CampusApiFailure(
                      error is TimeoutException
                          ? CampusFailureKind.timeout
                          : CampusFailureKind.network,
                    ),
                  );
                },
                onDone: finish,
                cancelOnError: true,
              );
        },
        onPause: () => subscription?.pause(),
        onResume: () => subscription?.resume(),
        onCancel: () async {
          if (!finished) {
            finished = true;
            cancel?.removeListener(cancelResponse);
          }
          await subscription?.cancel();
        },
      );
      cancel?.removeListener(abort);
      cancel?.addListener(cancelResponse);
      handedOff = true;
      return CampusWireResponse(response.statusCode, headers, output.stream);
    } on TimeoutException {
      abort();
      throw const CampusApiFailure(CampusFailureKind.timeout);
    } on CampusApiFailure {
      rethrow;
    } catch (_) {
      cancel?.check();
      throw const CampusApiFailure(CampusFailureKind.network);
    } finally {
      if (!handedOff) cancel?.removeListener(abort);
    }
  }

  @override
  void close() => _client.close(force: true);
}

class HttpCampusBackend implements CampusBackend {
  HttpCampusBackend(
    this.config, {
    required this.resolve,
    CampusTransport? transport,
  }) : _transport = transport ?? HttpCampusTransport();
  final CampusServerConfig config;
  final CampusRouteResolver resolve;
  final CampusTransport _transport;
  @override
  bool get configured => true;
  @override
  Uri get origin => config.uri;
  Uri _uri(CampusRoute route, Map<String, String> query) {
    final base = config.uri;
    if (route.segments.any(
      (s) =>
          s.isEmpty ||
          s == '.' ||
          s == '..' ||
          s.codeUnits.any((u) => u < 32 || u == 127),
    )) {
      throw const CampusApiFailure(CampusFailureKind.unsupported);
    }
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((s) => s.isNotEmpty),
        ...route.segments,
      ],
      queryParameters: query.isEmpty ? null : query,
    );
  }

  Map<String, String> _headers(
    CampusRoute route,
    String? accessToken,
    String? mutationId,
  ) {
    if (route.auth &&
        (accessToken == null ||
            accessToken.isEmpty ||
            accessToken.codeUnits.any((u) => u < 33 || u > 126))) {
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    }
    if (route.mutation &&
        (mutationId == null ||
            !RegExp(r'^[A-Za-z0-9_-]{12,128}$').hasMatch(mutationId))) {
      throw const CampusApiFailure(
        CampusFailureKind.rejected,
        code: 'MUTATION_ID_REQUIRED',
      );
    }
    return {
      HttpHeaders.acceptHeader: 'application/json',
      if (route.auth) HttpHeaders.authorizationHeader: 'Bearer $accessToken',
      if (mutationId != null) 'Idempotency-Key': mutationId,
    };
  }

  CampusApiFailure _httpError(int status, {String? code}) {
    final kind = switch (status) {
      401 => CampusFailureKind.unauthenticated,
      403 => CampusFailureKind.forbidden,
      429 => CampusFailureKind.rateLimited,
      404 => CampusFailureKind.unsupported,
      >= 500 => CampusFailureKind.network,
      _ => CampusFailureKind.rejected,
    };
    return CampusApiFailure(kind, status: status, code: code);
  }

  Future<Map<String, Object?>> _json(CampusWireResponse res) async {
    final collector = BytesBuilder(copy: false);
    try {
      await for (final chunk in res.body) {
        if (collector.length + chunk.length > 1024 * 1024) {
          throw const CampusApiFailure(CampusFailureKind.invalidResponse);
        }
        collector.add(chunk);
      }
      final decoded = jsonDecode(utf8.decode(collector.takeBytes()));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      final code = decoded['code'];
      final safeCode =
          code is String && RegExp(r'^[A-Z0-9_]{1,48}$').hasMatch(code)
          ? code
          : null;
      if (res.status < 200 || res.status >= 300)
        throw _httpError(res.status, code: safeCode);
      if (decoded['ok'] != true) {
        throw CampusApiFailure(
          CampusFailureKind.rejected,
          status: res.status,
          code: safeCode,
        );
      }
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) throw const FormatException();
      return Map<String, Object?>.unmodifiable(data);
    } on CampusApiFailure {
      if (res.status == 401 || res.status == 403) throw _httpError(res.status);
      rethrow;
    } catch (_) {
      if (res.status < 200 || res.status >= 300) throw _httpError(res.status);
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
  }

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
    if (operation == CampusOperation.uploadBytes ||
        operation == CampusOperation.openMedia) {
      throw const CampusApiFailure(CampusFailureKind.unsupported);
    }
    cancellation?.check();
    final route = resolve(operation, resourceId);
    final headers = _headers(route, accessToken, mutationId);
    final hasBody = route.method != 'GET' && route.method != 'HEAD';
    final data = hasBody ? utf8.encode(jsonEncode(body)) : null;
    if (data != null)
      headers[HttpHeaders.contentTypeHeader] =
          'application/json; charset=utf-8';
    final res = await _transport.send(
      CampusWireRequest(
        uri: _uri(route, query),
        method: route.method,
        headers: headers,
        body: data == null ? null : Stream<List<int>>.value(data),
        length: data?.length,
        cancellation: cancellation,
      ),
    );
    final result = await _json(res);
    cancellation?.check();
    return result;
  }

  @override
  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async {
    if (length < 0 || length > 128 * 1024 * 1024)
      throw const CampusApiFailure(
        CampusFailureKind.rejected,
        code: 'INVALID_LENGTH',
      );
    final route = resolve(CampusOperation.uploadBytes, resourceId);
    final headers = _headers(route, accessToken, mutationId);
    headers[HttpHeaders.contentTypeHeader] = 'application/octet-stream';
    var transferred = 0;
    Stream<List<int>> bounded() async* {
      await for (final chunk in bytes) {
        cancellation?.check();
        transferred += chunk.length;
        if (transferred > length)
          throw const CampusApiFailure(
            CampusFailureKind.rejected,
            code: 'LENGTH_MISMATCH',
          );
        yield chunk;
        onProgress?.call(transferred, length);
      }
      if (transferred != length)
        throw const CampusApiFailure(
          CampusFailureKind.rejected,
          code: 'LENGTH_MISMATCH',
        );
    }

    final res = await _transport.send(
      CampusWireRequest(
        uri: _uri(route, const {}),
        method: route.method,
        headers: headers,
        body: bounded(),
        length: length,
        cancellation: cancellation,
      ),
    );
    final ack = await _json(res);
    if (transferred != length)
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    return ack;
  }

  @override
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    String? accessToken,
    CampusCancellation? cancellation,
  }) async {
    final route = resolve(CampusOperation.openMedia, resourceId);
    final headers = _headers(route, accessToken, null)
      ..[HttpHeaders.acceptHeader] = '*/*';
    final res = await _transport.send(
      CampusWireRequest(
        uri: _uri(route, const {}),
        method: route.method,
        headers: headers,
        cancellation: cancellation,
      ),
    );
    if (res.status < 200 || res.status >= 300) {
      // Parse an error envelope only within the same bounded response rules.
      await _json(res);
      throw _httpError(res.status);
    }
    return CampusMediaStream(
      res.body,
      int.tryParse(res.headers[HttpHeaders.contentLengthHeader] ?? ''),
      res.headers[HttpHeaders.contentTypeHeader],
    );
  }

  @override
  void close() => _transport.close();
}

/// Explicit opt-in. No deployed protocol has yet been supplied. An URL alone
/// never authorizes sending credentials using an assumed API.
CampusBackend buildConfiguredCampusBackend() {
  const base = String.fromEnvironment('CAMPUS_API_BASE_URL');
  const protocol = String.fromEnvironment('CAMPUS_API_PROTOCOL');
  if (base.isEmpty || protocol != 'rdfz-v1')
    return const UnavailableCampusBackend();
  try {
    return HttpCampusBackend(
      CampusServerConfig(base),
      resolve: proposedCampusV1,
    );
  } on CampusApiFailure {
    return const UnavailableCampusBackend();
  }
}

class CampusRemoteSession {
  const CampusRemoteSession._({
    required this.accessToken,
    required this.memberId,
    required this.classId,
    required this.name,
    required this.handle,
    required this.expiresAt,
    required this.role,
    required this.capabilities,
  });
  final String accessToken, memberId, name, handle, role;
  final String? classId;
  final DateTime expiresAt;
  final Set<String> capabilities;
  bool get valid => expiresAt.isAfter(DateTime.now());
  static CampusRemoteSession parse(Map<String, Object?> data) {
    final member = data['member'];
    final token = data['accessToken'];
    final expires = data['expiresAt'];
    if (member is! Map ||
        token is! String ||
        token.isEmpty ||
        token.length > 8192 ||
        token.codeUnits.any((u) => u < 33 || u > 126) ||
        expires is! String)
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    final id = member['id'],
        name = member['name'],
        handle = member['handle'],
        classId = member['classId'];
    final until = DateTime.tryParse(expires);
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        handle is! String ||
        handle.isEmpty ||
        (classId != null && classId is! String) ||
        until == null ||
        !until.isAfter(DateTime.now())) {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
    try {
      _id(id);
      if (classId != null) _id(classId as String);
    } on CampusApiFailure {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
    if (name.length > 256 || handle.length > 256)
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    final role = member['role'];
    final caps = data['capabilities'];
    return CampusRemoteSession._(
      accessToken: token,
      memberId: id,
      classId: classId as String?,
      name: name,
      handle: handle,
      expiresAt: until,
      role:
          role is String &&
              const {'student', 'teacher', 'schoolLeader'}.contains(role)
          ? role
          : 'none',
      capabilities: Set<String>.unmodifiable(
        caps is List ? caps.whereType<String>() : const <String>[],
      ),
    );
  }
}

/// Holds credentials in memory, not appearance preferences or forum snapshots.
/// Network completions are invalidated by a monotonically changing account
/// generation. An unconfigured endpoint is never a demo login.
class CampusSessionController extends ChangeNotifier {
  CampusSessionController({required CampusBackend backend})
    : _backend = backend;
  CampusBackend _backend;
  CampusBackend get backend => _backend;
  CampusRemoteSession? _session;
  CampusRemoteSession? get session => _session?.valid == true ? _session : null;
  int _epoch = 0;
  int get epoch => _epoch;
  bool _disposed = false;
  bool isCurrent(int value) => !_disposed && value == _epoch;
  final Set<CampusCancellation> _pending = {};
  Timer? _expiry;
  void _invalidate() {
    _expiry?.cancel();
    _expiry = null;
    _epoch++;
    for (final c in List<CampusCancellation>.of(_pending)) {
      c.cancel();
    }
    _pending.clear();
    _session = null;
    if (!_disposed) notifyListeners();
  }

  void replaceBackend(CampusBackend backend) {
    if (identical(_backend, backend)) return;
    final old = _backend;
    _backend = backend;
    _invalidate();
    old.close();
    if (!_disposed) notifyListeners();
  }

  Future<Map<String, Object?>> requestOtp(
    String phone, {
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    final generation = _epoch;
    cancellation ??= CampusCancellation();
    _pending.add(cancellation);
    try {
      final data = await _backend.request(
        CampusOperation.requestOtp,
        body: {'phone': phone},
        mutationId: mutationId ?? newCampusMutationId(),
        cancellation: cancellation,
      );
      cancellation.check();
      if (!isCurrent(generation))
        throw const CampusApiFailure(CampusFailureKind.cancelled);
      if (data['accepted'] != true ||
          data['challengeId'] is! String ||
          (data['challengeId'] as String).isEmpty) {
        throw const CampusApiFailure(CampusFailureKind.rejected);
      }
      return data;
    } finally {
      _pending.remove(cancellation);
    }
  }

  Future<CampusRemoteSession> verifyOtp({
    required String name,
    required String phone,
    required String code,
    required String challengeId,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    final generation = _epoch;
    cancellation ??= CampusCancellation();
    _pending.add(cancellation);
    try {
      final data = await _backend.request(
        CampusOperation.verifyOtp,
        body: {
          'name': name,
          'phone': phone,
          'code': code,
          'challengeId': challengeId,
        },
        mutationId: mutationId ?? newCampusMutationId(),
        cancellation: cancellation,
      );
      cancellation.check();
      if (!isCurrent(generation))
        throw const CampusApiFailure(CampusFailureKind.cancelled);
      final verified = CampusRemoteSession.parse(data);
      _epoch++;
      for (final other in List<CampusCancellation>.of(_pending)) {
        if (!identical(other, cancellation)) other.cancel();
      }
      _pending.clear();
      _session = verified;
      _expiry?.cancel();
      _expiry = Timer(
        verified.expiresAt.difference(DateTime.now()),
        _invalidate,
      );
      if (!_disposed) notifyListeners();
      return verified;
    } finally {
      _pending.remove(cancellation);
    }
  }

  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    final current = session;
    if (current == null) {
      if (_session != null) _invalidate();
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    }
    final generation = _epoch;
    final signal = cancellation ?? CampusCancellation();
    _pending.add(signal);
    try {
      final result = await _backend.request(
        operation,
        resourceId: resourceId,
        body: body,
        query: query,
        accessToken: current.accessToken,
        mutationId: mutationId,
        cancellation: signal,
      );
      signal.check();
      if (!isCurrent(generation))
        throw const CampusApiFailure(CampusFailureKind.cancelled);
      return result;
    } on CampusApiFailure catch (error) {
      if (error.kind == CampusFailureKind.unauthenticated &&
          isCurrent(generation))
        _invalidate();
      rethrow;
    } finally {
      _pending.remove(signal);
    }
  }

  /// A raw media response is still bound to the authentication epoch for the
  /// lifetime of its stream, not just the initial headers.
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    CampusCancellation? cancellation,
  }) async {
    final current = session;
    if (current == null)
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    final generation = epoch;
    final signal = cancellation ?? CampusCancellation();
    _pending.add(signal);
    void release() {
      _pending.remove(signal);
      signal.removeListener(release);
    }

    signal.addListener(release);
    try {
      final media = await backend.readMedia(
        resourceId,
        accessToken: current.accessToken,
        cancellation: signal,
      );
      signal.check();
      if (!isCurrent(generation))
        throw const CampusApiFailure(CampusFailureKind.cancelled);
      Stream<List<int>> guarded() async* {
        try {
          await for (final chunk in media.bytes) {
            signal.check();
            if (!isCurrent(generation))
              throw const CampusApiFailure(CampusFailureKind.cancelled);
            yield chunk;
          }
        } finally {
          release();
        }
      }

      return CampusMediaStream(guarded(), media.length, media.contentType);
    } on CampusApiFailure catch (error) {
      release();
      if (error.kind == CampusFailureKind.unauthenticated &&
          isCurrent(generation))
        _invalidate();
      rethrow;
    } catch (_) {
      release();
      rethrow;
    }
  }

  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    required String mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async {
    final current = session;
    if (current == null)
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    final generation = epoch;
    final signal = cancellation ?? CampusCancellation();
    _pending.add(signal);
    try {
      final result = await backend.upload(
        resourceId,
        bytes,
        length,
        accessToken: current.accessToken,
        mutationId: mutationId,
        cancellation: signal,
        onProgress: (done, total) {
          if (isCurrent(generation) && !signal.isCancelled)
            onProgress?.call(done, total);
        },
      );
      if (!isCurrent(generation))
        throw const CampusApiFailure(CampusFailureKind.cancelled);
      signal.check();
      return result;
    } on CampusApiFailure catch (error) {
      if (error.kind == CampusFailureKind.unauthenticated &&
          isCurrent(generation))
        _invalidate();
      rethrow;
    } finally {
      _pending.remove(signal);
    }
  }

  Future<void> signOut() async {
    final prior = session;
    final backend = _backend;
    _invalidate(); // remove private UI before any network wait
    if (prior != null)
      await backend.request(
        CampusOperation.logout,
        accessToken: prior.accessToken,
        mutationId: newCampusMutationId(),
      );
  }

  void clear() => _invalidate();
  @override
  void dispose() {
    _disposed = true;
    _invalidate();
    _backend.close();
    super.dispose();
  }
}

class CampusBackendScope extends InheritedNotifier<CampusSessionController> {
  const CampusBackendScope({
    super.key,
    required CampusSessionController controller,
    required super.child,
  }) : super(notifier: controller);
  static CampusSessionController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<CampusBackendScope>()
      ?.notifier;
  static CampusSessionController of(BuildContext context) => maybeOf(context)!;
}
