import 'package:flutter/foundation.dart';

/// A server may restrict specific write actions. These capabilities are
/// independent from the author's public verified role and from class/audience
/// membership. The client never grants a right to punish another account.
enum CampusAction {
  publishPost,
  replyPost,
  sendPrivateMessage,
  createCommunity,
  joinCommunity,
  follow, // only adding a relationship; cancellation must remain allowed
}

enum CampusRestrictionReason { communityRules, safety, review, other }

@immutable
class CampusRestriction {
  CampusRestriction({
    required Set<CampusAction> denied,
    required this.reason,
    DateTime? untilUtc,
  }) : denied = Set.unmodifiable(denied),
       untilUtc = untilUtc?.toUtc();

  final Set<CampusAction> denied;
  final CampusRestrictionReason reason;

  /// Informational only. Never automatically restore a capability based on a
  /// locally editable clock. The authenticated service must clear the state.
  final DateTime? untilUtc;
  bool denies(CampusAction action) => denied.contains(action);
}

/// Ephemeral authenticated service result, bound to the currently signed-in
/// account. Do not load this value from forum snapshots, user-entered names,
/// phone/OTP fields, profile roles or badge metadata.
@immutable
class CampusRestrictionSnapshot {
  const CampusRestrictionSnapshot.disconnected()
    : viewerId = null,
      _restriction = null;

  /// This constructor is only the adapter contract, NOT an authentication
  /// mechanism. The future backend adapter must validate issuer/session,
  /// account binding and freshness before constructing it.
  CampusRestrictionSnapshot.fromVerifiedServer({
    required String viewerId,
    required CampusRestriction? restriction,
  }) : viewerId = viewerId.isEmpty ? null : viewerId,
       _restriction = viewerId.isEmpty ? null : restriction;

  final String? viewerId;
  final CampusRestriction? _restriction;

  CampusRestriction? forViewer(String currentViewerId) =>
      viewerId == null || viewerId != currentViewerId ? null : _restriction;
}

/// Only the future authenticated service adapter populates this directory.
/// Disconnection is not a server clearance: the current app remains a local
/// prototype, never claiming any online request is authorized or delivered.
class CampusRestrictionDirectory
    extends ValueNotifier<CampusRestrictionSnapshot> {
  CampusRestrictionDirectory()
    : super(const CampusRestrictionSnapshot.disconnected());

  void updateFromVerifiedServer({
    required String viewerId,
    required CampusRestriction? restriction,
  }) {
    value = CampusRestrictionSnapshot.fromVerifiedServer(
      viewerId: viewerId,
      restriction: restriction,
    );
  }

  /// Current session ends. Online authority cannot continue after logout.
  void clear() => value = const CampusRestrictionSnapshot.disconnected();
}
