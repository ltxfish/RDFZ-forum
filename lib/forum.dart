// Forum data + post widgets.
//
// Exact from snapshot / APK:
//   * class names Forum, Post, PostTile, StudyGroup (with `StudyGroup.read`),
//     BoardPage, ThreadPage; identifiers `boards` (getter), `publicBoard`,
//     `repost`, `reposts`, `mine`, `saved`, `toast`, `clearPhoto`, `court`;
//     widget key 'tweet_container_key'.
//   * Platform channel 'campus.local' with methods 'read' / 'save' / 'photo' /
//     'share' and their exact native behaviour (see android MainActivity.java):
//     'read' returns SharedPreferences("forum")["feed"] or "{}", 'save' stores
//     the JSON string, 'photo' returns a copied file path (<=12 MB) or null.
//   * Every Chinese string below is copied from the snapshot.
// Inferred: field sets, JSON keys (chosen among keys present in the snapshot:
// id, board, group, parent, body, image, time, at, likes, views, replies,
// reposts, saved, mine, hidden, members, groups), which seed text belongs to
// which author/board/time, and all layout.

part of 'main.dart';

const Color _muted = Color(0xFF71767B);
const Color _line = Color(0xFF2F3336);

class Post {
  Post({
    required this.id,
    required this.author,
    required this.body,
    this.board = Forum.publicBoard,
    this.group,
    this.parent,
    this.image,
    this.time,
    int? at,
    this.likes = 0,
    this.views = 0,
    this.reposts = 0,
    this.liked = false,
    this.repost = false,
    this.saved = false,
    this.mine = false,
  }) : at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  final String author;
  final String body;
  final String board;

  /// StudyGroup id when posted inside a group.
  final String? group;

  /// Id of the post this one replies to.
  final String? parent;
  final String? image;

  /// Fixed label for seed posts ('12分钟' …); null for posts made on device.
  final String? time;
  final int at;
  int likes;
  int views;
  int reposts;
  bool liked;
  bool repost;
  bool saved;
  final bool mine;

  String get timeLabel {
    if (time != null) return time!;
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes}分钟';
    if (d.inHours < 24) return '${d.inHours}小时';
    final t = DateTime.fromMillisecondsSinceEpoch(at);
    return '${t.month}月${t.day}日';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'body': body,
        'board': board,
        'group': group,
        'parent': parent,
        'image': image,
        'at': at,
      };

  factory Post.fromJson(Map<String, dynamic> j) => Post(
        id: j['id'] as String,
        author: Forum.me,
        body: j['body'] as String? ?? '',
        board: j['board'] as String? ?? Forum.publicBoard,
        group: j['group'] as String?,
        parent: j['parent'] as String?,
        image: j['image'] as String?,
        at: (j['at'] as num?)?.toInt(),
        mine: true,
      );
}

class StudyGroup {
  StudyGroup({
    required this.id,
    required this.name,
    this.intro = '',
    required this.members,
    this.owner = Forum.me,
  });

  final String id;
  String name;
  String intro;
  final List<String> members;
  final String owner;

  bool get mine => owner == Forum.me;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'body': intro, 'members': members};

  /// Named constructor present in the snapshot as `StudyGroup.read`.
  factory StudyGroup.read(Map<String, dynamic> j) => StudyGroup(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        intro: j['body'] as String? ?? '',
        members: [for (final m in (j['members'] as List? ?? const [])) '$m'],
      );
}

/// App-wide store. Everything is local; nothing leaves the device.
class Forum extends ChangeNotifier {
  Forum._();

  static final Forum instance = Forum._();

  static const MethodChannel _channel = MethodChannel('campus.local');

  static const String me = '附中同学';
  static const String handle = '@rdfzer';
  static const String publicBoard = '全校';

  /// Board list. '全校' is exact as publicBoard; the other three are snapshot
  /// strings whose use as boards is inferred.
  List<String> get boards => const [publicBoard, '本班级', '社团', '校园'];

  final List<Post> posts = [];
  final List<StudyGroup> groups = [];
  final Set<String> following = {};
  final Set<String> hidden = {};
  bool loaded = false;

