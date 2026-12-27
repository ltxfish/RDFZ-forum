import 'package:flutter/foundation.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_types.dart';

enum ServerContactState {
  none,
  requestSent,
  requestReceived,
  accepted,
  declined,
  blocked,
}

String _text(
  Object? value,
  String key, {
  int maximum = 256,
  bool empty = false,
}) {
  if (value is! String ||
      value.runes.length > maximum ||
      (!empty && value.trim().isEmpty) ||
      value.contains(String.fromCharCode(0))) {
    throw FormatException('Invalid $key');
  }
  return value;
}

DateTime _date(Object? value) {
  final time = value is String ? DateTime.tryParse(value) : null;
  if (time == null) throw const FormatException('Invalid server timestamp');
  return time;
}

List<Object?> _list(Object? value, int maximum, String key) {
  if (value is! List || value.length > maximum)
    throw FormatException('Invalid $key');
  return List<Object?>.from(value);
}

@immutable
class ServerDirectPeer {
  const ServerDirectPeer._(this.id, this.name);
  final String id, name;
  factory ServerDirectPeer.fromJson(Object? value) {
    final map = requireCampusMap(value, 'peer');
    return ServerDirectPeer._(
      requireCampusResourceId(map['id'], 'peer id'),
      _text(map['name'], 'peer name', maximum: 80),
    );
  }
}

@immutable
class ServerDirectMessage {
  const ServerDirectMessage._({
    required this.id,
    required this.senderId,
    required this.text,
    required this.createdAt,
    required this.media,
  });
  final String id, senderId, text;
  final DateTime createdAt;
  final List<CampusMediaRef> media;

  factory ServerDirectMessage.fromJson(Object? value) {
    final map = requireCampusMap(value, 'message');
    final media = _list(
      map['media'] ?? const [],
      4,
      'message media',
    ).map(CampusMediaRef.fromJson).toList(growable: false);
    final text = _text(map['text'], 'message text', maximum: 4096, empty: true);
    if (text.trim().isEmpty && media.isEmpty)
      throw const FormatException('Empty server message');
    if (media.map((m) => m.id).toSet().length != media.length) {
      throw const FormatException('Duplicate message media');
    }
    return ServerDirectMessage._(
      id: requireCampusResourceId(map['id'], 'message id'),
      senderId: requireCampusResourceId(map['senderId'], 'sender id'),
      text: text,
      createdAt: _date(map['createdAt']),
      media: List.unmodifiable(media),
    );
  }
}

@immutable
class ServerConversation {
  const ServerConversation._({
    required this.id,
    required this.peer,
    required this.contact,
    required this.updatedAt,
    this.requestId,
    this.lastMessage,
  });
  final String id;
  final ServerDirectPeer peer;
  final ServerContactState contact;
  final DateTime updatedAt;
  final String? requestId;
  final ServerDirectMessage? lastMessage;
  bool get canSend => contact == ServerContactState.accepted;

  factory ServerConversation.fromJson(Object? value) {
    final map = requireCampusMap(value, 'conversation');
    final contact = ServerContactState.values
        .where((v) => v.name == map['contact'])
        .firstOrNull;
    if (contact == null)
      throw const FormatException('Invalid contact relationship');
    final requestId = map['requestId'] == null
        ? null
        : requireCampusResourceId(map['requestId'], 'contact request id');
    if (contact == ServerContactState.requestReceived && requestId == null) {
      throw const FormatException('Missing contact request id');
    }
    return ServerConversation._(
      id: requireCampusResourceId(map['id'], 'conversation id'),
      peer: ServerDirectPeer.fromJson(map['peer']),
      contact: contact,
      updatedAt: _date(map['updatedAt']),
      requestId: requestId,
      lastMessage: map['lastMessage'] == null
          ? null
          : ServerDirectMessage.fromJson(map['lastMessage']),
    );
  }
}

@immutable
class ServerDirectPage<T> {
  const ServerDirectPage(this.items, this.nextCursor);
  final List<T> items;
  final String? nextCursor;
  static ServerDirectPage<T> parse<T>(
    Map<String, Object?> value,
    T Function(Object?) parse,
  ) {
    final raw = _list(value['items'], 100, 'page items');
    final cursor = value['nextCursor'];
    if (cursor != null &&
        (cursor is! String ||
            cursor.isEmpty ||
            cursor.length > 512 ||
            cursor.codeUnits.any((u) => u < 32 || u == 127))) {
      throw const FormatException('Invalid page cursor');
    }
    return ServerDirectPage(
      List.unmodifiable(raw.map(parse)),
      cursor as String?,
    );
  }
}

/// Only calls the injected server contract. No seed peers, local messages,
/// hypothetical incoming messages, fake accepted requests or fallback ACKs.
class ServerDirectRepository {
  const ServerDirectRepository(this.controller);
  final CampusSessionController controller;

