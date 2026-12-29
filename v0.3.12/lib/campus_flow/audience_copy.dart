// Read-only UI copy for the offline campus publication policy. These labels
// never grant visibility; only ForumStore can authorize access.
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';

bool requestsSchoolPublication(String board, {String? groupId}) =>
    groupId == null && const {'全校', '校园', '社团'}.contains(board);

String boardScopeLabel(String board) => switch (board) {
  '本班级' => '本班',
  '全校' => '申请全校',
  '校园' || '社团' => '申请全校 · $board',
  _ => '本班',
};

bool ownsCampusPost(ForumStore store, Post post) =>
    post.mine && post.authorId == store.campusSession.memberId;

/// Visible only to the author, not to classmates or other classes.
String? ownSubmissionStatus(ForumStore store, Post post) {
  final current = store.postById(post.id);
  if (current == null ||
      !ownsCampusPost(store, current) ||
      !requestsSchoolPublication(current.board, groupId: current.groupId)) {
    return null;
  }
  final phase = store.phaseOf(current);
  return switch (phase) {
    CampusPhase.holding || CampusPhase.queued =>
      store.campusReviewer == null
          ? '待送审 · 仅本机'
          : phase == CampusPhase.holding
          ? '班内留存中'
          : '待审核',
    CampusPhase.reviewing => '审核中',
    CampusPhase.needsHuman => '待人工复核 · 仅本机',
    CampusPhase.blocked => '未通过审核',
    CampusPhase.classOnly || CampusPhase.approved => null,
  };
}

/// One concise, truthful audience label for the detail page. The author gets
/// their private workflow status, but classmates only see the actual scope.
String detailAudience(ForumStore store, Post post) {
  final current = store.postById(post.id);
  if (current == null) return '';
  if (current.groupId != null) return '本机群组';
  if (store.inSchool(current)) {
    return store.audienceLabel(current).contains('示例内容') ? '全校 · 示例内容' : '全校';
  }
  final status = ownSubmissionStatus(store, current);
  return status == null ? '仅本班' : '仅本班 · $status';
}
