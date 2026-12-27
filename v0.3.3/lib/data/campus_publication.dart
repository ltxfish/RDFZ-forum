part of 'models.dart';

extension CampusPublication on ForumStore {
  bool _curated(Post p) =>
      p.publication.revision == 0 &&
      !p.mine &&
      const {'s1', 's2', 's3', 's6'}.contains(p.id);
  bool _verifiedLocal() =>
      campusSession.memberId.isNotEmpty && campusSession.classId.isNotEmpty;
  bool _inClass(Post p) =>
      _verifiedLocal() && campusSession.belongsTo(p.classId);
  bool _schoolTarget(Post p) =>
      p.groupId == null && const {'全校', '校园', '社团'}.contains(p.board);
  bool inSchool(Post p) => _inSchoolAt(p, campusNow().millisecondsSinceEpoch);
  bool _inSchoolAt(Post p, int nowMs) =>
      _verifiedLocal() &&
      _schoolTarget(p) &&
      p.publication.holdReason == null &&
      (_curated(p) ||
          (p.publication.approvedRevision == p.publication.revision &&
              nowMs >=
                  (p.publication.editedAtMs ?? p.at) +
                      classDwell.inMilliseconds));
  bool canReadCampusPost(Post p) => p.groupId != null
      ? canReadGroupId(p.groupId!)
      : _inClass(p) || inSchool(p);
  bool canDiscuss(Post p) =>
      p.groupId != null ? canReadGroupId(p.groupId!) : _inClass(p);
  int visibleReplyCount(Post p) =>
      canDiscuss(p) ? _indexes.count(_replies, p) : 0;
  DateTime _eligibleAt(Post p) => DateTime.fromMillisecondsSinceEpoch(
    p.publication.editedAtMs ?? p.at,
  ).add(classDwell);
  CampusPhase phaseOf(Post p) {
    if (!_schoolTarget(p)) return CampusPhase.classOnly;
    if (p.publication.holdReason == 'blocked') return CampusPhase.blocked;
    if (p.publication.holdReason != null) return CampusPhase.needsHuman;
    if (inSchool(p)) return CampusPhase.approved;
    if (campusNow().isBefore(_eligibleAt(p))) return CampusPhase.holding;
    if (p.publication.activeRevision == p.publication.revision)
      return CampusPhase.reviewing;
    return CampusPhase.queued;
  }

  String audienceLabel(Post p) {
    if (p.groupId != null) return '群组';
    switch (phaseOf(p)) {
      case CampusPhase.classOnly:
        return '本班可见';
      case CampusPhase.holding:
        return '班内留存中 · 尚未公开';
      case CampusPhase.queued:
        return campusReviewer == null ? '等待审核服务 · 仅本班可见' : '等待审核 · 仅本班可见';
      case CampusPhase.reviewing:
        return '审核中 · 仅本班可见';
      case CampusPhase.needsHuman:
        return '待人工复核 · 尚未公开';
      case CampusPhase.blocked:
        return '未通过审核 · 尚未公开';
      case CampusPhase.approved:
        return _curated(p) ? '全校展示 · 示例内容' : '已审核 · 全校可见';
    }
  }

  bool editMyCampusText(Post p, String text) {
    if (!allowsCampusAction(CampusAction.publishPost)) return false;
    final replacement = text.trim();
    if (!posts.contains(p) ||
        !(p.groupId != null ? canDiscuss(p) : _inClass(p)) ||
        !p.mine ||
        p.authorId != campusSession.memberId ||
        replacement.isEmpty ||
        replacement == p.body ||
        replacement.length > 1000)
      return false;
    p._body = replacement;
    p.publication.changed();
    p.publication.editedAtMs = campusNow().millisecondsSinceEpoch;
    save();
    return true;
  }

  bool editMyClassReply(Reply r, String text) {
    if (!allowsCampusAction(CampusAction.replyPost)) return false;
    final p = postById(r.postId), replacement = text.trim();
    if (p == null ||
        !replies.contains(r) ||
        !(p.groupId != null ? canDiscuss(p) : _inClass(p)) ||
        (p.groupId == null && r.classId != p.classId) ||
        !r.mine ||
        r.authorId != campusSession.memberId ||
        replacement.isEmpty ||
        replacement == r.body ||
        replacement.length > 1000)
      return false;
    r._body = replacement;
    p.publication.changed();
    save();
    return true;
  }

  // Snapshot the exact revision and accept only that revision's verdict.
  // A missing reviewer leaves every new request pending.
  Future<void> reviewIfDue(Post p) async {
    await _reviewRequest(p);
  }