  // ---------------------------------------------------------------- seed data
  static List<Post> _seed() => [
        Post(id: 's1', author: '晚风与星轨', time: '12分钟', likes: 36, views: 412, reposts: 3,
            body: '晚自习前的十分钟，操场上空的月亮特别亮。有人想组个观星小队吗？'),
        Post(id: 's1r1', author: '光影社', parent: 's1', time: '8分钟', likes: 5, views: 61,
            body: '算我一个，我带三脚架。'),
        Post(id: 's2', author: '课间电台', time: '28分钟', likes: 58, views: 903, reposts: 9,
            board: '校园',
            body: '征集下课铃之后的声音。篮球落地、风吹过树叶、走廊里的一句「等我一下」……'),
        Post(id: 's3', author: '光影社', time: '35分钟', likes: 120, views: 1650, reposts: 14,
            board: '社团', image: 'assets/campus.jpg',
            body: '把熟悉的校园画进一张明信片。\n你最想把附中的哪个角落寄给未来的自己？'),
        Post(id: 's3r1', author: '翻页的人', parent: 's3', time: '15分钟', likes: 12, views: 140,
            body: '图书馆靠窗的那一排座位！'),
        Post(id: 's3r2', author: '球场边见', parent: 's3', time: '10分钟', likes: 9, views: 98,
            body: '操场看台。每年运动会都能在那里拍到好朋友。'),
        Post(id: 's4', author: '光影社', time: '42分钟', likes: 44, views: 520, board: '本班级',
            body: '这周班赛的照片我整理好了，想一起做纪念册的同学在这里集合吧。'),
        Post(id: 's5', author: '球场边见', time: '1小时', likes: 27, views: 388, board: '社团',
            body: '放学后三人篮球，差一位队友。新手也欢迎，打完一起吃饭！'),
        Post(id: 's6', author: '翻页的人', time: '2小时', likes: 73, views: 760, board: '本班级',
            body: '想在班里办一次旧书交换，扉页里夹一张给下一位读者的便签。大家最近在看什么书？'),
        Post(id: 's7', author: '翻页的人', time: '5分钟', likes: 18, views: 205, board: '本班级',
            body: '明天下午班级读书分享会，大家记得带上想推荐的那本书。'),
      ];

  /// Sample members for local groups ('本机体验版使用示例成员，不会发送邀请。').
  static const List<String> sampleMembers = ['课间电台', '光影社', '晚风与星轨', '翻页的人', '球场边见'];

