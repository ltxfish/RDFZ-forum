import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/profile/profile_image.dart';
// X (Twitter) Android style profile page for 人大附中论坛.
//
// Collapsing header like X:
//  * banner (campus.jpg, full colour) runs under the translucent status bar;
//    its height is width/3 (X uses a 3:1 banner).
//  * round back / search / more buttons float on the banner (black 50%).
//  * the 80dp avatar (4dp theme ring) overlaps a real banner bottom by half,
//    inside positive sliver extent. It shrinks continuously as the available
//    header space contracts, never showing only a cut-off fragment.
//  * the complete edit/follow controls keep the real minimum touch size
//    until they leave the actual available header space.
//  * after the name scrolls under the toolbar the banner blurs + darkens and
//    the toolbar title (name + 'N 帖子') slides up into view.
//  * pinned tabs and their content share one interruptible timeline.
// Scroll notifications bubble up untouched so the shell can hide the bottom
// bar / move the FAB exactly like on the home feed.
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/media/bounded_image.dart';

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'dart:math' as math;

import 'sp_common.dart';
import 'sp_post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, XSelectionStroke, kXFont, kXFontFallback;

class XProfilePage extends StatefulWidget {
  final Listenable? reselect;
  const XProfilePage({
    this.reselect,
    super.key,
    this.name = '附中同学',
    this.userId,
    this.handle = 'rdfzer',
    this.bio = '',
    this.joined, // e.g. '2026年12月' → shows '2026年12月 加入'
    this.following = 0,
    this.followers = 0,
    this.followingAvailable = true,
    this.followersAvailable = true,
    this.verified = false,
    this.isMe = true,
    this.isFollowing = false,
    this.canFollow = true,
    this.avatarGlyph = Icons.person,
    this.avatarLabel,
    this.avatarFile,
    this.bannerAsset,
    this.bannerFile,
    this.posts = const [],
    this.replies = const [],
    this.likes = const [],
    this.tabBuilder,
    this.postBuilder,
    this.onBack,
    this.onSearch,
    this.onMore,
    this.onEditProfile,
    this.onFollowToggle,
    this.onMessageTap,
    this.onFollowingTap,
    this.onFollowersTap,
    this.onPostTap,
    this.initialTab = 0,
  });

  final String name, handle, bio;
  final String? userId;
  final String? joined;
  final int following, followers;
  final bool followingAvailable, followersAvailable;
  final bool verified, isMe, isFollowing, canFollow;
  final IconData avatarGlyph;
  final String? avatarLabel, avatarFile;
  final String? bannerAsset, bannerFile;

  /// Data for the default tab contents (帖子 / 回复 / 喜欢; 媒体 = posts with images).
  final List<SpPost> posts, replies, likes;

  /// Optional full override of a tab's rows (index 0..3). Return null to use default.
  final List<Widget>? Function(BuildContext context, int tab)? tabBuilder;

  /// Builds one post row; pass the shared home PostTile here.
  final Widget Function(BuildContext context, SpPost post)? postBuilder;

  /// Back button shows when [onBack] is set or the route can pop.
  final VoidCallback? onBack,
      onSearch,
      onMore,
      onEditProfile,
      onFollowToggle,
      onMessageTap,
      onFollowingTap,
      onFollowersTap;
  final ValueChanged<SpPost>? onPostTap;
  final int initialTab;

  @override
  State<XProfilePage> createState() => _XProfilePageState();
}

