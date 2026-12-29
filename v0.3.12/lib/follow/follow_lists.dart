// X 风格「正在关注 / 关注者」列表 + 用户卡片 + 关注按钮。
// 自包含：只依赖 Flutter SDK；数据通过 FollowUser 视图模型 + 回调传入，
// 由总装把 ForumStore / UserProfile 映射进来（见 README）。
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XColors, kXFont, kXFontFallback;

/// 本文件用到的颜色（X 深色主题实测值的近似；总装可替换为 XColors）。
class FollowColors {
  static const bg = XColors.background;
  static const text = XColors.primaryText;
  static const secondary = XColors.secondaryText;
  static const divider = XColors.divider;
  static const blue = XColors.blue;
  static const pillWhite = Color(0xFFEFF3F4);
  static const unfollowRed = XColors.danger;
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
    this.followersAvailable = true,
    this.onDiscover,
  });

  final String ownerName;
  final String ownerHandle;
  final List<FollowUser> followers;
  final List<FollowUser> following;
  final bool followersAvailable;
  final VoidCallback? onDiscover;

  /// The owner writes the desired relationship for this exact stable ID.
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
    final scaler = MediaQuery.textScalerOf(context);
    final toolbarHeight = ((scaler.scale(17) + scaler.scale(13)) * 1.4 + 8)
        .clamp(56.0, double.infinity)
        .toDouble();
    final tabsHeight = (scaler.scale(15) * 1.4 + 16)
        .clamp(49.0, double.infinity)
        .toDouble();
    return Scaffold(
      backgroundColor: CampusPalette.of(context).canvas,
      appBar: AppBar(
        toolbarHeight: toolbarHeight,
        backgroundColor: CampusPalette.of(context).background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: BackButton(color: CampusPalette.of(context).primaryText),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.ownerName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).identityText,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '@${widget.ownerHandle}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).identityText,
                fontSize: 13,
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(tabsHeight),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: CampusPalette.of(context).divider,
                  width: 0.5,
                ),
              ),
            ),
            child: TabBar(
              controller: _tabs,
              tabAlignment: TabAlignment.fill,
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              labelColor: CampusPalette.of(context).primaryText,
              unselectedLabelColor: CampusPalette.of(context).secondaryText,
              labelStyle: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelStyle: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.label,
              indicator: UnderlineTabIndicator(
                borderSide: BorderSide(
                  color: CampusPalette.of(context).blue,
                  width: 4,
                ),
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
              tabs: [
                Tab(text: '关注者', height: tabsHeight),
                Tab(text: '正在关注', height: tabsHeight),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _FollowList(
            users: widget.followersAvailable ? widget.followers : const [],
            emptyTitle: widget.followersAvailable ? '还没有关注者' : '关注者尚未同步',
            emptyBody: widget.followersAvailable
                ? '有人关注你后，会显示在这里。'
                : '当前未连接关注者服务，无法获取他人的关注关系。',
            onToggleFollow: widget.onToggleFollow,
            onOpenProfile: widget.onOpenProfile,
          ),
          _FollowList(
            users: widget.following,
            emptyTitle: '还没有关注任何人',
            // 原版字符串（ui_strings_cn.txt 000283df）
            emptyBody: '关注同学后，可以在这里看他们的公开动态。',
            onDiscover: widget.onDiscover,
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
    this.onDiscover,
  });

  final List<FollowUser> users;
  final VoidCallback? onDiscover;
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
          Text(
            emptyTitle,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).primaryText,
              fontSize: 31,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            emptyBody,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).secondaryText,
              fontSize: 15,
              height: 1.35,
            ),
          ),
          if (onDiscover != null) ...[
            const SizedBox(height: CampusSpacing.related),
            Align(
              alignment: Alignment.centerLeft,
              child: FollowDiscoverButton(onPressed: onDiscover!),
            ),
          ],
        ],
      );
    }
    final indices = <String, int>{
      for (var i = 0; i < users.length; i++) users[i].id: i,
    };
    return ListView.builder(
      itemCount: users.length,
      findChildIndexCallback: (key) =>
          key is ValueKey<String> ? indices[key.value] : null,
      itemBuilder: (context, i) => UserCard(
        key: ValueKey(users[i].id),
        user: users[i],
        onToggleFollow: () => onToggleFollow(users[i]),
        onTap: onOpenProfile == null ? null : () => onOpenProfile!(users[i]),
      ),
    );
  }
}