  // -------------------------------------------------------------- persistence
  Future<void> read() async {
    posts
      ..clear()
      ..addAll(_seed());
    groups.clear();
    try {
      final raw = await _channel.invokeMethod<String>('read') ?? '{}';
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final p in (j['mine'] as List? ?? const [])) {
        posts.add(Post.fromJson((p as Map).cast<String, dynamic>()));
      }
      for (final g in (j['groups'] as List? ?? const [])) {
        groups.add(StudyGroup.read((g as Map).cast<String, dynamic>()));
      }
      final likes = {...(j['likes'] as List? ?? const []).map((e) => '$e')};
      final saved = {...(j['saved'] as List? ?? const []).map((e) => '$e')};
      final reposts = {...(j['reposts'] as List? ?? const []).map((e) => '$e')};
      hidden
        ..clear()
        ..addAll((j['hidden'] as List? ?? const []).map((e) => '$e'));
      following
        ..clear()
        ..addAll((j['following'] as List? ?? const []).map((e) => '$e'));
      for (final p in posts) {
        if (likes.contains(p.id)) {
          p.liked = true;
          p.likes++;
        }
        if (reposts.contains(p.id)) {
          p.repost = true;
          p.reposts++;
        }
        p.saved = saved.contains(p.id);
      }
      posts.removeWhere((p) => hidden.contains(p.id));
    } catch (_) {
      // Corrupt or missing data: start from the samples.
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> save() async {
    final data = {
      'mine': [for (final p in posts.where((p) => p.mine)) p.toJson()],
      'groups': [for (final g in groups) g.toJson()],
      'likes': [for (final p in posts.where((p) => p.liked)) p.id],
      'saved': [for (final p in posts.where((p) => p.saved)) p.id],
      'reposts': [for (final p in posts.where((p) => p.repost)) p.id],
      'hidden': hidden.toList(),
      'following': following.toList(),
    };
    notifyListeners();
    try {
      await _channel.invokeMethod('save', jsonEncode(data));
    } catch (_) {}
  }

  /// Opens the system picker. Returns a local path, or null when cancelled.
  /// Throws a [PlatformException] whose message is shown to the user
  /// ('请选择小于 12 MB 的图片' / '未找到图片选择器' come from the native side).
  Future<String?> photo() => _channel.invokeMethod<String>('photo');

  Future<void> share(Post p) async {
    try {
      await _channel.invokeMethod('share', '${p.author} · 人大附中论坛\n${p.body}');
    } catch (_) {}
  }

  // ------------------------------------------------------------------ queries
  List<Post> get feed =>
      posts.where((p) => p.parent == null && p.group == null).toList()
        ..sort((a, b) => _order(a).compareTo(_order(b)));

  /// Seed posts keep their authored order; device posts go on top, newest first.
  int _order(Post p) => p.mine ? -p.at : posts.indexOf(p);

  List<Post> board(String name) => feed.where((p) => p.board == name).toList();

  List<Post> inGroup(StudyGroup g) =>
      posts.where((p) => p.group == g.id && p.parent == null).toList().reversed.toList();

  List<Post> replies(Post p) => posts.where((r) => r.parent == p.id).toList();

  List<Post> get followingFeed => feed.where((p) => following.contains(p.author)).toList();

  List<Post> get savedPosts => posts.where((p) => p.saved).toList();

  List<Post> get minePosts => posts.where((p) => p.mine || p.repost).toList();

  List<Post> search(String q) {
    final s = q.trim();
    if (s.isEmpty) return const [];
    return posts
        .where((p) =>
            p.body.contains(s) ||
            p.author.contains(s) ||
            p.board.contains(s) ||
            groups.any((g) => g.id == p.group && g.name.contains(s)))
        .toList();
  }

  // ------------------------------------------------------------------ actions
  void add(Post p) {
    posts.add(p);
    save();
  }

  void like(Post p) {
    p.liked = !p.liked;
    p.likes += p.liked ? 1 : -1;
    save();
  }

  bool toggleRepost(Post p) {
    p.repost = !p.repost;
    p.reposts += p.repost ? 1 : -1;
    save();
    return p.repost;
  }

  bool toggleSaved(Post p) {
    p.saved = !p.saved;
    save();
    return p.saved;
  }

  void delete(Post p) {
    posts.removeWhere((x) => x.id == p.id || x.parent == p.id);
    if (!p.mine) hidden.add(p.id);
    save();
  }

  bool toggleFollow(String name) {
    final now = !following.contains(name);
    now ? following.add(name) : following.remove(name);
    save();
    return now;
  }

  /// Returns an error string, or null when the name is acceptable.
  String? invalidName(String name, {StudyGroup? editing}) {
    final n = name.trim();
    if (n.isEmpty) return '请输入群组名称';
    if (n.characters.length > 16) return '群名最多 16 个字';
    if (groups.any((g) => g.name == n && g != editing)) return '这个名称已被使用';
    return null;
  }

  StudyGroup createGroup(String name, String intro) {
    final g = StudyGroup(
      id: 'g${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      intro: intro.trim(),
      members: [me, ...sampleMembers],
    );
    groups.add(g);
    save();
    return g;
  }

  void saveGroup(StudyGroup g, String name, String intro) {
    g
      ..name = name.trim()
      ..intro = intro.trim();
    save();
  }

  void deleteGroup(StudyGroup g) {
    groups.remove(g);
    posts.removeWhere((p) => p.group == g.id);
    save();
  }
}

/// Short snackbar used for '已复制', '已收藏', '已转发到个人主页' etc.
void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 1400),
    ));
}

Future<bool> _confirmDelete(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('确认删除？'),
      content: const Text('删除后无法恢复。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('删除', style: TextStyle(color: Colors.redAccent)),
        ),
      ],
    ),
  );
  return ok ?? false;
}

Tweet _asTweet(Post p, Forum f) => Tweet(
      id: p.id,
      userImage: p.author,
      userName: p.author,
      userHandle: p.author == Forum.me ? Forum.handle : '',
      userId: p.author,
      tweetText: p.body,
      image: p.image,
      time: p.timeLabel,
      board: p.board,
      likesCount: p.likes,
      viewsCount: p.views,
      retweetsCount: p.reposts,
      commentsCount: f.replies(p).length,
      isUserLiked: p.liked,
      isUserRetweeted: p.repost,
      isUserCommented: f.replies(p).any((r) => r.mine),
      isUserSaved: p.saved,
    );

