// X (Twitter) Android style search / explore page for 人大附中论坛.
//
// Three modes, like X:
//  1. explore   – avatar · rounded field · settings, scrollable tabs
//                 (为你推荐 / 全校 / 本班级 / 校园 / 社团), trending list. Header +
//                 tabs float: they slide away on scroll-down and snap back on
//                 scroll-up (same as the home feed).
//  2. typing    – back arrow · field (autofocus) ; recent searches when empty,
//                 live suggestions (users / groups / topics) while typing.
//  3. results   – back arrow · field showing the query · results tabs
//                 热门 / 最新 / 用户 / 媒体 / 群组.
// Scroll notifications bubble up untouched so the app shell can hide / fade
// the bottom bar exactly as on the home feed.
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

import 'sp_common.dart';
import 'sp_post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, XSelectionStroke, kXFont, kXFontFallback;

enum _Mode { explore, typing, results }

class XSearchPage extends StatefulWidget {
  const XSearchPage({
    super.key,
    required this.posts,
    this.people = const [],
    this.groups = const [],
    this.topics = const [],
    this.sections = const ['全校', '本班级', '校园', '社团'],
    this.initialRecent = const [],
    this.onRecentChanged,
    this.avatar,
    this.onAvatarTap,
    this.onSettingsTap,
    this.postBuilder,
    this.onPostTap,
    this.onPersonTap,
    this.onGroupTap,
    this.onFollowToggle,
  });

  /// All local posts; search filters these (author, @handle, text, section).
  final List<SpPost> posts;
  final List<SpPerson> people;
  final List<SpGroup> groups;

  /// Trending rows. If empty, rows are derived from [groups] and [sections].
  final List<SpTopic> topics;

  /// The forum's 分区, shown as explore tabs after 为你推荐.
  final List<String> sections;

  final List<String> initialRecent;
  final ValueChanged<List<String>>? onRecentChanged;

  /// Top-left avatar widget (defaults to the white 'me' disc).
  final Widget? avatar;
  final VoidCallback? onAvatarTap, onSettingsTap;

  /// Builds one post row; pass the shared home PostTile here.
  final Widget Function(BuildContext context, SpPost post)? postBuilder;
  final ValueChanged<SpPost>? onPostTap;
  final ValueChanged<SpPerson>? onPersonTap;
  final ValueChanged<SpGroup>? onGroupTap;
  final ValueChanged<SpPerson>? onFollowToggle;

  @override
  State<XSearchPage> createState() => _XSearchPageState();
}

