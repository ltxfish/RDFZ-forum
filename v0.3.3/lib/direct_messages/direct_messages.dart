import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/visual/campus_restriction_notice.dart';

import 'direct_message_pages.dart';
import 'direct_message_store.dart';
import 'server_direct_pages.dart';

export 'direct_message_store.dart'
    show DirectMessageStorage, NativeDirectMessageStorage;

/// The sole real route entry used by Drawer and profile. It uses the actual
/// ForumScope session and live restrictions; display names, profile badges,
/// phone numbers, and caller-provided peer labels are never authorization.
abstract final class DirectMessages {
  // Only one private writer for a given owner in this local runtime. The
  // route's store is disposed after flush; no account's conversation remains
  // in a process-wide media/feed cache.
  static final _openOwners = <String>{};

  static Future<void> open(
    BuildContext context, {
    String? peerId,
    DirectMessageStorage? storage,
    PrivateAttachmentStorage? attachments,
  }) async {
    final forum = context.getInheritedWidgetOfExactType<ForumScope>()?.store;
    final controller = context
        .getInheritedWidgetOfExactType<CampusBackendScope>()
        ?.notifier;
    final authenticated =
        controller?.backend.configured == true && controller?.session != null;
    // Production has no ForumScope. Only the expressly launched old ForumApp
    // fixture can use the previous local path. A verified server scope wins,
    // even if a fixture is co-mounted for development.
    if (authenticated || (storage == null && forum == null)) {
      await Navigator.of(context).push<void>(
        ForumMaterialPageRoute<void>(
          builder: (_) =>
              ServerDirectMessagesPage(controller: controller, peerId: peerId),
        ),
      );
      return;
    }
    final fixtureStorage = storage ?? const NativeDirectMessageStorage();
    final session = forum?.campusSession;
    if (forum == null ||
        session == null ||
        session.classId.isEmpty ||
        !DirectMessageStore.isOpaqueAccount(session.memberId)) {
      LocalReceipt.capture(context)?.show('本机身份尚未确认，无法打开私聊记录');
      return;
    }
    final owner = session.memberId;
    if (!_openOwners.add(owner)) {
      LocalReceipt.capture(context)?.show('本机私聊窗口正在打开或关闭');
      return;
    }
    // This build has no trusted contact directory/transport. Only bundled
    // synthetic profiles are admitted into its explicitly local experience.
    final store = DirectMessageStore(
      account: owner,
      peers: [
        for (final p in ForumStore.seedUsers.values)
          if (p.id != owner &&
              p.id != ForumStore.meId &&
              forum.users.containsKey(p.id))
            DirectPeer(p.id, p.name),
      ],
      storage: fixtureStorage,
      attachments: attachments,
      allowsContact: () =>
          forum.campusSession.memberId == owner &&
          forum.campusSession.classId == session.classId &&
          forum.allowsCampusAction(CampusAction.sendPrivateMessage),
      restrictionChanges: forum,
      clock: forum.campusNow,
    );

    Widget notice(BuildContext c) => CampusRestrictionNotice(
      restriction: forum.campusRestriction,
      action: CampusAction.sendPrivateMessage,
      compact: true,
      preservesDraft: true,
      updates: forum,
      readCurrent: () => forum.campusRestriction,
    );

    bool sessionGuard(BuildContext c) {
      final actual = c.dependOnInheritedWidgetOfExactType<ForumScope>()?.store;
      final valid =
          identical(actual, forum) &&
          actual?.campusSession.memberId == owner &&
          actual?.campusSession.classId == session.classId;
      if (!valid) store.invalidateSession();
      return valid;
    }

    Future<void>? released;
    Future<void> release() => released ??= (() async {
      try {
        await store.flush();
      } finally {
        store.dispose();
        _openOwners.remove(owner);
      }
    })();

    try {
      final valid = peerId != null && store.peer(peerId) != null;
      final route = ForumMaterialPageRoute<void>(
        builder: (_) => _DirectRouteLease(
          release: () => unawaited(release()),
          child: valid
              ? DirectThreadPage(
                  store: store,
                  peerId: peerId,
                  restrictionBuilder: notice,
                  sessionGuard: sessionGuard,
                )
              : DirectMessagesPage(
                  store: store,
                  restrictionBuilder: notice,
                  sessionGuard: sessionGuard,
                  entryNotice: peerId == null
                      ? null
                      : '当前仅支持本机示例联系人，未连接真实私聊服务。',
                ),
        ),
      );
      await Navigator.of(context).push<void>(route);
      await route.completed;
    } finally {
      await release();
    }
  }
}

/// Navigator teardown on logout may not complete a pushed route's result
/// future. Its actual subtree disposal also releases the per-account writer.
class _DirectRouteLease extends StatefulWidget {
  const _DirectRouteLease({required this.release, required this.child});
  final VoidCallback release;
  final Widget child;
  @override
  State<_DirectRouteLease> createState() => _DirectRouteLeaseState();
}

class _DirectRouteLeaseState extends State<_DirectRouteLease> {
  @override
  void dispose() {
    widget.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