/// One post in a list.
class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post, this.showThread = true});

  final Post post;
  final bool showThread;

  Future<void> _reply(BuildContext context) async {
    final created = await Navigator.of(context).push<Post>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => Composer(replyTo: post, board: post.board, group: post.group),
    ));
    if (created != null && context.mounted) toast(context, '已回复');
  }

  void _options(BuildContext context) {
    final f = Forum.instance;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('帖子选项', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('复制文字'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: post.body));
                Navigator.pop(c);
                toast(context, '已复制');
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('分享'),
              onTap: () {
                Navigator.pop(c);
                f.share(post);
              },
            ),
            if (post.author != Forum.me)
              ListTile(
                leading: Icon(f.following.contains(post.author)
                    ? Icons.person_remove_outlined
                    : Icons.person_add_alt),
                title: Text(f.following.contains(post.author) ? '取消关注' : '关注'),
                onTap: () {
                  Navigator.pop(c);
                  final now = f.toggleFollow(post.author);
                  toast(context, now ? '已关注' : '取消关注');
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('删除这条内容', style: TextStyle(color: Colors.redAccent)),
              onTap: () async {
                Navigator.pop(c);
                if (await _confirmDelete(context)) f.delete(post);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    final t = _asTweet(post, f);
    return InkWell(
      key: const ValueKey('tweet_container_key'),
      onTap: showThread
          ? () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => ThreadPage(post: post)))
          : null,
      onLongPress: () => _options(context),
      child: Container(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line, width: 0.5))),
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (post.repost)
              const Padding(
                padding: EdgeInsets.only(left: 28, bottom: 4),
                child: Row(children: [
                  Icon(Icons.repeat, size: 14, color: _muted),
                  SizedBox(width: 6),
                  Text('你已转发', style: TextStyle(color: _muted, fontSize: 13)),
                ]),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(name: t.userName),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: Text(t.userName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        if (t.userHandle.isNotEmpty)
                          Text(' ${t.userHandle}', style: const TextStyle(color: _muted)),
                        Text(' · ${t.time}', style: const TextStyle(color: _muted)),
                        const Spacer(),
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _options(context),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.more_horiz, size: 18, color: _muted),
                          ),
                        ),
                      ]),
                      if (post.board != Forum.publicBoard || post.group != null)
                        Text(
                          '来自 ${post.group != null ? (f.groups.where((g) => g.id == post.group).map((g) => g.name).firstOrNull ?? '') : post.board}',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      const SizedBox(height: 2),
                      Text(t.tweetText, style: const TextStyle(fontSize: 15, height: 1.35)),
                      if (t.image != null) ...[
                        const SizedBox(height: 8),
                        photoView(t.image!),
                      ],
                      TweetInteractions(
                        tweet: t,
                        onReply: () => _reply(context),
                        onRepost: () {
                          final now = f.toggleRepost(post);
                          toast(context, now ? '已转发到个人主页' : '已取消转发');
                        },
                        onLike: () => f.like(post),
                        onSave: () {
                          final now = f.toggleSaved(post);
                          toast(context, now ? '已收藏' : '已移出收藏');
                        },
                        onShare: () => f.share(post),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// List of posts with the two empty-state texts from the snapshot.
Widget postList(List<Post> list, {String empty = '还没有帖子，点右下角的加号写一条吧。', ScrollController? controller}) {
  if (list.isEmpty) {
    return ListView(
      controller: controller,
      children: [
        Padding(
          padding: const EdgeInsets.all(40),
          child: Text(empty, textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
        ),
      ],
    );
  }
  return ListView.builder(
    controller: controller,
    itemCount: list.length + 1,
    itemBuilder: (c, i) => i < list.length
        ? PostTile(post: list[i])
        : const Padding(
            padding: EdgeInsets.all(24),
            child: Text('本机体验版 · 帖子和转发仅自己可见',
                textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 12)),
          ),
  );
}

/// One board ('全校', '本班级', …).
class BoardPage extends StatelessWidget {
  const BoardPage({super.key, required this.board});

  final String board;

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return Scaffold(
      appBar: AppBar(title: Text(board)),
      body: ListenableBuilder(
        listenable: f,
        builder: (c, _) => postList(f.board(board)),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: '发帖',
        shape: const CircleBorder(),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => Composer(board: board),
        )),
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// A post with its replies.
class ThreadPage extends StatelessWidget {
  const ThreadPage({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('帖子')),
      body: ListenableBuilder(
        listenable: f,
        builder: (c, _) {
          if (!f.posts.contains(post)) {
            return const SizedBox.shrink();
          }
          final rs = f.replies(post);
          return ListView(
            children: [
              PostTile(post: post, showThread: false),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text('${post.views} 次浏览 · 本机示例',
                    style: const TextStyle(color: _muted, fontSize: 13)),
              ),
              const Divider(height: 0.5, color: _line),
              for (final r in rs) PostTile(post: r),
              ListTile(
                leading: Avatar(name: Forum.me, radius: 16),
                title: const Text('发布你的回复', style: TextStyle(color: _muted)),
                onTap: () async {
                  final created = await Navigator.of(context).push<Post>(MaterialPageRoute(
                    fullscreenDialog: true,
                    builder: (_) => Composer(replyTo: post, board: post.board, group: post.group),
                  ));
                  if (created != null && context.mounted) toast(context, '已回复');
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
