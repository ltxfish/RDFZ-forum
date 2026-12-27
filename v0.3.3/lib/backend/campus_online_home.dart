import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
import 'campus_backend.dart';
import 'campus_community_repository.dart';

typedef CampusFeedBuilder =
    Widget Function(
      BuildContext context,
      String channel,
      ScrollController controller,
      bool active,
    );
typedef CampusOpenEntity =
    FutureOr<void> Function(BuildContext context, String id);

/// The established five-control navigation, with the same ink-only contact
/// response. All destinations are supplied by authenticated repositories,
/// never populated with legacy fixture data.
class CampusOnlineHome extends StatefulWidget {
  const CampusOnlineHome({
    super.key,
    required this.session,
    required this.feedBuilder,
    required this.openPost,
    required this.openProfile,
    required this.openCommunity,
    required this.onCompose,
    required this.communityBuilder,
    required this.messagesBuilder,
    required this.profileBuilder,
    required this.serviceBuilder,
  });
  final CampusSessionController session;
  final CampusFeedBuilder feedBuilder;
  final CampusOpenEntity openPost, openProfile, openCommunity;
  final FutureOr<void> Function(BuildContext context) onCompose;
  final WidgetBuilder communityBuilder,
      messagesBuilder,
      profileBuilder,
      serviceBuilder;
  @override
  State<CampusOnlineHome> createState() => _CampusOnlineHomeState();
}

class _CampusOnlineHomeState extends State<CampusOnlineHome> {
  int _tab = 0;
  final _visited = <int>{0};
  String _channel = 'recommended';
  final _scaffold = GlobalKey<ScaffoldState>();
  final _feedControllers = <String, ScrollController>{};
  late CampusCommunityRepository _communities;
  List<CampusCommunitySummary> _joined = const [];
  CampusCancellation? _joinedSignal;
  int _joinedEpoch = -1;
  int _joinedGeneration = 0;
  bool _moreJoined = false, _openingCommunity = false;