/// A real route to discovery, shared by both empty Following states.
class FollowDiscoverButton extends StatelessWidget {
  const FollowDiscoverButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ShellContact(
    radius: 20,
    child: TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.search, size: 20),
      label: const Text('查找同学'),
      style: TextButton.styleFrom(
        minimumSize: const Size.square(CampusSpacing.minTouch),
        foregroundColor: CampusPalette.of(context).primaryText,
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
    ),
  );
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

  TextStyle _nameStyle(BuildContext context) => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: CampusPalette.of(context).identityText,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );

  TextStyle _handleStyle(BuildContext context) => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: CampusPalette.of(context).identityText,
    fontSize: 15,
  );

  TextStyle _mutualStyle(BuildContext context) => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: CampusPalette.of(context).secondaryText,
    fontSize: 11,
  );

  double _actualWidth(BuildContext context, String value, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  bool _stackIdentity(BuildContext context, double width) {
    final actionWidth = user.isSelf ? 0.0 : _followButtonWidth(context) + 8;
    final role = CampusIdentityScope.roleOf(context, user.id);
    // Only actual trusted badge state contributes space. Do not infer role
    // or change the existing badge's authority from the displayed name.
    final badgeWidth = role != null && role.name != 'student' ? 20.0 : 0.0;
    final nameWidth =
        _actualWidth(context, user.name, _nameStyle(context)) + badgeWidth;
    final handleWidth =
        _actualWidth(context, '@${user.handle}', _handleStyle(context)) +
        (user.followsYou
            ? _actualWidth(context, '关注了你', _mutualStyle(context)) + 12
            : 0);
    return nameWidth > width - actionWidth - 1 ||
        handleWidth > width - actionWidth - 1;
  }

  Widget _mutual(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: CampusPalette.of(context).raisedSurface,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text('关注了你', style: _mutualStyle(context)),
  );

  Widget _identity(BuildContext context, bool wrap) {
    final handle = Text(
      '@${user.handle}',
      maxLines: wrap ? null : 1,
      overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
      style: _handleStyle(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                user.name,
                maxLines: wrap ? null : 1,
                overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
                style: _nameStyle(context),
              ),
            ),
            CampusIdentityBadge(authorId: user.id),
          ],
        ),
        const SizedBox(height: 1),
        if (wrap)
          Wrap(
            spacing: 4,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [handle, if (user.followsYou) _mutual(context)],
          )
        else
          Row(
            children: [
              Flexible(child: handle),
              if (user.followsYou) ...[
                const SizedBox(width: 4),
                _mutual(context),
              ],
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: CampusSpacing.inset,
          vertical: CampusSpacing.related,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FollowAvatar(user: user, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final wrap = _stackIdentity(context, box.maxWidth);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A single Flex retains the same actual FollowButton
                      // when the available width or system text size changes.
                      // A wide row stays exactly inline; only the measured
                      // space shortage moves the action to a new reading row.
                      Flex(
                        direction: wrap ? Axis.vertical : Axis.horizontal,
                        crossAxisAlignment: wrap
                            ? CrossAxisAlignment.stretch
                            : CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            flex: wrap ? 0 : 1,
                            fit: wrap ? FlexFit.loose : FlexFit.tight,
                            child: _identity(context, wrap),
                          ),
                          if (!user.isSelf) ...[
                            SizedBox(width: wrap ? 0 : 8, height: wrap ? 4 : 0),
                            Align(
                              alignment: Alignment.centerRight,
                              widthFactor: wrap ? null : 1,
                              child: FollowButton(
                                following: user.isFollowing,
                                followsYou: user.followsYou,
                                handleForDialog: user.handle,
                                onPressed: onToggleFollow,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (user.bio.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          user.bio,
                          style: TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: CampusPalette.of(context).primaryText,
                            fontSize: 15,
                            height: 1.33,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _followButtonWidth(BuildContext context) =>
    (MediaQuery.textScalerOf(context).scale(14) * 4 + 26)
        .ceilToDouble()
        .clamp(90.0, 154.0)
        .toDouble();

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
      decoration: BoxDecoration(
        color: CampusPalette.of(context).field,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: user.avatarGlyph != null
          ? Icon(
              user.avatarGlyph,
              color: CampusPalette.of(context).primaryText,
              size: size * 0.55,
            )
          : Text(
              user.name.isEmpty ? '?' : user.name.characters.first,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

/// The confirmed relationship determines both text and appearance.
/// Contact feedback uses the same finite, local shell spring as other actions.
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
  bool _confirming = false;

  Future<void> _tap() async {
    if (_confirming) return;
    if (widget.following && widget.confirmUnfollow) {
      _confirming = true;
      try {
        final ok = await showUnfollowDialog(context, widget.handleForDialog);
        // A route change, list deletion or remote state change invalidates
        // that dialog. It must not act on a reused list row or re-follow.
        if (!mounted || ok != true || !widget.following) return;
      } finally {
        _confirming = false;
      }
    }
    if (mounted) widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.following;
    final label = f ? '正在关注' : (widget.followsYou ? '回关' : '关注');
    final p = CampusPalette.of(context);
    // Reserve a rounded, stable width for either real label. Font shaping
    // may exceed four nominal CJK advances by a fractional pixel; keep a
    // two-dp margin so a state change cannot reflow even at 200% text size.
    final width = _followButtonWidth(context);
    return Semantics(
      toggled: f,
      child: SizedBox(
        width: width,
        child: ShellContact(
          radius: 24,
          child: TextButton(
            onPressed: _tap,
            style: TextButton.styleFrom(
              minimumSize: Size(width, CampusSpacing.minTouch),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              backgroundColor: f ? Colors.transparent : p.primaryText,
              foregroundColor: f ? p.primaryText : p.background,
              shape: StadiumBorder(
                side: f ? BorderSide(color: p.strongBorder) : BorderSide.none,
              ),
              textStyle: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            // A reduced-motion user gets exactly the current label in the
            // same frame, not an outgoing switcher subtree of duration zero.
            child: MediaQuery.disableAnimationsOf(context)
                ? Text(label)
                : ShellStateLabel(value: label, style: const TextStyle()),
          ),
        ),
      ),
    );
  }
}

/// X 风格的取消关注确认框（黑底圆角、两颗胶囊按钮）。
Future<bool?> showUnfollowDialog(BuildContext context, String? handle) {
  return showDialog<bool>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    barrierColor: const Color(0x665B7083),
    builder: (ctx) => Dialog(
      backgroundColor: CampusPalette.of(ctx).background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              handle == null
                  ? const TextSpan(text: '取消关注？')
                  : TextSpan(
                      children: [
                        const TextSpan(text: '取消关注 '),
                        TextSpan(
                          text: '@$handle',
                          style: TextStyle(
                            color: CampusPalette.of(ctx).identityText,
                          ),
                        ),
                        const TextSpan(text: '？'),
                      ],
                    ),
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(ctx).primaryText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '取消后，他们的帖子不会再出现在你的「正在关注」时间线里。你仍然可以查看他们的主页。',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(ctx).secondaryText,
                fontSize: 15,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 24),
            _pill(
              '取消关注',
              CampusPalette.of(ctx).primaryText,
              CampusPalette.of(ctx).background,
              () => Navigator.pop(ctx, true),
            ),
            const SizedBox(height: 12),
            _pill(
              '取消',
              Colors.transparent,
              CampusPalette.of(ctx).primaryText,
              () => Navigator.pop(ctx, false),
              border: CampusPalette.of(ctx).strongBorder,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _pill(
  String text,
  Color bg,
  Color fg,
  VoidCallback onTap, {
  Color? border,
}) {
  return Material(
    color: bg,
    shape: StadiumBorder(
      side: border == null ? BorderSide.none : BorderSide(color: border),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: CampusSpacing.minTouch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Center(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: fg,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