class _XSearchPageState extends State<XSearchPage>
    with TickerProviderStateMixin {
  _Mode _mode = _Mode.explore;
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  late List<String> _recent = List.of(widget.initialRecent);
  TabController? _exploreController, _resultController;
  TabController get _exploreTabs => _exploreController!;
  TabController get _resultTabs => _resultController!;
  Duration? _tabDuration;
  String _query = '';
  late final AnimationController _fieldOpen;
  late final AnimationController _editing;

  @override
  void initState() {
    super.initState();
    _fieldOpen = AnimationController(vsync: this, duration: SceneMotion.tab);
    _editing = AnimationController(vsync: this, duration: SceneMotion.arrival);
  }

  final PageStorageBucket _explorePosition = PageStorageBucket();
  PageStorageBucket _resultPosition = PageStorageBucket();
  bool _reduce = false;
  ShellBackRegistry? _rootBack;
  LocalReceipt? _historyReceipt;

  void _fieldTarget(bool opened, bool editing) {
    void drive(AnimationController c, bool value) {
      final endpoint = value ? 1.0 : 0.0;
      if (_reduce) {
        c.stop();
        c.value = endpoint;
      } else {
        c.animateTo(endpoint, curve: SceneMotion.snap);
      }
    }

    drive(_fieldOpen, opened);
    drive(_editing, editing);
  }

  static const _resultTabNames = ['热门', '最新', '用户', '媒体', '群组'];

  TabController _makeTabs(int length, int index) => TabController(
    length: length,
    initialIndex: index.clamp(0, length - 1).toInt(),
    vsync: this,
    animationDuration: _tabDuration!,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ShellNavMotion.maybeOf(context);
    final root = (ModalRoute.of(context)?.isFirst ?? false)
        ? scope?.back
        : null;
    if (!identical(root, _rootBack)) {
      _rootBack?.unregister(this);
      _rootBack = root;
      _rootBack?.register(this, _consumeBack);
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce != reduce) {
      _reduce = reduce;
      if (reduce) _fieldTarget(_mode != _Mode.explore, _mode == _Mode.typing);
    }
    final duration = _reduce ? Duration.zero : SceneMotion.tab;
    if (_exploreController == null || duration != _tabDuration) {
      final previousExplore = _exploreController;
      final previousResult = _resultController;
      _tabDuration = duration;
      _exploreController = _makeTabs(
        1 + widget.sections.length,
        previousExplore?.index ?? 0,
      );
      _resultController = _makeTabs(5, previousResult?.index ?? 0);
      previousExplore?.dispose();
      previousResult?.dispose();
    }
  }

  @override
  void didUpdateWidget(XSearchPage old) {
    super.didUpdateWidget(old);
    if (old.sections.length != widget.sections.length &&
        _exploreController != null) {
      final previous = _exploreTabs;
      _exploreController = _makeTabs(
        1 + widget.sections.length,
        previous.index,
      );
      previous.dispose();
    }
  }

  @override
  void dispose() {
    _rootBack?.unregister(this);
    _dismissHistoryReceipt();
    _fieldOpen.dispose();
    _editing.dispose();
    _ctl.dispose();
    _focus.dispose();
    _exploreController?.dispose();
    _resultController?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- actions
  void _dismissHistoryReceipt() {
    _historyReceipt?.dismiss();
    _historyReceipt = null;
  }

  void _changed(String value) {
    // Undo pertains only to the actual history list. Typing a new term or
    // navigating away must not leave its action above fresh suggestions.
    if (value.trim().isNotEmpty) _dismissHistoryReceipt();
    setState(() {});
  }

  void _startTyping() {
    _dismissHistoryReceipt();
    setState(() => _mode = _Mode.typing);
    _fieldTarget(true, true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mode == _Mode.typing && _focus.canRequestFocus) {
        _focus.requestFocus();
      }
    });
  }

  bool _consumeBack() {
    if (!mounted || _mode == _Mode.explore) return false;
    _back();
    return true;
  }

  void _back() {
    _dismissHistoryReceipt();
    _focus.unfocus();
    setState(() {
      if (_mode == _Mode.typing && _query.isNotEmpty) {
        _ctl.text = _query;
        _mode = _Mode.results;
      } else {
        _ctl.clear();
        _query = '';
        _mode = _Mode.explore;
      }
    });
    _fieldTarget(_mode != _Mode.explore, false);
  }

  void _submit(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    _dismissHistoryReceipt();
    _focus.unfocus();
    _recent.remove(q);
    _recent.insert(0, q);
    if (_recent.length > 10) _recent = _recent.sublist(0, 10);
    widget.onRecentChanged?.call(List.unmodifiable(_recent));
    final changed = q != _query;
    setState(() {
      _query = q;
      _ctl.text = q;
      _mode = _Mode.results;
      if (changed) {
        _resultPosition = PageStorageBucket();
        _resultTabs.index = 0;
      }
    });
    _fieldTarget(true, false);
  }

  void _deleteRecent(String? value) {
    final removed = value == null
        ? List<String>.of(_recent)
        : _recent.where((q) => q == value).toList();
    if (removed.isEmpty) return;
    final original = List<String>.of(_recent);
    final receipt = LocalReceipt.capture(context);
    _dismissHistoryReceipt();
    setState(() => _recent.removeWhere(removed.contains));
    widget.onRecentChanged?.call(List.unmodifiable(_recent));
    _historyReceipt = receipt;
    receipt?.show(
      value == null ? '已清除搜索记录' : '已删除搜索记录',
      duration: const Duration(seconds: 5),
      action: LocalReceiptAction('撤销', () {
        if (!mounted || _mode != _Mode.typing || _ctl.text.trim().isNotEmpty)
          return;
        if (identical(_historyReceipt, receipt)) _historyReceipt = null;
        // Restore only this operation's removed values. Keep subsequent
        // searches/deletions intact, using surviving neighbours as anchors.
        final restored = List<String>.of(_recent);
        for (final q in removed) {
          if (restored.contains(q)) continue;
          final oldIndex = original.indexOf(q);
          String? next, previous;
          for (final neighbour in original.skip(oldIndex + 1)) {
            if (restored.contains(neighbour)) {
              next = neighbour;
              break;
            }
          }
          for (final neighbour in original.take(oldIndex)) {
            if (restored.contains(neighbour)) previous = neighbour;
          }
          final at = next != null
              ? restored.indexOf(next)
              : previous != null
              ? restored.indexOf(previous) + 1
              : restored.length;
          restored.insert(at, q);
        }
        setState(() => _recent = restored.take(10).toList());
        widget.onRecentChanged?.call(List.unmodifiable(_recent));
      }),
    );
  }

  // ---------------------------------------------------------------- matching
  bool _hit(String hay, String q) =>
      hay.toLowerCase().contains(q.toLowerCase());

  List<SpPost> _matchPosts(String q) => widget.posts
      .where(
        (p) =>
            _hit(p.text, q) ||
            _hit(p.author, q) ||
            _hit(p.handle, q) ||
            _hit(p.section, q) ||
            p.files.any((file) => _hit(file.name, q)),
      )
      .toList();

  List<SpPerson> get _allPeople {
    if (widget.people.isNotEmpty) return widget.people;
    final seen = <String>{};
    return [
      for (final p in widget.posts)
        if (seen.add(p.handle))
          SpPerson(
            name: p.author,
            userId: p.authorId,
            handle: p.handle,
            glyph: p.glyph,
            verified: p.verified,
          ),
    ];
  }

  List<SpPerson> _matchPeople(String q) => _allPeople
      .where((u) => _hit(u.name, q) || _hit(u.handle, q) || _hit(u.bio, q))
      .toList();

  List<SpGroup> _matchGroups(String q) =>
      widget.groups.where((g) => _hit(g.name, q) || _hit(g.intro, q)).toList();

  List<SpTopic> _topicsFor(int tab) {
    final base = widget.topics.isNotEmpty ? widget.topics : _derivedTopics();
    if (tab == 0) return base;
    final sec = widget.sections[tab - 1];
    return base.where((t) => t.category.startsWith(sec)).toList();
  }

  List<SpTopic> _derivedTopics() {
    final out = <SpTopic>[];
    for (final s in widget.sections) {
      final n = widget.posts.where((p) => p.section == s).length;
      if (n > 0)
        out.add(
          SpTopic(category: '$s · 分区', title: s, meta: '$n 帖子', query: s),
        );
    }
    for (final g in widget.groups) {
      out.add(
        SpTopic(
          category: g.isDemo ? '社团 · 本机示例社群' : '社团 · 本机社群',
          title: g.name,
          meta: g.joined ? '${g.members} 位本机成员' : '可在本机加入',
          group: g,
          query: g.name,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _rootBack != null || _mode == _Mode.explore,
      onPopInvokedWithResult: (didPop, _) {
        if (_rootBack == null && !didPop) _consumeBack();
      },
      // The same search page also opens as a named route from profiles.
      // Supply ink/input's Material surface without changing its palette.
      child: Material(
        color: CampusPalette.of(context).background,
        child: switch (_mode) {
          _Mode.explore => _explore(context),
          _Mode.typing => _typing(context),
          _Mode.results => _results(context),
        },
      ),
    );
  }

  /// Same geometry in every mode: the actual search field grows into the
  /// space vacated by Settings, against a fixed header origin. Controllers
  /// survive mode changes and retarget from their current paint values.
  double get _fieldHeight =>
      (MediaQuery.textScalerOf(context).scale(15) * 1.4 + 4).clamp(
        44.0,
        double.infinity,
      );
  double get _headerHeight =>
      (_fieldHeight + 4).clamp(XDims.toolbarHeight, double.infinity);

  Widget _headerRow({required bool editing}) {
    final explore = _mode == _Mode.explore;
    final pushed =
        _rootBack == null && (ModalRoute.of(context)?.isFirst == false);
    final p = CampusPalette.of(context);
    // Native editing, selection and composition do not need a fresh widget
    // on every tick of the expanding chrome. The field still relayouts to
    // its real width, using the same editor child and stable clear target.
    final clear = editing
        ? _SearchClearAffordance(
            visible: _ctl.text.isNotEmpty,
            color: p.secondaryText,
            reduced: _reduce,
            onPressed: () => setState(_ctl.clear),
          )
        : null;
    return AnimatedBuilder(
      animation: Listenable.merge([_fieldOpen, _editing]),
      child: _fieldContent(editing),
      builder: (context, content) {
        final opened = _fieldOpen.value;
        final edit = _editing.value;
        final leadingOpen = pushed ? 1.0 : opened;
        final onLeading = explore
            ? (pushed
                  ? () => Navigator.of(context).maybePop()
                  : widget.onAvatarTap)
            : _back;
        return SizedBox(
          height: _headerHeight,
          child: Row(
            children: [
              const SizedBox(width: 8),
              Semantics(
                button: onLeading != null,
                label: explore && !pushed ? '打开个人菜单' : '返回',
                excludeSemantics: true,
                onTap: onLeading,
                child: InkWell(
                  onTap: onLeading,
                  borderRadius: BorderRadius.circular(24),
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  child: ShellContact(
                    enabled: onLeading != null,
                    radius: 18,
                    feedbackSize: const Size.square(36),
                    scale: .96,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (leadingOpen < 1)
                            Opacity(
                              opacity: 1 - leadingOpen,
                              child: widget.avatar ?? const SpAvatar(size: 32),
                            ),
                          if (leadingOpen > 0)
                            Opacity(
                              opacity: leadingOpen,
                              child: Icon(
                                Icons.arrow_back,
                                color: p.primaryText,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _field(
                  editing: editing,
                  progress: edit,
                  content: content!,
                  clear: clear,
                ),
              ),
              SizedBox(
                width: 16 + 36 * (1 - opened),
                height: _headerHeight,
                child: ClipRect(
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      if (opened < 1)
                        Positioned(
                          right: 4,
                          width: 48,
                          top: 0,
                          bottom: 0,
                          child: ExcludeSemantics(
                            excluding: !explore,
                            child: IgnorePointer(
                              ignoring: !explore,
                              child: Opacity(
                                opacity: 1 - opened,
                                child: ShellContact(
                                  enabled: widget.onSettingsTap != null,
                                  radius: 18,
                                  feedbackSize: const Size.square(36),
                                  scale: .96,
                                  child: IconButton(
                                    splashColor: Colors.transparent,
                                    highlightColor: Colors.transparent,
                                    splashRadius: 18,
                                    tooltip: '设置',
                                    onPressed: widget.onSettingsTap,
                                    icon: Icon(
                                      Icons.settings_outlined,
                                      color: p.primaryText,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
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

  static const _searchHint = '搜索帖子、昵称或群组';

  Widget _fieldContent(bool editing) {
    final p = CampusPalette.of(context);
    final textStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: p.primaryText,
      fontSize: 15,
    );
    return editing
        ? MotionTextField(
            key: const Key('search-editor'),
            maxLines: 1,
            controller: _ctl,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            onSubmitted: _submit,
            onChanged: _changed,
            cursorColor: p.blue,
            style: textStyle,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: _searchHint,
              hintStyle: textStyle.copyWith(color: p.secondaryText),
            ),
          )
        : Text(
            _mode == _Mode.results ? _query : _searchHint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle.copyWith(
              color: _mode == _Mode.results ? p.primaryText : p.secondaryText,
            ),
          );
  }

  Widget _field({
    required bool editing,
    required double progress,
    required Widget content,
    required Widget? clear,
  }) {
    final p = CampusPalette.of(context);
    final field = Container(
      key: const Key('search-live-field'),
      height: _fieldHeight,
      decoration: BoxDecoration(
        // A paper-like input outline, not a large mandatory grey capsule.
        // Focus colour follows the existing field expansion controller;
        // the constant stroke leaves its actual layout/tap bounds intact.
        color: Color.lerp(
          CampusShape.paper(p),
          CampusShape.layer(p),
          .30 * (1 - progress),
        ),
        borderRadius: CampusShape.radius(CampusShape.inputRadius),
        border: Border.all(
          color: Color.lerp(
            CampusShape.border(p),
            CampusShape.border(p, focused: true),
            progress,
          )!,
          width: CampusShape.outlineStroke,
        ),
      ),
      padding: EdgeInsets.only(left: 13, right: editing ? 2 : 13),
      child: Row(
        children: [
          SizedBox(
            width: 28 * (1 - progress),
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 28,
                maxWidth: 28,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    Icons.search,
                    size: 18,
                    color: p.secondaryText.withValues(alpha: 1 - progress),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: content),
          // Reserve a physical 48 dp slot for the separate clear target.
          if (editing) const SizedBox(width: 48),
        ],
      ),
    );
    return editing
        ? SizedBox(
            height: _headerHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                field,
                // The outline stays 44 dp at normal text scale. Its clear
                // control is a genuine 48 dp hit area above that outline,
                // not a visually enlarged button nor an overflowing child.
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 48,
                  child: clear!,
                ),
              ],
            ),
          )
        : Semantics(
            button: true,
            label: _mode == _Mode.results ? '搜索 $_query' : _searchHint,
            excludeSemantics: true,
            onTap: _startTyping,
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: _startTyping,
              child: ShellContact(
                radius: CampusShape.inputRadius,
                scale: .99,
                child: SizedBox(
                  height: _headerHeight,
                  child: Center(child: field),
                ),
              ),
            ),
          );
  }

  PreferredSizeWidget _tabBar(TabController c, List<String> names) =>
      PreferredSize(
        preferredSize: const Size.fromHeight(49),
        child: Container(
          height: 49,
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: CampusPalette.of(context).divider,
                width: 0.5,
              ),
            ),
          ),
          child: TabBar(
            controller: c,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            dividerColor: Colors.transparent,
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorAnimation: MediaQuery.disableAnimationsOf(context)
                ? TabIndicatorAnimation.linear
                : TabIndicatorAnimation.elastic,
            indicator: XSelectionStroke(
              position: c.animation,
              sectionColors: names
                  .map(CampusPalette.of(context).boardAccent)
                  .toList(growable: false),
              elastic: !MediaQuery.disableAnimationsOf(context),
            ),
            labelColor: CampusPalette.of(context).primaryText,
            unselectedLabelColor: CampusPalette.of(context).secondaryText,
            labelStyle: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
            unselectedLabelStyle: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
            // Native tab focus/press follows the label capsule, not a square.
            splashFactory: NoSplash.splashFactory,
            splashBorderRadius: BorderRadius.circular(22),
            overlayColor: WidgetStateProperty.all(
              CampusPalette.of(context).pressed,
            ),
            tabs: [for (final n in names) Tab(height: 48, text: n)],
          ),
        ),
      );

  /// Floating translucent header (X: black ~85% + blur) that hides on scroll
  /// down and returns on scroll up.
  Widget _floatingScaffold({
    required PreferredSizeWidget tabs,
    required Widget body,
  }) {
    // The real results and discovery offsets are independent, and a new
    // search replaces only its own storage bucket. No retained offstage
    // media lists or duplicated live editors.
    final results = _mode == _Mode.results;
    return PageStorage(
      bucket: results ? _resultPosition : _explorePosition,
      child: NestedScrollView(
        key: PageStorageKey(results ? 'search-results' : 'search-discover'),
        floatHeaderSlivers: true,
        headerSliverBuilder: (context, inner) => [
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverAppBar(
              floating: true,
              snap: true,
              pinned: false,
              automaticallyImplyLeading: false,
              backgroundColor: CampusPalette.of(
                context,
              ).background.withValues(alpha: 0.88),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: _headerHeight,
              titleSpacing: 0,
              title: _headerRow(editing: false),
              bottom: tabs,
            ),
          ),
        ],
        body: body,
      ),
    );
  }

  Widget _overlapSafe(Widget sliverList, String storageKey) => Builder(
    builder: (context) => CustomScrollView(
      key: PageStorageKey(storageKey),
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        sliverList,
        const SliverToBoxAdapter(
          child: SizedBox(height: 120),
        ), // room under FAB / bottom bar
      ],
    ),
  );

  // ---- explore
  Widget _explore(BuildContext context) {
    final names = ['为你推荐', ...widget.sections];
    return _floatingScaffold(
      tabs: _tabBar(_exploreTabs, names),
      body: TabBarView(
        controller: _exploreTabs,
        children: [
          for (var i = 0; i < names.length; i++)
            _overlapSafe(_trendSliver(i), 'explore$i'),
        ],
      ),
    );
  }

  Widget _trendSliver(int tab) {
    final topics = _topicsFor(tab);
    final sec = tab == 0 ? null : widget.sections[tab - 1];
    final secPosts = sec == null
        ? const <SpPost>[]
        : widget.posts.where((p) => p.section == sec).toList();
    final children = <Widget>[
      if (tab == 0) ...[
        Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            '附中热门',
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
      for (final t in topics) _trendRow(t),
      if (sec != null && secPosts.isNotEmpty) ...[
        if (topics.isNotEmpty)
          Divider(
            height: 1,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
        for (final p in secPosts) _post(p),
      ],
      if (topics.isEmpty && secPosts.isEmpty)
        _empty(sec == null ? '还没有热门内容' : '「$sec」还没有帖子'),
    ];
    return SliverList(delegate: SliverChildListDelegate(children));
  }

  Widget _trendRow(SpTopic t) => InkWell(
    onTap: () {
      final group = t.group;
      if (group != null && widget.onGroupTap != null) {
        widget.onGroupTap!(group);
      } else {
        _submit(t.query ?? t.title);
      }
    },
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: ShellContact(
      radius: 12,
      scale: 1,
      feedbackInsets: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.category,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).secondaryText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t.title,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (t.meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      t.meta,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: CampusPalette.of(context).secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: 0, right: 8),
              child: Icon(
                Icons.more_vert,
                size: 18,
                color: CampusPalette.of(context).secondaryText,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  // ---- typing
  Widget _typing(BuildContext context) {
    final q = _ctl.text.trim();
    final rows = <Widget>[];
    if (q.isEmpty) {
      if (_recent.isNotEmpty) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '最近',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '清除全部',
                  onPressed: () => _deleteRecent(null),
                  icon: Icon(
                    Icons.close,
                    size: 20,
                    color: CampusPalette.of(context).secondaryText,
                  ),
                ),
              ],
            ),
          ),
        );
        for (final r in _recent) {
          rows.add(
            Dismissible(
              key: ValueKey('search-recent-$r'),
              direction: DismissDirection.endToStart,
              onDismissed: (_) => _deleteRecent(r),
              background: ColoredBox(
                color: CampusPalette.of(context).danger,
                child: const Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(right: 24),
                    child: Icon(Icons.delete_outline, color: Colors.white),
                  ),
                ),
              ),
              child: ListTile(
                minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                horizontalTitleGap: 8,
                minLeadingWidth: 24,
                onTap: () => _submit(r),
                leading: Icon(
                  Icons.history,
                  color: CampusPalette.of(context).secondaryText,
                ),
                title: Text(
                  r,
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CampusPalette.of(context).primaryText,
                    fontSize: 15,
                  ),
                ),
                trailing: IconButton(
                  tooltip: '删除',
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: CampusPalette.of(context).secondaryText,
                  ),
                  onPressed: () => _deleteRecent(r),
                ),
              ),
            ),
          );
        }
      } else {
        rows.add(
          Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Text(
              '试着搜索帖子、昵称或群组',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).secondaryText,
                fontSize: 15,
              ),
            ),
          ),
        );
      }
    } else {
      rows.add(
        ListTile(
          minTileHeight: 48,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 8,
          minLeadingWidth: 24,
          onTap: () => _submit(q),
          leading: Icon(
            Icons.search,
            color: CampusPalette.of(context).primaryText,
          ),
          title: Text(
            '搜索「$q」',
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).primaryText,
              fontSize: 15,
            ),
          ),
        ),
      );
      for (final t
          in (widget.topics.isNotEmpty ? widget.topics : _derivedTopics())
              .where((t) => _hit(t.title, q))
              .take(3)) {
        rows.add(
          ListTile(
            minTileHeight: 48,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            horizontalTitleGap: 8,
            minLeadingWidth: 24,
            onTap: () => _submit(t.query ?? t.title),
            leading: Icon(
              Icons.trending_up,
              color: CampusPalette.of(context).secondaryText,
            ),
            title: Text(
              t.title,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: 15,
              ),
            ),
          ),
        );
      }
      final ppl = _matchPeople(q).take(5).toList();
      if (ppl.isNotEmpty)
        rows.add(
          Divider(
            height: 1,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
        );
      for (final u in ppl) {
        rows.add(_personRow(u, compact: true));
      }
      for (final g in _matchGroups(q).take(3)) {
        rows.add(_groupRow(g));
      }
    }
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _headerRow(editing: true),
          Divider(
            height: 1,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: _editing,
              child: ListView(padding: EdgeInsets.zero, children: rows),
              builder: (_, child) => Transform.translate(
                offset: Offset(0, 5 * (1 - _editing.value)),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- results
  Widget _results(BuildContext context) {
    final q = _query;
    final posts = _matchPosts(q);
    final latest = List.of(posts)
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    final top = List.of(posts)
      ..sort(
        (a, b) => (b.likes + b.reposts * 2).compareTo(a.likes + a.reposts * 2),
      );
    final media = posts.where((p) => p.hasMedia).toList();
    final ppl = _matchPeople(q);
    final grp = _matchGroups(q);

    SliverList rows<T>(
      List<T> content,
      Widget Function(T) item,
      String emptyText, {
      List<Widget> prefix = const [],
    }) {
      final count = prefix.length + content.length;
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) => count == 0
              ? _empty(emptyText)
              : (i < prefix.length
                    ? prefix[i]
                    : item(content[i - prefix.length])),
          childCount: count == 0 ? 1 : count,
        ),
      );
    }

    final topPrefix = <Widget>[
      if (ppl.isNotEmpty) ...[
        Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            '用户',
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        for (final u in ppl.take(3)) _personRow(u),
        if (ppl.length > 3)
          InkWell(
            onTap: () => _resultTabs.animateTo(2),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Text(
                '查看全部',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).blue,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        Divider(
          height: 1,
          thickness: 0.5,
          color: CampusPalette.of(context).divider,
        ),
      ],
    ];

    return _floatingScaffold(
      tabs: _tabBar(_resultTabs, _resultTabNames),
      body: TabBarView(
        controller: _resultTabs,
        children: [
          _overlapSafe(rows(top, _post, '没有找到匹配的帖子', prefix: topPrefix), 'r0'),
          _overlapSafe(rows(latest, _post, '没有找到匹配的帖子'), 'r1'),
          _overlapSafe(rows(ppl, (u) => _personRow(u), '没有找到匹配的用户'), 'r2'),
          _overlapSafe(_mediaGrid(media), 'r3'),
          _overlapSafe(rows(grp, _groupRow, '没有找到匹配的群组'), 'r4'),
        ],
      ),
    );
  }

  Widget _mediaGrid(List<SpPost> media) {
    if (media.isEmpty) return SliverToBoxAdapter(child: _empty('没有找到匹配的媒体'));
    return SliverPadding(
      padding: const EdgeInsets.all(2),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        delegate: SliverChildBuilderDelegate(
          (c, i) => GestureDetector(
            onTap: () => widget.onPostTap?.call(media[i]),
            child: SpMediaCell(post: media[i]),
          ),
          childCount: media.length,
        ),
      ),
    );
  }

  // ---- rows
  Widget _post(SpPost p) =>
      widget.postBuilder?.call(context, p) ??
      SpPostTile(
        post: p,
        onTap: widget.onPostTap == null ? null : () => widget.onPostTap!(p),
      );

  Widget _personRow(SpPerson u, {bool compact = false}) => InkWell(
    onTap: () => widget.onPersonTap?.call(u),
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpAvatar(glyph: u.glyph, file: u.avatarFile, size: compact ? 36 : 40),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        u.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                          color: CampusPalette.of(context).primaryText,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    CampusIdentityBadge(authorId: u.userId),
                  ],
                ),
                Text(
                  '@${u.handle}',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CampusPalette.of(context).secondaryText,
                    fontSize: 15,
                  ),
                ),
                if (!compact && u.bio.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    u.bio,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 15,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!compact) ...[const SizedBox(width: 8), _followButton(u)],
        ],
      ),
    ),
  );

  Widget _followButton(SpPerson u) {
    final on = u.following;
    final restricted = !on && !u.canFollow;
    final enabled = widget.onFollowToggle != null && !restricted;
    final width = (MediaQuery.textScalerOf(context).scale(14) * 3 + 32).clamp(
      84.0,
      144.0,
    );
    final button = ConstrainedBox(
      constraints: BoxConstraints(minWidth: width, minHeight: 48),
      child: ShellContact(
        enabled: enabled,
        radius: 20,
        child: TextButton(
          onPressed: enabled ? () => widget.onFollowToggle!(u) : null,
          style: TextButton.styleFrom(
            backgroundColor: on || restricted
                ? Colors.transparent
                : CampusPalette.of(context).primaryText,
            foregroundColor: on
                ? CampusPalette.of(context).primaryText
                : CampusPalette.of(context).background,
            disabledBackgroundColor: Colors.transparent,
            disabledForegroundColor: CampusPalette.of(context).secondaryText,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: StadiumBorder(
              side: on || restricted
                  ? BorderSide(color: CampusPalette.of(context).strongBorder)
                  : BorderSide.none,
            ),
            textStyle: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: restricted
              ? Text(
                  '关注',
                  style: TextStyle(
                    color: CampusPalette.of(context).secondaryText,
                  ),
                )
              : ShellStateLabel(
                  value: on ? '已关注' : '关注',
                  style: const TextStyle(),
                ),
        ),
      ),
    );
    return restricted
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            // The result row itself navigates to a profile. A disabled
            // follow affordance must not accidentally activate that row.
            onTap: () {},
            child: Tooltip(message: '当前关注受限', child: button),
          )
        : button;
  }

  Widget _groupRow(SpGroup g) => InkWell(
    onTap: () => widget.onGroupTap?.call(g),
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: ShellContact(
      radius: 12,
      scale: 1,
      feedbackInsets: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: CampusPalette.of(context).raisedSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                g.glyph,
                color: CampusPalette.of(context).primaryText,
                size: 22,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.name,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (g.isDemo) '本机示例社群',
                      if (g.joined) '${g.members} 位本机成员' else '可加入',
                      if (g.intro.isNotEmpty) g.intro,
                    ].join('  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _empty(String t) => ShellContentReveal(
    key: ValueKey(t),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: kXFont,
          fontFamilyFallback: kXFontFallback,
          color: CampusPalette.of(context).secondaryText,
          fontSize: 15,
        ),
      ),
    ),
  );
}