  Future<T> _parse<T>(
    Future<Map<String, Object?>> response,
    T Function(Map<String, Object?>) parse,
  ) async {
    try {
      return parse(await response);
    } on FormatException {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
  }

  Future<ServerDirectPage<ServerConversation>> conversations({
    String? peerId,
    String? cursor,
    CampusCancellation? cancellation,
  }) {
    if (peerId != null) requireCampusResourceId(peerId, 'peer id');
    return _parse(
      controller.request(
        CampusOperation.conversations,
        query: {
          if (peerId != null) 'peerId': peerId,
          if (cursor != null) 'cursor': cursor,
        },
        cancellation: cancellation,
      ),
      (data) {
        final result = ServerDirectPage.parse<ServerConversation>(
          data,
          ServerConversation.fromJson,
        );
        if (result.items.map((e) => e.id).toSet().length !=
                result.items.length ||
            peerId != null && result.items.any((e) => e.peer.id != peerId)) {
          throw const FormatException('Unexpected conversation list');
        }
        return result;
      },
    );
  }

  Future<ServerDirectPage<ServerDirectMessage>> messages(
    String conversationId, {
    String? cursor,
    CampusCancellation? cancellation,
  }) => _parse(
    controller.request(
      CampusOperation.conversationMessages,
      resourceId: requireCampusResourceId(conversationId),
      query: {if (cursor != null) 'cursor': cursor},
      cancellation: cancellation,
    ),
    (data) {
      final result = ServerDirectPage.parse<ServerDirectMessage>(
        data,
        ServerDirectMessage.fromJson,
      );
      if (result.items.map((e) => e.id).toSet().length != result.items.length) {
        throw const FormatException('Duplicate message id');
      }
      return result;
    },
  );

  Future<ServerDirectMessage> send({
    required String conversationId,
    required String text,
    required List<CampusMediaRef> media,
    required String mutationId,
    CampusCancellation? cancellation,
  }) {
    final owner = controller.session?.memberId;
    if (owner == null)
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    final ids = media.map((m) => m.id).toList(growable: false);
    if (text.runes.length > 1000 ||
        text.trim().isEmpty && media.isEmpty ||
        media.length > 4 ||
        ids.toSet().length != ids.length) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    final sent = text.trim();
    return _parse(
      controller.request(
        CampusOperation.sendMessage,
        resourceId: requireCampusResourceId(conversationId),
        body: {'text': sent, 'mediaIds': ids},
        mutationId: mutationId,
        cancellation: cancellation,
      ),
      (data) {
        if (data['accepted'] == false) {
          throw const CampusApiFailure(CampusFailureKind.rejected);
        }
        if (data['accepted'] != true) {
          throw const FormatException('Missing server message acknowledgement');
        }
        final message = ServerDirectMessage.fromJson(data['message']);
        if (message.senderId != owner ||
            message.text != sent ||
            !listEquals(message.media.map((m) => m.id).toList(), ids)) {
          throw const FormatException('Message acknowledgement mismatch');
        }
        return message;
      },
    );
  }

  Future<ServerConversation> requestContact(
    String peerId, {
    required String mutationId,
    CampusCancellation? cancellation,
  }) => _parse(
    controller.request(
      CampusOperation.requestContact,
      body: {'peerId': requireCampusResourceId(peerId)},
      mutationId: mutationId,
      cancellation: cancellation,
    ),
    (data) {
      final conversation = ServerConversation.fromJson(data['conversation']);
      if (conversation.peer.id != peerId ||
          !(conversation.contact == ServerContactState.requestSent ||
              conversation.contact == ServerContactState.accepted)) {
        throw const FormatException('Contact receipt mismatch');
      }
      return conversation;
    },
  );

  Future<ServerConversation> respondContact(
    ServerConversation conversation, {
    required bool accept,
    required String mutationId,
    CampusCancellation? cancellation,
  }) {
    if (conversation.contact != ServerContactState.requestReceived ||
        conversation.requestId == null) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    return _parse(
      controller.request(
        CampusOperation.respondContact,
        resourceId: conversation.requestId,
        body: {'decision': accept ? 'accept' : 'decline'},
        mutationId: mutationId,
        cancellation: cancellation,
      ),
      (data) {
        final result = ServerConversation.fromJson(data['conversation']);
        if (result.id != conversation.id ||
            result.peer.id != conversation.peer.id ||
            result.contact !=
                (accept
                    ? ServerContactState.accepted
                    : ServerContactState.declined)) {
          throw const FormatException('Contact response mismatch');
        }
        return result;
      },
    );
  }

  /// A block response is server-authoritative. The caller refreshes its
  /// conversation afterwards rather than inventing the unblocked state.
  Future<void> setBlock(
    String peerId, {
    required bool blocked,
    required String mutationId,
    CampusCancellation? cancellation,
  }) => _parse(
    controller.request(
      CampusOperation.setBlock,
      resourceId: requireCampusResourceId(peerId),
      body: {'blocked': blocked},
      mutationId: mutationId,
      cancellation: cancellation,
    ),
    (data) {
      if (data['blocked'] != blocked)
        throw const FormatException('Block receipt mismatch');
    },
  );

  Future<String> report({
    required String peerId,
    required String conversationId,
    required String reason,
    String? messageId,
    required String mutationId,
    CampusCancellation? cancellation,
  }) {
    if (!const {
      'harassment',
      'bullying',
      'privacy',
      'inappropriate',
      'other',
    }.contains(reason)) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    return _parse(
      controller.request(
        CampusOperation.report,
        body: {
          'peerId': requireCampusResourceId(peerId),
          'conversationId': requireCampusResourceId(conversationId),
          'reason': reason,
          if (messageId != null)
            'messageId': requireCampusResourceId(messageId),
        },
        mutationId: mutationId,
        cancellation: cancellation,
      ),
      (data) {
        if (data['accepted'] != true)
          throw const FormatException('Missing report acknowledgement');
        return requireCampusResourceId(data['reportId'], 'report id');
      },
    );
  }
}
