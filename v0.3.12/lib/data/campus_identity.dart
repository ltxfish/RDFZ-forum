import 'package:flutter/foundation.dart';

/// Public, display-only campus identity as verified by a connected service.
/// A local display name, old profile flag, phone entry, or SMS field is never
/// a source of this value. These roles grant no class, moderation or media
/// access; the authenticated server must enforce those policies separately.
enum CampusVerifiedRole { student, teacher, schoolLeader }

@immutable
class CampusIdentitySnapshot {
  const CampusIdentitySnapshot.disconnected()
    : viewerId = null,
      _roles = const {};

  /// For the future authenticated API adapter, after session/issuer and
  /// account binding have been verified. This is not a credential verifier.
  /// Unknown or unverified server roles must be omitted by that adapter.
  CampusIdentitySnapshot.fromVerifiedServer({
    required String viewerId,
    required Map<String, CampusVerifiedRole> roles,
  }) : viewerId = viewerId.isEmpty ? null : viewerId,
       _roles = Map.unmodifiable(roles);

  final String? viewerId;
  final Map<String, CampusVerifiedRole> _roles;

  CampusVerifiedRole? roleFor({
    required String currentViewerId,
    required String? authorId,
  }) {
    if (viewerId == null ||
        viewerId != currentViewerId ||
        authorId == null ||
        authorId.isEmpty) {
      return null;
    }
    return _roles[authorId];
  }
}

/// Ephemeral projection. The offline app never fills it. A future
/// authenticated backend adapter replaces the entire snapshot on a trusted
/// update and calls clear on logout, session invalidation, expiry or
/// revocation. Do not persist or deserialize it alongside local forum data.
class CampusIdentityDirectory extends ValueNotifier<CampusIdentitySnapshot> {
  CampusIdentityDirectory()
    : super(const CampusIdentitySnapshot.disconnected());

  void updateFromVerifiedServer({
    required String viewerId,
    required Map<String, CampusVerifiedRole> roles,
  }) {
    value = CampusIdentitySnapshot.fromVerifiedServer(
      viewerId: viewerId,
      roles: roles,
    );
  }

  void clear() => value = const CampusIdentitySnapshot.disconnected();
}