/// Text availability, not a periodic decoration, drives the clear glyph.
/// The parent reserves a full 48 dp target at every value. Only its 20 dp
/// ink scales/fades, using its paint colour rather than an opacity layer.
class _SearchClearAffordance extends StatelessWidget {
  const _SearchClearAffordance({
    required this.visible,
    required this.color,
    required this.reduced,
    required this.onPressed,
  });

  final bool visible, reduced;
  final Color color;
  final VoidCallback onPressed;

  Widget _ink(double amount) => Transform.scale(
    key: const Key('search-clear-scale'),
    scale: .65 + .35 * amount,
    child: Icon(Icons.cancel, color: color.withValues(alpha: amount), size: 20),
  );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !visible,
    child: IgnorePointer(
      ignoring: !visible,
      // The inert contact shell stays mounted across visibility changes.
      // IgnorePointer controls hit ownership; retaining the subtree lets
      // the glyph reverse from its current paint value, not restart.
      child: ShellContact(
        scale: .96,
        radius: 18,
        feedbackSize: const Size.square(36),
        child: IconButton(
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashRadius: 18,
          key: const Key('search-clear-target'),
          tooltip: '清除搜索',
          onPressed: visible ? onPressed : null,
          icon: reduced
              ? _ink(visible ? 1 : 0)
              : TweenAnimationBuilder<double>(
                  key: const Key('search-clear-ink'),
                  tween: Tween(begin: 0, end: visible ? 1 : 0),
                  duration: SceneMotion.feedback,
                  curve: SceneMotion.snap,
                  builder: (_, t, __) => _ink(t.clamp(0.0, 1.0)),
                ),
        ),
      ),
    ),
  );
}