  Future<bool> _reviewRequest(Post p) async {
    final gateway = campusReviewer;
    if (gateway == null ||
        !_inClass(p) ||
        !posts.contains(p) ||
        phaseOf(p) != CampusPhase.queued)
      return true;
    final state = p.publication, revision = state.revision;
    state.activeRevision = revision;
    final input = CampusReviewInput(
      postId: p.id,
      revision: revision,
      body: p.body,
      classComments: _indexes
          .rawReplies(_replies, p.id)
          .where((r) => r.postId == p.id && r.classId == p.classId)
          .map((r) => r.body),
      hasAttachment: p.hasMedia,
    );
    _announceCampus();
    var verdict = CampusVerdict.unavailable;
    try {
      verdict = await gateway
          .review(input)
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
    if (!posts.contains(p) ||
        state.revision != revision ||
        state.activeRevision != revision ||
        state.holdReason != null)
      return true;
    state.activeRevision = null;
    switch (verdict) {
      case CampusVerdict.approved:
        if (input.hasAttachment) {
          state.holdReason = 'human';
        } else {
          state.approvedRevision = revision;
        }
        break;
      case CampusVerdict.blocked:
        state.holdReason = 'blocked';
        break;
      case CampusVerdict.needsHuman:
        state.holdReason = 'human';
        break;
      case CampusVerdict.unavailable:
        break;
    }
    if (verdict == CampusVerdict.unavailable) {
      _announceCampus();
      return false;
    }
    if (await save()) return true;
    if (posts.contains(p) && state.revision == revision) {
      state.approvedRevision = null;
      _announceCampus();
    }
    return false;
  }

  Future<void> refreshCampusReviews({bool reportUnavailable = false}) async {
    if (campusReviewer == null) {
      _announceCampus();
      return;
    }
    var unavailable = false;
    for (final p in List<Post>.of(posts)) {
      if (!await _reviewRequest(p)) unavailable = true;
    }
    if (unavailable && reportUnavailable) throw StateError('部分审核请求未完成');
  }

  // Local record only; this is not a report to school staff.
  void flagForReview(Post p) {
    if (!canReadCampusPost(p) || !posts.contains(p)) return;
    p.publication.changed();
    p.publication.holdReason = 'human';
    save();
  }

  void appeal(Post p) {
    if (p.authorId != campusSession.memberId ||
        !p.mine ||
        phaseOf(p) != CampusPhase.blocked)
      return;
    p.publication.changed();
    p.publication.holdReason = 'human';
    save();
  }

  /// Undo applies only to this exact generation; never revive old approval.
  Future<LocalReviewReceipt?> recordLocalReview(
    Post p, {
    bool appealRequest = false,
  }) async {
    if (!loaded ||
        loadError != null ||
        _resetting ||
        !identical(postById(p.id), p) ||
        p.groupId != null)
      return null;
    final state = p.publication;
    if (appealRequest) {
      if (!p.mine ||
          p.authorId != campusSession.memberId ||
          phaseOf(p) != CampusPhase.blocked)
        return null;
    } else if (state.holdReason != null)
      return null;
    final before = state.holdReason;
    state.changed();
    state.holdReason = 'human';
    final rev = state.revision;
    final ok = await save();
    if (!ok) {
      if (posts.contains(p) &&
          state.revision == rev &&
          state.holdReason == 'human') {
        state.changed();
        state.holdReason = before;
        _announceCampus();
      }
      return null;
    }
    if (!posts.contains(p) ||
        state.revision != rev ||
        state.holdReason != 'human')
      return null;
    return LocalReviewReceipt._(this, p, rev, before);
  }

  Future<bool> undoLocalReview(LocalReviewReceipt receipt) async {
    final p = receipt._post, state = p.publication;
    if (!identical(receipt._store, this) ||
        receipt._used ||
        !loaded ||
        loadError != null ||
        _resetting ||
        !posts.contains(p) ||
        state.revision != receipt._revision ||
        state.holdReason != 'human')
      return false;
    receipt._used = true;
    state.changed();
    state.holdReason = receipt._previousHold;
    final rev = state.revision;
    if (await save()) return true;
    if (posts.contains(p) &&
        state.revision == rev &&
        state.holdReason == receipt._previousHold) {
      state.changed();
      state.holdReason = 'human';
      _announceCampus();
    }
    return false;
  }

  List<Post> _schoolFeed({bool chronological = false}) {
    final now = campusNow();
    final nowMs = now.millisecondsSinceEpoch;
    final candidates = posts
        .where((p) => !hidden.contains(p.id) && _inSchoolAt(p, nowMs))
        .toList();
    return _schoolCache.order(
      candidates,
      following,
      now,
      chronological: chronological,
    );
  }
}

class LocalReviewReceipt {
  LocalReviewReceipt._(
    this._store,
    this._post,
    this._revision,
    this._previousHold,
  );
  final ForumStore _store;
  final Post _post;
  final int _revision;
  final String? _previousHold;
  bool _used = false;
}