class _XProfilePageState extends State<XProfilePage>
    with TickerProviderStateMixin {
  late final _arrival = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 420),
  );
  String? _arriving;
  final _scroll = ScrollController();
  late int _tab = widget.initialTab < 0
      ? 0
      : (widget.initialTab > 3 ? 3 : widget.initialTab);

  // Only the pinned strip and the selected sliver subscribe to tab changes.
  // The header, avatar, toolbar and profile details remain mounted untouched.
  late final _selection = ValueNotifier<int>(_tab);
  late final _clock = AnimationController(vsync: this, value: 1);
  late _ProfileTurn _turn = _ProfileTurn(_clock, _tab.toDouble(), _tab, 0);
  int? _emptyTab;
  bool _quick = false;
  final GlobalKey _infoKey = GlobalKey();
  final Map<int, double> _tabOffsets = {};
  double _bannerRange = 0;
  bool _reduce = false, _restoring = false;
  int _restoreSerial = 0;

  @override
  void initState() {
    super.initState();
    if (widget.onBack != null) MotionFrameAudit.mark(NavigationFrame.profile);
    widget.reselect?.addListener(_backToTop);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final style = AppearanceScope.maybeOf(context)?.motion;
    _quick = style == MotionStyle.quick;
    _reduce =
        MediaQuery.disableAnimationsOf(context) || style == MotionStyle.off;
    if (_reduce) {
      _arrival.value = 1;
      _clock.value = 1;
    }
  }

  static const _tabs = ['帖子', '回复', '媒体', '喜欢'];
  static const double _toolbar = XDims.toolbarHeight;
  static const double _avatarD = 80, _ring = 4;
  static const double _avatarS = _avatarD + 2 * _ring; // 88
  static const double _avatarMinScale = 0.62;
  static const double _nameTop = 4; // actual top padding of the identity block

  @override
  void dispose() {
    widget.reselect?.removeListener(_backToTop);
    _arrival.dispose();
    _selection.dispose();
    _clock.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _backToTop() {
    if (!_scroll.hasClients) return;
    if (_reduce) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  static String _idAt(List<SpPost> rows, int i) =>
      rows is ProfileRows ? rows.idAt(i) : rows[i].id;

  static bool _hadPost(List<SpPost> rows, String id) {
    for (var i = 0; i < rows.length; i++) {
      if (_idAt(rows, i) == id) return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(XProfilePage old) {
    super.didUpdateWidget(old);
    if (!_reduce &&
        widget.isMe &&
        old.handle == widget.handle &&
        _tab == 0 &&
        widget.posts.length > old.posts.length &&
        widget.posts.first.authorId == widget.userId &&
        !_hadPost(old.posts, widget.posts.first.id)) {
      _arriving = widget.posts.first.id;
      _arrival.duration = Duration(
        milliseconds:
            AppearanceScope.maybeOf(context)?.motion == MotionStyle.quick
            ? 195
            : 420,
      );
      _arrival.forward(from: 0);
      if (_scroll.hasClients && _scroll.offset > _bannerRange) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab == 0 && _scroll.hasClients) _backToTop();
        });
      }
    }
    if (old.reselect != widget.reselect) {
      old.reselect?.removeListener(_backToTop);
      widget.reselect?.addListener(_backToTop);
    }
  }

  double _offset() => _scroll.hasClients ? _scroll.offset : 0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    final w = mq.size.width;
    final hasBanner = widget.bannerFile != null || widget.bannerAsset != null;
    final textScaler = mq.textScaler;
    // Keep the 48 dp physical controls; at enlarged text, the collapsed
    // two-line title is allocated its real height instead of overflowing.
    final toolbar = math.max(
      _toolbar,
      (textScaler.scale(18) + textScaler.scale(13)) * 1.2 + 6,
    );
    final p = CampusPalette.of(context);
    final bannerH = hasBanner
        ? math.max((w / 3).clamp(110.0, 220.0), toolbar + 8)
        : toolbar;
    final bannerExtent = top + bannerH;
    final actionExtent = math.max(48.0, textScaler.scale(15) * 1.35 + 6);
    // The real avatar and action occupy positive space in the same sliver.
    // A real banner still overlaps half the portrait, but no second avatar
    // or action is painted outside/under the pinned header.
    final reserve = hasBanner
        ? math.max(
            math.max(56.0, actionExtent + 8),
            toolbar + _avatarS + 12 - bannerH,
          )
        : math.max(_avatarS, actionExtent + 24);
    final maxExt = bannerExtent + reserve;
    final minExt = top + toolbar;
    final range = maxExt - minExt;
    final actions = _profileActions();
    _bannerRange = range;
    final canBack =
        widget.onBack != null || (ModalRoute.of(context)?.canPop ?? false);

    double collapse() => (_offset() / range).clamp(0.0, 1.0);
    double titleT() => ((_offset() - range - _nameTop) / 28).clamp(0.0, 1.0);
    double scale() => _reduce ? 1 : 1 - (1 - _avatarMinScale) * collapse();

    // This page is both a HomeShell destination and an independent named
    // route. Its interactive pinned tabs need a real Material in both.
    return Material(
      color: CampusPalette.of(context).canvas,
      // Also used as a pushed route, outside the safe retained Home shell.
      // Only inset its interactive viewport; keep the full paper/background.
      child: SafeArea(
        top: false,
        bottom: false,
        child: CustomScrollView(
          // Keep a small scroll buffer, without laying out several extra
          // full post cards on the first route frame.
          cacheExtent: 24,
          controller: _scroll,
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _BannerDelegate(
                maxExt: maxExt,
                minExt: minExt,
                topPad: top,
                bannerExtent: bannerExtent,
                actionExtent: actionExtent,
                palette: p,
                reduced: _reduce,
                actions: actions.primary,
                listen: _scroll,
                titleT: titleT,
                scale: scale,
                collapse: collapse,
                banner: _banner(),
                hasBanner: hasBanner,
                avatar: _avatar(),
                canBack: canBack,
                onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
                onSearch: widget.onSearch,
                onMore: widget.onMore,
                name: widget.name,
                postCount: widget.posts.length,
              ),
            ),
            SliverToBoxAdapter(
              child: KeyedSubtree(
                key: _infoKey,
                child: _info(actions.secondary),
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: _selection,
              builder: (context, i, _) => SliverPersistentHeader(
                pinned: true,
                delegate: _TabsDelegate(
                  tabs: _tabs,
                  index: i,
                  turn: _turn,
                  onTap: _setTab,
                  palette: p,
                ),
              ),
            ),
            ValueListenableBuilder<int>(
              key: const Key('profile-tab-content'),
              valueListenable: _selection,
              builder: (context, i, _) {
                final sliver = _contentSliver(context, i);
                if (sliver == null) {
                  _emptyTab = i;
                  return SliverToBoxAdapter(
                    child: RepaintBoundary(child: _emptyTransition(i)),
                  );
                }
                _emptyTab = null;
                return _ProfileSlide(
                  turn: _turn,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                  child: SliverFadeTransition(
                    opacity: _turn.ink,
                    sliver: sliver,
                  ),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }

  void _setTab(int i) {
    if (i == _tab) {
      _backToTop();
      return;
    }
    final current = _offset();
    if (!_restoring) _tabOffsets[_tab] = current;
    final info = _infoKey.currentContext?.findRenderObject();
    final anchor =
        _bannerRange +
        (info is RenderBox && info.hasSize ? info.size.height : 0);
    // An unvisited list starts just below the shared profile header; revisits
    // restore that list's actual last position, clamped if its contents changed.
    final target = _tabOffsets[i] ?? math.min(current, anchor);
    _tabOffsets[i] = target;
    final serial = ++_restoreSerial;
    _restoring = true;
    MotionFrameAudit.markNext(NavigationFrame.profileTab);
    _restoreOffset(target);
    // Snapshot the painted indicator, including its current stretch, before
    // resetting the shared clock. No intermediate tab is ever selected.
    final origin = _turn.position;
    final extra = _turn.stretch;
    final old = _tab;
    int? source = _emptyTab == old ? old : null;
    var x = _turn.emptyOffset.value.dx;
    // A second forward tap can arrive before even half the destination
    // is visible. Anchor to the visible page, avoiding an empty frame.
    if (source != null &&
        _turn.outgoingEmpty != null &&
        x.abs() > .5 &&
        i != _turn.outgoingEmpty) {
      source = _turn.outgoingEmpty;
      x -= _turn.direction;
    }
    _turn = _ProfileTurn(
      _clock,
      origin,
      i,
      extra,
      previous: source ?? old,
      outgoingEmpty: source,
      outgoingPosition: x,
    );
    _tab = i;
    _selection.value = i;
    if (_reduce) {
      _clock.value = 1;
    } else {
      final distance = (i - origin).abs().clamp(0.0, 3.0);
      _clock.duration = Duration(
        milliseconds:
            (_quick ? 142 : 204) + (distance * (_quick ? 8 : 14)).round(),
      );
      _clock.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _restoreSerial) return;
      _restoring = false;
      _restoreOffset(target, clamp: true);
    });
  }

  void _restoreOffset(double target, {bool clamp = false}) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!clamp && target > pos.maxScrollExtent) return;
    final next = target.clamp(0.0, pos.maxScrollExtent);
    if ((next - pos.pixels).abs() > .01 || pos.isScrollingNotifier.value) {
      _scroll.jumpTo(next);
    }
  }

  // ------------------------------------------------------------ pieces
  Widget _banner() {
    if (widget.bannerFile != null && widget.bannerFile!.startsWith('/')) {
      return ProfilePhoto(
        path: widget.bannerFile!,
        placeholder: Icons.photo_outlined,
      );
    }
    final source = widget.bannerFile ?? widget.bannerAsset;
    if (source != null) {
      return BoundedPhoto(
        image: localMediaProvider(source),
        animateGif: false,
        showGifControls: false,
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) =>
            ColoredBox(color: CampusPalette.of(context).field),
      );
    }
    // No invented decorative cover: the profile itself is the content.
    return ColoredBox(color: CampusPalette.of(context).background);
  }

  Widget _avatar() => Container(
    width: _avatarS,
    height: _avatarS,
    padding: const EdgeInsets.all(_ring),
    decoration: BoxDecoration(
      color: CampusPalette.of(context).background,
      shape: BoxShape.circle,
    ),
    child: SpAvatar(
      identity: widget.handle,
      glyph: widget.avatarGlyph,
      file: widget.avatarFile,
      label: widget.avatarLabel,
      size: _avatarD,
    ),
  );

  ({Widget primary, Widget? secondary}) _profileActions() {
    final w = widget;
    final followWidth = (MediaQuery.textScalerOf(context).scale(15) * 3 + 32)
        .clamp(86.0, 160.0);
    final followRestricted = !w.isMe && !w.isFollowing && !w.canFollow;
    final button = w.isMe
        ? OutlinedButton(
            onPressed: w.onEditProfile,
            style: OutlinedButton.styleFrom(
              overlayColor: Colors.transparent,
              foregroundColor: CampusPalette.of(context).primaryText,
              side: BorderSide(color: CampusPalette.of(context).strongBorder),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(86, 48),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('编辑资料'),
          )
        : TextButton(
            onPressed: followRestricted ? null : w.onFollowToggle,
            style: TextButton.styleFrom(
              overlayColor: Colors.transparent,
              backgroundColor: w.isFollowing || followRestricted
                  ? Colors.transparent
                  : CampusPalette.of(context).primaryText,
              foregroundColor: w.isFollowing
                  ? CampusPalette.of(context).primaryText
                  : CampusPalette.of(context).background,
              disabledBackgroundColor: Colors.transparent,
              disabledForegroundColor: CampusPalette.of(context).secondaryText,
              shape: StadiumBorder(
                side: w.isFollowing || followRestricted
                    ? BorderSide(color: CampusPalette.of(context).strongBorder)
                    : BorderSide.none,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: Size(followWidth, 48),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: followRestricted
                ? Text(
                    '关注',
                    style: TextStyle(
                      color: CampusPalette.of(context).secondaryText,
                    ),
                  )
                : ShellStateLabel(
                    value: w.isFollowing ? '已关注' : '关注',
                    style: const TextStyle(),
                  ),
          );

    final message = w.onMessageTap == null
        ? null
        : ShellContact(
            radius: 24,
            feedbackSize: const Size.square(48),
            scale: 1,
            paintInkOverChild: true,
            child: IconButton(
              key: const ValueKey('profile-private-message'),
              tooltip: '私聊',
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              onPressed: w.onMessageTap,
              icon: const Icon(Icons.chat_bubble_outline, size: 21),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(48),
                maximumSize: const Size.square(48),
                padding: EdgeInsets.zero,
                side: BorderSide(color: CampusPalette.of(context).strongBorder),
                shape: const CircleBorder(),
              ),
            ),
          );
    final followAction = ShellContact(
      enabled: w.isMe
          ? w.onEditProfile != null
          : !followRestricted && w.onFollowToggle != null,
      radius: 24,
      scale: 1,
      paintInkOverChild: !w.isMe && !w.isFollowing,
      child: followRestricted
          ? Tooltip(message: '当前关注受限', child: button)
          : button,
    );
    // Keep the real avatar and 48dp actions disjoint on narrow / large text.
    final messageNextToFollow =
        message != null &&
        MediaQuery.sizeOf(context).width >= followWidth + 155;

    return (
      primary: messageNextToFollow
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [message, const SizedBox(width: 8), followAction],
            )
          : followAction,
      secondary: message != null && !messageNextToFollow ? message : null,
    );
  }

  Widget _info(Widget? extraAction) {
    final w = widget;
    final count = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: CampusPalette.of(context).primaryText,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    final label = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: CampusPalette.of(context).secondaryText,
      fontSize: 14,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      w.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: CampusPalette.of(context).identityText,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  CampusIdentityBadge(
                    authorId: w.userId,
                    size: 20,
                    showLabel: true,
                  ),
                ],
              ),
              Text(
                '@${w.handle}',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).identityText,
                  fontSize: 15,
                ),
              ),
              if (extraAction != null) ...[
                const SizedBox(height: 4),
                extraAction,
              ],
              if (w.bio.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  w.bio,
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CampusPalette.of(context).primaryText,
                    fontSize: 15,
                    height: 1.33,
                  ),
                ),
              ],
              if (w.joined != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 17,
                      color: CampusPalette.of(context).secondaryText,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${w.joined} 加入',
                        style: TextStyle(
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                          color: CampusPalette.of(context).secondaryText,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (w.followingAvailable ||
                  w.followersAvailable ||
                  w.onFollowersTap != null) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  children: [
                    if (w.followingAvailable)
                      _profileCount(
                        w.following,
                        ' 正在关注',
                        count,
                        label,
                        w.onFollowingTap,
                      ),
                    if (w.followersAvailable || w.onFollowersTap != null)
                      _profileCount(
                        w.followersAvailable ? w.followers : null,
                        ' 关注者',
                        count,
                        label,
                        w.onFollowersTap,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _profileCount(
    int? value,
    String title,
    TextStyle count,
    TextStyle label,
    VoidCallback? onTap,
  ) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    child: ShellContact(
      enabled: onTap != null,
      radius: 14,
      feedbackInsets: const EdgeInsets.symmetric(vertical: 4),
      scale: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text.rich(
            TextSpan(
              children: [
                if (value != null) TextSpan(text: '$value', style: count),
                TextSpan(
                  text: value == null ? title.trimLeft() : title,
                  style: label,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget? _contentSliver(BuildContext context, int tab) {
    final custom = widget.tabBuilder?.call(context, tab);
    if (custom != null) {
      return custom.isEmpty
          ? null
          : SliverList(delegate: SliverChildListDelegate(custom));
    }
    final posts = widget.posts;
    final list = switch (tab) {
      0 => widget.posts,
      1 => widget.replies,
      2 =>
        posts is ProfileRows
            ? posts.media
            : posts.where((p) => p.hasMedia).toList(growable: false),
      _ => widget.likes,
    };
    if (list.isEmpty) return null;
    if (tab == 2) {
      // Only visible grid cells are built. Video grid cells open the actual
      // post/player; they never start many decoders while scrolling.
      return SliverPadding(
        padding: const EdgeInsets.all(2),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) => GestureDetector(
              onTap: () => widget.onPostTap?.call(list[i]),
              child: SpMediaCell(post: list[i]),
            ),
            childCount: list.length,
          ),
        ),
      );
    }
    late final positions = <Key, int>{
      for (var i = 0; i < list.length; i++) ValueKey((tab, _idAt(list, i))): i,
    };
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final p = list[i];
          final tile =
              widget.postBuilder?.call(context, p) ??
              SpPostTile(
                post: p,
                onTap: widget.onPostTap == null
                    ? null
                    : () => widget.onPostTap!(p),
              );
          final animate = tab == 0 && p.id == _arriving && !_reduce;
          return KeyedSubtree(
            key: ValueKey((tab, p.id)),
            child: !animate
                ? tile
                : AnimatedBuilder(
                    key: const Key('profile-latest-post'),
                    animation: _arrival,
                    child: tile,
                    builder: (_, child) {
                      // Let the editor start closing before the saved row lands.
                      final t = ((_arrival.value - .18) / .82).clamp(0.0, 1.0);
                      final v = Curves.easeOutCubic.transform(t);
                      return Opacity(
                        opacity: v,
                        child: Transform.translate(
                          offset: Offset(0, 18 * (1 - v)),
                          child: Transform.scale(
                            scale:
                                .956 + .044 * Curves.easeOutBack.transform(t),
                            child: child,
                          ),
                        ),
                      );
                    },
                  ),
          );
        },
        childCount: list.length,
        findChildIndexCallback: (key) => positions[key],
      ),
    );
  }

  // Only inert empty states can be neighbours. Never keep a second list,
  // a stale post, or an offscreen video alive for a tab transition.
  Widget _emptyTransition(int tab) {
    final turn = _turn;
    final previous = turn.outgoingEmpty;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final incoming = SlideTransition(
      position: turn.emptyOffset,
      textDirection: Directionality.of(context),
      child: SizedBox(width: double.infinity, child: _empty(tab)),
    );
    if (previous == null)
      return FadeTransition(opacity: turn.ink, child: incoming);
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _clock,
                child: _empty(previous),
                builder: (context, child) {
                  if (_clock.isCompleted) return const SizedBox.shrink();
                  final x = turn.emptyOffset.value.dx - turn.direction;
                  return FractionalTranslation(
                    translation: Offset(rtl ? -x : x, 0),
                    child: child,
                  );
                },
              ),
            ),
          ),
        ),
        incoming,
      ],
    );
  }

  Widget _empty(int tab) {
    final me = widget.isMe;
    final (title, sub) = switch (tab) {
      0 => (me ? '还没有帖子' : '@${widget.handle} 还没有发帖', ''),
      1 => ('还没有回复', me ? '你回复过的帖子会显示在这里。' : ''),
      2 => ('还没有媒体', me ? '带图片、视频或文件的帖子会显示在这里。' : ''),
      _ => ('还没有喜欢的帖子', me ? '轻触帖子下方的爱心，喜欢的帖子会显示在这里。' : ''),
    };
    return RepaintBoundary(
      key: ValueKey(tab),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
        child: Column(
          children: [
            Text.rich(
              tab == 0 && !me
                  ? TextSpan(
                      children: [
                        TextSpan(
                          text: '@${widget.handle}',
                          style: TextStyle(
                            color: CampusPalette.of(context).identityText,
                          ),
                        ),
                        const TextSpan(text: ' 还没有发帖'),
                      ],
                    )
                  : TextSpan(text: title),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: tab == 0 && me
                    ? CampusPalette.of(context).secondaryText
                    : CampusPalette.of(context).primaryText,
                fontSize: tab == 0 && me ? 15 : 22,
                fontWeight: tab == 0 && me ? FontWeight.w400 : FontWeight.w800,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).secondaryText,
                  fontSize: 15,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =================================================================== banner
class _BannerDelegate extends SliverPersistentHeaderDelegate {
  _BannerDelegate({
    required this.maxExt,
    required this.minExt,
    required this.topPad,
    required this.bannerExtent,
    required this.actionExtent,
    required this.palette,
    required this.reduced,
    required this.actions,
    required this.listen,
    required this.titleT,
    required this.scale,
    required this.collapse,
    required this.banner,
    required this.hasBanner,
    required this.avatar,
    required this.canBack,
    required this.onBack,
    required this.onSearch,
    required this.onMore,
    required this.name,
    required this.postCount,
  });

  final double maxExt, minExt, topPad, bannerExtent, actionExtent;
  final CampusPalette palette;
  final bool reduced;
  final Widget actions;
  final ScrollController listen;
  final double Function() titleT, scale, collapse;
  final Widget banner, avatar;
  final bool hasBanner;
  final bool canBack;
  final VoidCallback onBack;
  final VoidCallback? onSearch, onMore;
  final String name;
  final int postCount;

  @override
  double get maxExtent => maxExt;
  @override
  double get minExtent => minExt;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final h = (maxExt - shrinkOffset).clamp(minExt, maxExt);
    return AnimatedBuilder(
      animation: listen,
      builder: (context, _) {
        final tt = titleT();
        final t = collapse();
        final available = math.max(0.0, h - minExt);
        final avatarPad = hasBanner ? 12.0 : 0.0;
        final avatarRoom = math.max(0.0, available - avatarPad);
        final avatarScale = reduced
            ? (avatarRoom + precisionErrorTolerance >=
                      _XProfilePageState._avatarS
                  ? 1.0
                  : 0.0)
            : math.min(scale(), avatarRoom / _XProfilePageState._avatarS);
        final avatarInk = reduced
            ? (avatarScale > 0 ? 1.0 : 0.0)
            : ((avatarRoom - 32) / 24).clamp(0.0, 1.0);
        final actionRoom = available - actionExtent;
        final actionPad = hasBanner
            ? 0.0
            : math.min(16.0, math.max(0.0, actionRoom));
        // Keep an actual 48dp action wholly below the pinned toolbar.
        // It remains fully readable and actionable until the remaining
        // height can no longer fit the intact button. Never expose a clipped
        // or lingering translucent pseudo-control when scrolling stops.
        final actionInk = actionRoom >= -precisionErrorTolerance ? 1.0 : 0.0;
        final toolbarPaper = hasBanner
            ? Color.lerp(
                Colors.transparent,
                palette.background,
                ((t - .72) / .28).clamp(0.0, 1.0),
              )!
            : palette.background;
        return SizedBox(
          height: h,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            fit: StackFit.expand,
            children: [
              ColoredBox(color: palette.background),
              // Preserve the original real cover geometry (cropping, not
              // squeezing). Extra layout below it belongs to the controls.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: bannerExtent,
                child: banner,
              ),
              if (hasBanner)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: math.min(h, bannerExtent),
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: .55 * tt),
                    ),
                  ),
                ),
              if (avatarScale > 0 && avatarInk > 0)
                Positioned(
                  left: 12,
                  bottom: avatarPad,
                  child: Opacity(
                    opacity: avatarInk,
                    child: Transform.scale(
                      key: const Key('profile-live-avatar'),
                      scale: avatarScale,
                      alignment: Alignment.bottomLeft,
                      child: avatar,
                    ),
                  ),
                ),
              if (actionInk > 0)
                Positioned(
                  right: 12,
                  bottom: actionPad,
                  height: actionExtent,
                  child: Opacity(
                    key: const Key('profile-live-actions'),
                    opacity: actionInk,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: actions,
                    ),
                  ),
                ),
              // toolbar
              Positioned(
                left: 0,
                right: 0,
                top: topPad,
                height: minExt - topPad,
                child: ColoredBox(
                  key: const Key('profile-toolbar-paper'),
                  color: toolbarPaper,
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      if (canBack)
                        _circle(
                          context,
                          Icons.arrow_back,
                          onBack,
                          photo: hasBanner && t < .88,
                        )
                      else
                        const SizedBox(width: 36),
                      const SizedBox(width: 8),
                      // No need to lay out a duplicate, invisible two-line
                      // title while the identity header is still on screen.
                      Expanded(
                        child: tt == 0
                            ? const SizedBox.shrink()
                            : ClipRect(
                                child: Opacity(
                                  opacity: tt,
                                  child: Transform.translate(
                                    offset: Offset(0, 18 * (1 - tt)),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: kXFont,
                                            fontFamilyFallback: kXFontFallback,
                                            color: palette.identityText,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w600,
                                            height: 1.2,
                                          ),
                                        ),
                                        Text(
                                          '$postCount 帖子',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: kXFont,
                                            fontFamilyFallback: kXFontFallback,
                                            color: palette.secondaryText,
                                            fontSize: 13,
                                            height: 1.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      _circle(
                        context,
                        Icons.search,
                        onSearch,
                        photo: hasBanner && t < .88,
                      ),
                      const SizedBox(width: 4),
                      _circle(
                        context,
                        Icons.more_vert,
                        onMore,
                        photo: hasBanner && t < .88,
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _circle(
    BuildContext context,
    IconData i,
    VoidCallback? f, {
    required bool photo,
  }) => Semantics(
    button: true,
    label: i == Icons.arrow_back ? '返回' : (i == Icons.search ? '搜索' : '更多'),
    child: GestureDetector(
      onTap: f,
      child: ShellContact(
        enabled: f != null,
        radius: 16,
        feedbackSize: const Size.square(32),
        paintInkOverChild: true,
        scale: 1,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: photo
                    ? Colors.black.withValues(alpha: .5)
                    : palette.raisedSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(
                i,
                size: 19,
                color: photo ? Colors.white : palette.primaryText,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  bool shouldRebuild(covariant _BannerDelegate old) =>
      old.maxExt != maxExt ||
      old.minExt != minExt ||
      old.topPad != topPad ||
      old.bannerExtent != bannerExtent ||
      old.actionExtent != actionExtent ||
      old.palette != palette ||
      old.reduced != reduced ||
      old.avatar != avatar ||
      old.actions != actions ||
      old.name != name ||
      old.postCount != postCount ||
      old.canBack != canBack ||
      old.banner != banner ||
      old.hasBanner != hasBanner;
}

// ===================================================================== tabs
// One monotonically advancing phase for a tap, independent of how many
// labels we cross. The strip is free to reverse at its exact current pose.
class _ProfileTurn {
  _ProfileTurn(
    this.clock,
    this.start,
    this.end,
    this.initialStretch, {
    int? previous,
    this.outgoingEmpty,
    this.outgoingPosition = 0,
  }) : direction = (end - (previous ?? end)).sign;
  final Animation<double> clock;
  final int end, direction;
  final int? outgoingEmpty;
  final double start, initialStretch, outgoingPosition;
  late final travel = clock.drive(CurveTween(curve: SceneMotion.glide));
  late final ink = clock.drive(
    Tween<double>(begin: .16, end: 1).chain(
      CurveTween(curve: const Interval(0, .76, curve: Curves.easeOutQuad)),
    ),
  );
  late final offset = travel.drive(
    Tween<Offset>(begin: Offset(.102 * direction, 0), end: Offset.zero),
  );
  // Each empty state spans one viewport. During interruption take over the
  // actual in-flight offset rather than restarting the page at the centre.
  late final Animation<Offset> emptyOffset = outgoingEmpty == null
      ? offset
      : travel.drive(
          Tween<Offset>(
            begin: Offset(outgoingPosition + direction, 0),
            end: Offset.zero,
          ),
        );
  double get position => start + (end - start) * travel.value;
  double get stretch {
    final v = travel.value;
    // A single elongation, including on a jump from the first to last slot.
    final peak = math.min(19.0, (end - start).abs() * 13);
    return initialStretch * (1 - v) * (1 - v) + peak * 4 * v * (1 - v);
  }
}

class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate({
    required this.tabs,
    required this.index,
    required this.turn,
    required this.onTap,
    required this.palette,
  });
  final List<String> tabs;
  final int index;
  final _ProfileTurn turn;
  final ValueChanged<int> onTap;
  final CampusPalette palette;
  @override
  double get maxExtent => 49;
  @override
  double get minExtent => maxExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final p = palette;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.background,
          border: Border(bottom: BorderSide(color: p.divider, width: .5)),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      excludeSemantics: true,
                      label: tabs[i],
                      onTap: () => onTap(i),
                      child: InkWell(
                        onTap: () => onTap(i),
                        splashFactory: NoSplash.splashFactory,
                        highlightColor: Colors.transparent,
                        child: ShellContact(
                          tint: Colors.transparent,
                          scale: .915,
                          child: Center(
                            child: Text(
                              tabs[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: kXFont,
                                fontFamilyFallback: kXFontFallback,
                                color: i == index
                                    ? p.schoolAccent
                                    : p.secondaryText,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            IgnorePointer(
              child: Flow(
                delegate: _TabStroke(
                  turn,
                  tabs.length,
                  Directionality.of(context),
                ),
                children: [
                  DecoratedBox(
                    key: const Key('profile-tab-indicator'),
                    decoration: BoxDecoration(
                      color: p.schoolAccent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _TabsDelegate old) =>
      old.turn != turn ||
      old.index != index ||
      old.tabs != tabs ||
      old.palette != palette;
}

// The strip has one composited moving piece. Its ticks never relayout the
// four labels or rebuild their focus nodes, listeners and semantics.
class _TabStroke extends FlowDelegate {
  _TabStroke(this.turn, this.count, this.textDirection)
    : super(repaint: turn.clock);
  final _ProfileTurn turn;
  final int count;
  final TextDirection textDirection;
  static const h = 3.0;
  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints c) =>
      BoxConstraints.tightFor(width: XSelectionStroke.maxWidth, height: h);
  @override
  void paintChildren(FlowPaintingContext context) {
    final slot = context.size.width / count;
    final index = textDirection == TextDirection.rtl
        ? count - 1 - turn.position
        : turn.position;
    final width = math.min(
      math.max(0.0, slot - 4),
      XSelectionStroke.maxWidth + turn.stretch,
    );
    final x = slot * (index + .5);
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translate(
          x - width / 2,
          context.size.height - XSelectionStroke.bottomInset - h,
        )
        ..scale(width / XSelectionStroke.maxWidth, 1.0, 1.0),
    );
  }

  @override
  bool shouldRepaint(covariant _TabStroke old) =>
      old.turn != turn ||
      old.count != count ||
      old.textDirection != textDirection;
}

// Translate one lazy sliver during entry. Keep the real child geometry,
// hit testing and accessibility position in the same coordinate system.
class _ProfileSlide extends SingleChildRenderObjectWidget {
  const _ProfileSlide({
    required this.turn,
    required this.rtl,
    required super.child,
  });
  final _ProfileTurn turn;
  final bool rtl;
  @override
  _RenderProfileSlide createRenderObject(BuildContext context) =>
      _RenderProfileSlide(turn, rtl);
  @override
  void updateRenderObject(BuildContext context, _RenderProfileSlide render) =>
      render.update(turn, rtl);
}

class _RenderProfileSlide extends RenderProxySliver {
  _RenderProfileSlide(this._turn, this._rtl);
  _ProfileTurn _turn;
  bool _rtl;
  void update(_ProfileTurn turn, bool rtl) {
    if (turn == _turn && rtl == _rtl) return;
    if (attached) _turn.clock.removeListener(_tick);
    _turn = turn;
    _rtl = rtl;
    if (attached) _turn.clock.addListener(_tick);
    _tick();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _turn.clock.addListener(_tick);
  }

  @override
  void detach() {
    _turn.clock.removeListener(_tick);
    super.detach();
  }

  void _tick() {
    markNeedsPaint();
    if (_turn.clock.isCompleted) markNeedsSemanticsUpdate();
  }

  double get dx =>
      (_rtl ? -1 : 1) *
      _turn.offset.value.dx *
      math.min(440.0, constraints.crossAxisExtent);
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset + Offset(dx, 0));
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.translate(dx, 0.0);
    super.applyPaintTransform(child, transform);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final x = dx;
    return result.addWithAxisOffset(
      paintOffset: Offset(x, 0),
      mainAxisOffset: 0,
      crossAxisOffset: x,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
      hitTest: super.hitTestChildren,
    );
  }
}
