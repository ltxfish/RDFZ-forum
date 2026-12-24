// X 风格「正在关注 / 关注者」列表 + 用户卡片 + 关注按钮。
// 自包含：只依赖 Flutter SDK；数据通过 FollowUser 视图模型 + 回调传入，
// 由总装把 ForumStore / UserProfile 映射进来（见 README）。
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// 本文件用到的颜色（X 深色主题实测值的近似；总装可替换为 XColors）。
class FollowColors {
  static const bg = Color(0xFF000000);
  static const text = Color(0xFFE7E9EA);
  static const secondary = Color(0xFF71767B);
  static const divider = Color(0xFF2F3336);
  static const blue = Color(0xFF1D9BF0);
  static const pillWhite = Color(0xFFEFF3F4);
  static const unfollowRed = Color(0xFFF4212E);
}

/// 列表行的视图模型。avatarGlyph 用于原版的单色字形头像（无图时）。
class FollowUser {
  const FollowUser({
    required this.id,
    required this.name,
    required this.handle,
    this.bio = '',
    this.avatar,
    this.avatarGlyph,
    this.verified = false,
    this.isFollowing = false,
    this.followsYou = false,
    this.isSelf = false,
  });

  final String id;
  final String name;

  /// 不带 @ 的账号，例如 'focus'
  final String handle;
  final String bio;
  final ImageProvider? avatar;
  final IconData? avatarGlyph;
  final bool verified;
  final bool isFollowing;
  final bool followsYou;
  final bool isSelf;
}

/// 两个标签：关注者 / 正在关注（X 顺序：在个人主页点“正在关注”时默认落在第 2 个标签）。
enum FollowTab { followers, following }

/// X 风格的关注列表页面（带 AppBar：名字 + @账号，下方两个标签）。
class FollowListsPage extends StatefulWidget {
  const FollowListsPage({
    super.key,
    required this.ownerName,
    required this.ownerHandle,
    required this.followers,
    required this.following,
    required this.onToggleFollow,
    this.onOpenProfile,
    this.initialTab = FollowTab.following,
  });

  final String ownerName;
  final String ownerHandle;
  final List<FollowUser> followers;
  final List<FollowUser> following;

  /// 返回值无要求；总装在里面调用 store.toggleFollow(id) 并 notifyListeners。
  final void Function(FollowUser user) onToggleFollow;
  final void Function(FollowUser user)? onOpenProfile;
  final FollowTab initialTab;

  @override
  State<FollowListsPage> createState() => _FollowListsPageState();
}

class _FollowListsPageState extends State<FollowListsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab == FollowTab.followers ? 0 : 1,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FollowColors.bg,
      appBar: AppBar(
        backgroundColor: FollowColors.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: const BackButton(color: FollowColors.text),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.ownerName,
                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: FollowColors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700)),
            Text('@${widget.ownerHandle}',
                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: FollowColors.secondary, fontSize: 13)),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(49),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: FollowColors.divider, width: 0.5)),
            ),
            child: TabBar(
              controller: _tabs,
              labelColor: FollowColors.text,
              unselectedLabelColor: FollowColors.secondary,
              labelStyle:
                  const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w700),
              unselectedLabelStyle:
                  const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w500),
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.label,
              indicator: const UnderlineTabIndicator(
                borderSide: BorderSide(color: FollowColors.blue, width: 4),
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
              tabs: const [Tab(text: '关注者'), Tab(text: '正在关注')],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _FollowList(
            users: widget.followers,
            emptyTitle: '还没有关注者',
            emptyBody: '有人关注你后，会显示在这里。',
            onToggleFollow: widget.onToggleFollow,
            onOpenProfile: widget.onOpenProfile,
          ),
          _FollowList(
            users: widget.following,
            emptyTitle: '还没有关注任何人',
            // 原版字符串（ui_strings_cn.txt 000283df）
            emptyBody: '关注同学后，可以在这里看他们的公开动态。',
            onToggleFollow: widget.onToggleFollow,
            onOpenProfile: widget.onOpenProfile,
          ),
        ],
      ),
    );
  }
}

class _FollowList extends StatelessWidget {
  const _FollowList({
    required this.users,
    required this.emptyTitle,
    required this.emptyBody,
    required this.onToggleFollow,
    this.onOpenProfile,
  });

  final List<FollowUser> users;
  final String emptyTitle;
  final String emptyBody;
  final void Function(FollowUser) onToggleFollow;
  final void Function(FollowUser)? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    if (users.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
        children: [
          Text(emptyTitle,
              style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: FollowColors.text,
                  fontSize: 31,
                  height: 1.2,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(emptyBody,
              style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: FollowColors.secondary, fontSize: 15, height: 1.35)),
        ],
      );
    }
    return ListView.builder(
      itemCount: users.length,
      itemBuilder: (context, i) => UserCard(
        user: users[i],
        onToggleFollow: () => onToggleFollow(users[i]),
        onTap: onOpenProfile == null ? null : () => onOpenProfile!(users[i]),
      ),
    );
  }
}

