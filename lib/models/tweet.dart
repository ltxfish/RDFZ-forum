// Tweet view-model, inherited from TweaXy (MIT, see LICENSE) and trimmed.
//
// Exact from snapshot: class `Tweet`, and the toString() fragments
// 'Tweet {userImage: ', ', userName: ', ', userHandle: ', ', userId: ',
// ', tweetText: ', ', likesCount: ', ', viewsCount: ', ', retweetsCount: ',
// ', commentsCount: ', 'isUserLiked: ', ', isUserRetweeted: ', ', isUserCommented: '.
// Field order inside toString() and the extra fields (id, image, time,
// isUserSaved, board) are inferred.

class Tweet {
  Tweet({
    required this.id,
    required this.userImage,
    required this.userName,
    required this.userHandle,
    required this.userId,
    required this.tweetText,
    this.image,
    this.time = '刚刚',
    this.board,
    this.likesCount = 0,
    this.viewsCount = 0,
    this.retweetsCount = 0,
    this.commentsCount = 0,
    this.isUserLiked = false,
    this.isUserRetweeted = false,
    this.isUserCommented = false,
    this.isUserSaved = false,
  });

  final String id;

  /// Avatar seed: in this local build it is the display name's first char
  /// (no network avatars — the release has no http client at all).
  final String userImage;
  final String userName;
  final String userHandle;
  final String userId;
  final String tweetText;

  /// Local file path or `assets/...` path of an attached picture.
  final String? image;
  final String time;
  final String? board;

  int likesCount;
  int viewsCount;
  int retweetsCount;
  int commentsCount;
  bool isUserLiked;
  bool isUserRetweeted;
  bool isUserCommented;
  bool isUserSaved;

  @override
  String toString() {
    return 'Tweet {userImage: $userImage, userName: $userName, userHandle: $userHandle'
        ', userId: $userId, tweetText: $tweetText, likesCount: $likesCount'
        ', viewsCount: $viewsCount, retweetsCount: $retweetsCount'
        ', commentsCount: $commentsCount,\n'
        'isUserLiked: $isUserLiked, isUserRetweeted: $isUserRetweeted'
        ', isUserCommented: $isUserCommented}';
  }
}