  static const _channels = {
    'recommended': '推荐',
    'following': '关注',
    'classRoom': '本班',
    'wholeSchool': '全校',
    'campus': '校园',
    'community': '社群',
  };
  @override
  void initState() {
    super.initState();
    _communities = CampusCommunityRepository(widget.session);
    _joinedEpoch = widget.session.epoch;
    widget.session.addListener(_sessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshJoined());
    });
  }

  @override
  void didUpdateWidget(covariant CampusOnlineHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      oldWidget.session.removeListener(_sessionChanged);
      _communities = CampusCommunityRepository(widget.session);
      _joinedEpoch = -1;
      widget.session.addListener(_sessionChanged);
      _sessionChanged();
    }
  }

  void _sessionChanged() {
    if (!mounted || _joinedEpoch == widget.session.epoch) return;
    _joinedEpoch = widget.session.epoch;
    _joinedSignal?.cancel();
    _joinedGeneration++;
    setState(() {
      _joined = const [];
      _moreJoined = false;
      _openingCommunity = false;
    });
    if (widget.session.session != null) unawaited(_refreshJoined());
  }

  Future<void> _refreshJoined() async {
    if (!mounted || widget.session.session == null) return;
    final epoch = widget.session.epoch;
    final order = ++_joinedGeneration;
    final signal = CampusCancellation();
    _joinedSignal?.cancel();
    _joinedSignal = signal;
    bool current() =>
        mounted &&
        order == _joinedGeneration &&
        widget.session.isCurrent(epoch);
    try {
      final result = await _communities.myCommunities(cancellation: signal);
      if (!current()) return;
      setState(() {
        // Ledger comes only from the service. Pending applications and stale
        // summaries cannot become shortcuts to private group content.
        _joined = result.items
            .where((g) => g.joined && _communities.isCurrent(g))
            .toList(growable: false);
        _moreJoined = result.hasMore;
      });
    } on CampusApiFailure {
      if (current())
        setState(() {
          _joined = const [];
          _moreJoined = false;
        });
    } finally {
      if (current()) _joinedSignal = null;
    }
  }

  Future<void> _openCommunityDirectory() async {
    if (_openingCommunity || widget.session.session == null) return;
    final epoch = widget.session.epoch;
    _openingCommunity = true;
    try {
      await _push<void>(widget.communityBuilder);
    } finally {
      if (mounted && widget.session.isCurrent(epoch)) {
        _openingCommunity = false;
        await _refreshJoined();
      }
    }
  }

  Future<void> _chooseChannel(String choice) async {
    if (choice == 'more:communities') {
      await _openCommunityDirectory();
      return;
    }
    if (choice.startsWith('channel:')) {
      final channel = choice.substring('channel:'.length);
      if (channel == 'community') {
        await _openCommunityDirectory();
      } else if (_channels.containsKey(channel) && channel != _channel) {
        LocalReceipt.clear(context);
        setState(() => _channel = channel);
      }
      return;
    }
    if (!choice.startsWith('group:') ||
        _openingCommunity ||
        widget.session.session == null)
      return;
    final id = choice.substring('group:'.length);
    // The popup may still display an older menu while an authoritative list
    // update arrives. Resolve the stable ID in the *current* confirmed list,
    // never by position or display name. The destination itself fetches the
    // current detail and will not read posts or members until authorized.
    if (!_joined.any(
      (g) => g.id == id && g.joined && _communities.isCurrent(g),
    )) {
      LocalReceipt.capture(context)?.show('社群状态已更新');
      return;
    }
    final epoch = widget.session.epoch;
    _openingCommunity = true;
    try {
      await widget.openCommunity(context, id);
    } finally {
      if (mounted && widget.session.isCurrent(epoch)) {
        _openingCommunity = false;
        await _refreshJoined();
      }
    }
  }

  ScrollController _scroll(String channel) =>
      _feedControllers.putIfAbsent(channel, ScrollController.new);
  void _changeTab(int index) {
    if (index == _tab) return;
    LocalReceipt.clear(context);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = index;
      _visited.add(index);
    });
    if (index == 0) unawaited(_refreshJoined());
  }

  void _top() {
    if (_tab != 0) return;
    final controller = _feedControllers[_channel];
    if (controller == null || !controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context))
      controller.jumpTo(0);
    else
      unawaited(
        controller.animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: SceneMotion.snap,
        ),
      );
  }

  Future<T?> _push<T>(WidgetBuilder builder) =>
      Navigator.of(context).push(ForumMaterialPageRoute<T>(builder: builder));
  @override
  void dispose() {
    widget.session.removeListener(_sessionChanged);
    _joinedSignal?.cancel();
    for (final controller in _feedControllers.values) controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final current = widget.session.session;
    if (current == null) return const SizedBox.shrink();
    final tabs = [
      Column(
        children: [
          _OnlineChannelHeader(
            channels: _channels,
            joined: _joined,
            hasMoreJoined: _moreJoined,
            selected: _channel,
            onChoose: (value) => unawaited(_chooseChannel(value)),
            onMenuOpened: () => unawaited(_refreshJoined()),
          ),
          Divider(height: .5, thickness: .5, color: p.divider),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(_channel),
              child: widget.feedBuilder(
                context,
                _channel,
                _scroll(_channel),
                _tab == 0,
              ),
            ),
          ),
        ],
      ),
      CampusOnlineSearchPage(
        session: widget.session,
        openPost: widget.openPost,
        openProfile: widget.openProfile,
        openCommunity: widget.openCommunity,
      ),
      widget.feedBuilder(context, 'bookmarks', _scroll('bookmarks'), _tab == 2),
      widget.profileBuilder(context),
    ];
    return Scaffold(
      key: _scaffold,
      drawer: Drawer(
        elevation: 0,
        backgroundColor: p.background,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.name,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: p.primaryText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${current.handle}',
                      style: TextStyle(color: p.secondaryText),
                    ),
                  ],
                ),
              ),
              _row(context, Icons.person_outline_rounded, '个人资料', () {
                Navigator.pop(context);
                _changeTab(3);
              }),
              _row(context, Icons.mail_outline, '私信', () {
                Navigator.pop(context);
                _push<void>(widget.messagesBuilder);
              }),
              _row(context, Icons.groups_outlined, '社群', () {
                Navigator.pop(context);
                unawaited(_openCommunityDirectory());
              }),
              Divider(color: p.divider, height: 24),
              _row(context, Icons.contrast, '外观', () {
                Navigator.pop(context);
                _push<void>((_) => const AppearanceSettingsPage());
              }),
              if (UsageHealthScope.maybeOf(context) != null)
                _row(context, Icons.schedule, '使用提醒', () {
                  final usage = UsageHealthScope.maybeOf(context)!;
                  Navigator.pop(context);
                  _push<void>((_) => UsageHealthPage(controller: usage));
                }),
              _row(context, Icons.link, '服务连接', () {
                Navigator.pop(context);
                _push<void>(widget.serviceBuilder);
              }),
              Divider(color: p.divider, height: 24),
              _row(context, Icons.logout, '退出登录', () async {
                Navigator.pop(context);
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('退出登录？'),
                    content: const Text('你可以稍后重新登录。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('退出'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && mounted) {
                  // Controller immediately invalidates every private view.
                  try {
                    await widget.session.signOut();
                  } on CampusApiFailure {
                    /* already signed out locally */
                  }
                }
              }),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: ShellContact(
          radius: 18,
          feedbackSize: const Size.square(36),
          scale: 1,
          child: IconButton(
            tooltip: '打开菜单',
            onPressed: () => _scaffold.currentState?.openDrawer(),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            icon: const Icon(Icons.menu_rounded),
          ),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            if (_tab == 0)
              ShellContact(
                radius: 18,
                feedbackSize: const Size.square(36),
                scale: 1,
                child: InkWell(
                  onTap: _top,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: CustomPaint(
                        size: const Size(26, 26),
                        painter: RdfzMarkPainter(
                          color: p.primaryText,
                          markWidth: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: Text(
                const ['附中论坛', '搜索', '收藏', '我的'][_tab],
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: p.primaryText,
                ),
              ),
            ),
          ],
        ),
        actions: [
          ShellContact(
            radius: 18,
            feedbackSize: const Size.square(36),
            scale: 1,
            child: IconButton(
              tooltip: '私信',
              onPressed: () => _push<void>(widget.messagesBuilder),
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              icon: const Icon(Icons.mail_outline),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [
            for (var i = 0; i < tabs.length; i++)
              TickerMode(
                enabled: _tab == i,
                child: _visited.contains(i) ? tabs[i] : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : XBottomNav(
              currentIndex: _tab,
              onTap: _changeTab,
              onReselect: (_) => _top(),
              onCompose: () => widget.onCompose(context),
            ),
    );
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback action,
  ) {
    final p = CampusPalette.of(context);
    return ShellContact(
      radius: 12,
      feedbackInsets: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      scale: 1,
      child: InkWell(
        onTap: action,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 21, color: p.primaryText),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 16, color: p.primaryText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whole-word, compact campus channels with fixed overflow. Measurement uses
/// the same scaled text style as the visible tabs, so no partial Chinese glyph
/// or opaque cutoff is needed. Frequently visited boards keep their order;
/// one short joined-community shortcut is preferred when space permits.
class _OnlineChannelHeader extends StatelessWidget {
  const _OnlineChannelHeader({
    required this.channels,
    required this.joined,
    required this.hasMoreJoined,
    required this.selected,
    required this.onChoose,
    required this.onMenuOpened,
  });
  final Map<String, String> channels;
  final List<CampusCommunitySummary> joined;
  final bool hasMoreJoined;
  final String selected;
  final ValueChanged<String> onChoose;
  final VoidCallback onMenuOpened;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final style = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.18,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final sample = TextPainter(
      text: TextSpan(text: '校园Ag', style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final barHeight = math.max(48.0, sample.height.ceilToDouble() + 13);
    sample.dispose();
    final all = <(String, String, bool)>[
      for (final entry in channels.entries)
        ('channel:${entry.key}', entry.value, false),
      for (final group in joined) ('group:${group.id}', group.name, true),
    ];
    final important = all
        .where(
          (v) =>
              !v.$3 &&
              const {
                'channel:recommended',
                'channel:following',
                'channel:classRoom',
                'channel:wholeSchool',
              }.contains(v.$1),
        )
        .toList();
    final community = all.where((v) => v.$3).toList();
    final groupByToken = {for (final g in joined) 'group:${g.id}': g};
    final repeated = <String>{};
    final known = channels.values.toSet();
    for (final g in joined) {
      if (!known.add(g.name)) repeated.add(g.name);
    }
    // Same labels are intentionally not identical direct actions. Keep them
    // discoverable in the full menu with an actual group icon and real intro
    // when supplied; never manufacture a handle or identifier for a label.
    final uniqueCommunity = community
        .where((v) => !repeated.contains(v.$2))
        .toList();
    final rest = all.where((v) => !v.$3 && !important.contains(v)).toList();
    double extent((String, String, bool) v) {
      final painter = TextPainter(
        text: TextSpan(text: v.$2, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = math.max(
        48.0,
        painter.width.ceilToDouble() + 20 + (v.$3 ? 19 : 0),
      );
      painter.dispose();
      return width;
    }

    final widths = {for (final item in all) item.$1: extent(item)};
    final selectedId = 'channel:$selected';
    return SizedBox(
      height: barHeight,
      child: LayoutBuilder(
        builder: (context, box) {
          final available = math.max(
            0.0,
            box.maxWidth - 56,
          ); // 48dp overflow + 8 paper margin.
          final visible = <(String, String, bool)>[];
          var used = 0.0;
          final priority = [...important, ...uniqueCommunity, ...rest];
          for (final item in priority) {
            final w = widths[item.$1]!;
            if (used + w <= available + 1e-6) {
              visible.add(item);
              used += w;
            }
          }
          // An overflow-selected static board must remain visibly selected.
          if (!visible.any((v) => v.$1 == selectedId)) {
            final item = all.where((v) => v.$1 == selectedId).firstOrNull;
            if (item != null) {
              final w = widths[item.$1]!;
              while (visible.isNotEmpty && used + w > available) {
                used -= widths[visible.removeLast().$1]!;
              }
              if (w <= available) {
                visible.add(item);
                used += w;
              }
            }
          }
          return Row(
            children: [
              const SizedBox(width: 8),
              for (final item in visible)
                SizedBox(
                  width: widths[item.$1],
                  height: barHeight,
                  child: Semantics(
                    key: ValueKey('online-channel-${item.$1}'),
                    button: true,
                    selected: item.$1 == selectedId,
                    label: item.$3 ? '${item.$2} 社群' : item.$2,
                    excludeSemantics: true,
                    onTap: () => onChoose(item.$1),
                    child: ShellContact(
                      radius: 14,
                      scale: 1,
                      feedbackInsets: const EdgeInsets.symmetric(
                        vertical: 7,
                        horizontal: 3,
                      ),
                      child: InkWell(
                        onTap: () => onChoose(item.$1),
                        borderRadius: BorderRadius.circular(14),
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (item.$3) ...[
                                  Icon(
                                    Icons.groups_outlined,
                                    size: 15,
                                    color: p.secondaryText,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  item.$2,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: style.copyWith(
                                    fontWeight: item.$1 == selectedId
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: item.$1 == selectedId
                                        ? p.primaryText
                                        : p.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            AnimatedContainer(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 120),
                              curve: Curves.easeOut,
                              width: 18,
                              height: 2,
                              decoration: BoxDecoration(
                                color: item.$1 == selectedId
                                    ? p.primaryText
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              SizedBox(
                width: 48,
                height: barHeight,
                child: PopupMenuButton<String>(
                  key: const Key('online-all-home-channels'),
                  tooltip: '全部栏目',
                  splashRadius: 18,
                  color: p.raisedSurface,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: p.divider, width: .5),
                  ),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 23),
                  onOpened: onMenuOpened,
                  onSelected: onChoose,
                  itemBuilder: (context) => [
                    for (final item in all) ...[
                      if (item.$3 && item == community.first)
                        const PopupMenuDivider(height: 8),
                      PopupMenuItem<String>(
                        value: item.$1,
                        height: 48,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$2,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: item.$1 == selectedId
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: p.primaryText,
                                    ),
                                  ),
                                  if (item.$3 &&
                                      repeated.contains(item.$2) &&
                                      groupByToken[item.$1]!.intro
                                          .trim()
                                          .isNotEmpty)
                                    Text(
                                      groupByToken[item.$1]!.intro,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: p.secondaryText,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (item.$1 == selectedId)
                              Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: p.selectionAccent,
                              )
                            else if (item.$3)
                              Icon(
                                Icons.groups_outlined,
                                size: 17,
                                color: p.secondaryText,
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (hasMoreJoined)
                      const PopupMenuItem<String>(
                        value: 'more:communities',
                        child: Text('更多社群'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class CampusSearchResult {
  const CampusSearchResult(this.kind, this.id, this.title, this.subtitle);
  final String kind, id, title;
  final String? subtitle;
  static CampusSearchResult parse(Object? raw) {
    if (raw is! Map)
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    final kind = raw['kind'],
        id = raw['id'],
        title = raw['title'],
        subtitle = raw['subtitle'];
    if (kind is! String ||
        !const {'post', 'user', 'community'}.contains(kind) ||
        id is! String ||
        id.isEmpty ||
        title is! String ||
        title.isEmpty ||
        (subtitle != null && subtitle is! String)) {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
    return CampusSearchResult(kind, id, title, subtitle as String?);
  }
}

/// Searches the configured service. No query or results survive a session
/// change, and the cursor cannot resurrect an older operation.
class CampusOnlineSearchPage extends StatefulWidget {
  const CampusOnlineSearchPage({
    super.key,
    required this.session,
    required this.openPost,
    required this.openProfile,
    required this.openCommunity,
  });
  final CampusSessionController session;
  final CampusOpenEntity openPost, openProfile, openCommunity;
  @override
  State<CampusOnlineSearchPage> createState() => _CampusOnlineSearchPageState();
}

class _CampusOnlineSearchPageState extends State<CampusOnlineSearchPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  CampusCancellation? _cancel;
  String? _query, _cursor, _error;
  bool _loading = false, _loaded = false;
  final _results = <CampusSearchResult>[];
  Future<void> _search({bool more = false}) async {
    final query = more ? _query : _text.text.trim();
    if (query == null ||
        query.isEmpty ||
        (more && (_loading || _cursor == null)))
      return;
    _cancel?.cancel();
    final signal = CampusCancellation();
    _cancel = signal;
    final epoch = widget.session.epoch;
    final cursor = more ? _cursor : null;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _query = query;
        _results.clear();
        _loaded = false;
        _cursor = null;
      }
    });
    try {
      final data = await widget.session.request(
        CampusOperation.search,
        query: {'q': query, if (cursor != null) 'cursor': cursor},
        cancellation: signal,
      );
      final items = data['items'], next = data['nextCursor'];
      if (items is! List ||
          (next != null && (next is! String || next.isEmpty || next == cursor)))
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      final parsed = items.map(CampusSearchResult.parse).toList();
      if (!mounted || signal.isCancelled || !widget.session.isCurrent(epoch))
        return;
      setState(() {
        final known = {
          for (final result in _results) '${result.kind}:${result.id}',
        };
        _results.addAll(
          parsed.where((result) => known.add('${result.kind}:${result.id}')),
        );
        _cursor = next as String?;
        _loaded = true;
      });
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled && widget.session.isCurrent(epoch))
        setState(() => _error = error.message);
    } finally {
      if (mounted && identical(_cancel, signal))
        setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
          child: Row(
            children: [
              Expanded(
                child: ConstrainedBox(
                  key: const Key('online-search-fit-target'),
                  constraints: const BoxConstraints(minHeight: 48),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: _focus.requestFocus,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: MotionTextField(
                        key: const Key('online-search-native'),
                        controller: _text,
                        focusNode: _focus,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                          fontSize: 16,
                          color: p.primaryText,
                          fontWeight: FontWeight.w400,
                        ),
                        decoration: InputDecoration(
                          hintText: '搜索帖子、昵称或社群',
                          isDense: true,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 5,
                          ),
                          enabledBorder: UnderlineInputBorder(
                            borderSide: BorderSide(color: p.divider),
                          ),
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(color: p.schoolAccent),
                          ),
                        ),
                        onSubmitted: (_) => _search(),
                      ),
                    ),
                  ),
                ),
              ),
              ShellContact(
                radius: 18,
                feedbackSize: const Size.square(36),
                scale: 1,
                child: IconButton(
                  tooltip: '搜索',
                  onPressed: () => _search(),
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  icon: const Icon(Icons.search),
                ),
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(color: p.secondaryText),
                  ),
                ),
                TextButton(
                  onPressed: () => _search(more: _results.isNotEmpty),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        Expanded(
          child: _loaded && _results.isEmpty
              ? Center(
                  child: Text(
                    '没有搜索结果',
                    style: TextStyle(color: p.secondaryText),
                  ),
                )
              : ListView.builder(
                  itemCount: _results.length + (_cursor == null ? 0 : 1),
                  itemBuilder: (context, index) {
                    if (index == _results.length)
                      return TextButton(
                        onPressed: _loading ? null : () => _search(more: true),
                        child: const Text('加载更多'),
                      );
                    final result = _results[index];
                    return ShellContact(
                      radius: 12,
                      feedbackInsets: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 3,
                      ),
                      scale: 1,
                      child: ListTile(
                        splashColor: Colors.transparent,
                        title: Text(result.title),
                        subtitle: result.subtitle == null
                            ? null
                            : Text(
                                result.subtitle!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                        onTap: () => switch (result.kind) {
                          'post' => widget.openPost(context, result.id),
                          'user' => widget.openProfile(context, result.id),
                          _ => widget.openCommunity(context, result.id),
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