/// X 的用户行：头像 40dp、名字粗体+认证标、@账号、“关注了你”标签、简介、右侧关注按钮。
/// 可在搜索结果、群成员列表里复用。
class UserCard extends StatelessWidget {
  const UserCard({
    super.key,
    required this.user,
    required this.onToggleFollow,
    this.onTap,
  });

  final FollowUser user;
  final VoidCallback onToggleFollow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FollowAvatar(user: user, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Flexible(
                                child: Text(user.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                                        color: FollowColors.text,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700)),
                              ),
                              if (user.verified) ...[
                                const SizedBox(width: 2),
                                const Icon(Icons.verified,
                                    size: 17, color: FollowColors.blue),
                              ],
                            ]),
                            const SizedBox(height: 1),
                            Row(children: [
                              Flexible(
                                child: Text('@${user.handle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                                        color: FollowColors.secondary,
                                        fontSize: 15)),
                              ),
                              if (user.followsYou) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF202327),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('关注了你',
                                      style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                                          color: FollowColors.secondary,
                                          fontSize: 11)),
                                ),
                              ],
                            ]),
                          ],
                        ),
                      ),
                      if (!user.isSelf) ...[
                        const SizedBox(width: 8),
                        FollowButton(
                          following: user.isFollowing,
                          followsYou: user.followsYou,
                          handleForDialog: user.handle,
                          onPressed: onToggleFollow,
                        ),
                      ],
                    ],
                  ),
                  if (user.bio.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(user.bio,
                        style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                            color: FollowColors.text,
                            fontSize: 15,
                            height: 1.33)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 头像：有图片按原色显示；否则原版的单色字形圆头像。
class FollowAvatar extends StatelessWidget {
  const FollowAvatar({super.key, required this.user, this.size = 40});
  final FollowUser user;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (user.avatar != null) {
      return CircleAvatar(radius: size / 2, backgroundImage: user.avatar);
    }
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
          color: Color(0xFF16181C), shape: BoxShape.circle),
      alignment: Alignment.center,
      child: user.avatarGlyph != null
          ? Icon(user.avatarGlyph, color: FollowColors.text, size: size * 0.55)
          : Text(user.name.isEmpty ? '?' : user.name.characters.first,
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: FollowColors.text,
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w700)),
    );
  }
}

/// X 的关注按钮：
/// - 未关注：白色实心胶囊「关注」（对方关注了你时显示「回关」）
/// - 已关注：描边胶囊「正在关注」；按下（或悬停）时变红描边「取消关注」
/// 点“正在关注”会先弹确认（与 X 一致）。
class FollowButton extends StatefulWidget {
  const FollowButton({
    super.key,
    required this.following,
    required this.onPressed,
    this.followsYou = false,
    this.confirmUnfollow = true,
    this.handleForDialog,
  });

  final bool following;
  final bool followsYou;
  final bool confirmUnfollow;
  final String? handleForDialog;
  final VoidCallback onPressed;

  @override
  State<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<FollowButton> {
  bool _pressed = false;

  Future<void> _tap() async {
    if (widget.following && widget.confirmUnfollow) {
      final ok = await showUnfollowDialog(context, widget.handleForDialog);
      if (ok != true) return;
    }
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.following;
    final red = f && _pressed;
    final label = f
        ? (red ? '取消关注' : '正在关注')
        : (widget.followsYou ? '回关' : '关注');
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: _tap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 32,
        constraints: const BoxConstraints(minWidth: 76),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: f
              ? (red ? const Color(0x1AF4212E) : Colors.transparent)
              : FollowColors.pillWhite,
          borderRadius: BorderRadius.circular(16),
          border: f
              ? Border.all(
                  color: red
                      ? const Color(0xFF67070F)
                      : const Color(0xFF536471))
              : null,
        ),
        child: Text(label,
            style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
              color: f
                  ? (red ? FollowColors.unfollowRed : FollowColors.text)
                  : Colors.black,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            )),
      ),
    );
  }
}

/// X 风格的取消关注确认框（黑底圆角、两颗胶囊按钮）。
Future<bool?> showUnfollowDialog(BuildContext context, String? handle) {
  return showDialog<bool>(
    context: context,
    barrierColor: const Color(0x665B7083),
    builder: (ctx) => Dialog(
      backgroundColor: FollowColors.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(handle == null ? '取消关注？' : '取消关注 @$handle？',
                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: FollowColors.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('取消后，他们的帖子不会再出现在你的「正在关注」时间线里。你仍然可以查看他们的主页。',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: FollowColors.secondary, fontSize: 15, height: 1.35)),
            const SizedBox(height: 24),
            _pill('取消关注', FollowColors.pillWhite, Colors.black,
                () => Navigator.pop(ctx, true)),
            const SizedBox(height: 12),
            _pill('取消', Colors.transparent, FollowColors.text,
                () => Navigator.pop(ctx, false),
                border: const Color(0xFF536471)),
          ],
        ),
      ),
    ),
  );
}

Widget _pill(String text, Color bg, Color fg, VoidCallback onTap,
    {Color? border}) {
  return Material(
    color: bg,
    shape: StadiumBorder(
        side: border == null ? BorderSide.none : BorderSide(color: border)),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Center(
          child: Text(text,
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: fg, fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      ),
    ),
  );
}
