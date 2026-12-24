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
import 'package:flutter/material.dart';

import 'sp_common.dart';
import 'sp_post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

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

class _XSearchPageState extends State<XSearchPage> with TickerProviderStateMixin {
  _Mode _mode = _Mode.explore;
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  late List<String> _recent = List.of(widget.initialRecent);
  late TabController _exploreTabs = TabController(length: 1 + widget.sections.length, vsync: this);
  late final TabController _resultTabs = TabController(length: 5, vsync: this);
  String _query = '';

  static const _resultTabNames = ['热门', '最新', '用户', '媒体', '群组'];

  @override
  void didUpdateWidget(XSearchPage old) {
    super.didUpdateWidget(old);
    if (old.sections.length != widget.sections.length) {
      _exploreTabs.dispose();
      _exploreTabs = TabController(length: 1 + widget.sections.length, vsync: this);
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    _exploreTabs.dispose();
    _resultTabs.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- actions
  void _startTyping() {
    setState(() => _mode = _Mode.typing);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _back() {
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
  }

  void _submit(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    _focus.unfocus();
    _recent.remove(q);
    _recent.insert(0, q);
    if (_recent.length > 10) _recent = _recent.sublist(0, 10);
    widget.onRecentChanged?.call(List.unmodifiable(_recent));
    setState(() {
      _query = q;
      _ctl.text = q;
      _mode = _Mode.results;
      _resultTabs.index = 0;
    });
  }

  // ---------------------------------------------------------------- matching
  bool _hit(String hay, String q) => hay.toLowerCase().contains(q.toLowerCase());

  List<SpPost> _matchPosts(String q) => widget.posts
      .where((p) => _hit(p.text, q) || _hit(p.author, q) || _hit(p.handle, q) || _hit(p.section, q))
      .toList();

  List<SpPerson> get _allPeople {
    if (widget.people.isNotEmpty) return widget.people;
    final seen = <String>{};
    return [
      for (final p in widget.posts)
        if (seen.add(p.handle)) SpPerson(name: p.author, handle: p.handle, glyph: p.glyph, verified: p.verified),
    ];
  }

  List<SpPerson> _matchPeople(String q) =>
      _allPeople.where((u) => _hit(u.name, q) || _hit(u.handle, q) || _hit(u.bio, q)).toList();

  List<SpGroup> _matchGroups(String q) => widget.groups.where((g) => _hit(g.name, q) || _hit(g.intro, q)).toList();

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
      if (n > 0) out.add(SpTopic(category: '$s · 分区', title: s, meta: '$n 帖子', query: s));
    }
    for (final g in widget.groups) {
      out.add(SpTopic(category: '本机群组', title: g.name, meta: g.members > 0 ? '${g.members} 位成员' : '', query: g.name));
    }
    return out;
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _mode == _Mode.explore,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ColoredBox(
        color: SpColors.bg,
        child: switch (_mode) {
          _Mode.explore => _explore(context),
          _Mode.typing => _typing(context),
          _Mode.results => _results(context),
        },
      ),
    );
  }

  /// Header row shared by all modes: 53dp tall like X.
  Widget _headerRow({required bool editing}) {
    final leading = _mode == _Mode.explore
        ? Semantics(
            button: true,
            label: '打开个人菜单',
            child: GestureDetector(
                onTap: widget.onAvatarTap, child: widget.avatar ?? const SpAvatar(size: 32)))
        : IconButton(
            tooltip: '返回',
            onPressed: _back,
            icon: const Icon(Icons.arrow_back, color: SpColors.text),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          );
    return SizedBox(
      height: 53,
      child: Row(
        children: [
          const SizedBox(width: 16),
          SizedBox(
            width: 40,
            child: Align(alignment: Alignment.centerLeft, child: leading),
          ),
          const SizedBox(width: 8),
          Expanded(child: _field(editing: editing)),
          if (_mode == _Mode.explore)
            IconButton(
              tooltip: '设置',
              onPressed: widget.onSettingsTap,
              icon: const Icon(Icons.settings_outlined, color: SpColors.text, size: 22),
            )
          else
            const SizedBox(width: 16),
          if (_mode == _Mode.explore) const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _field({required bool editing}) {
    final deco = BoxDecoration(
      color: editing ? SpColors.bg : SpColors.field,
      borderRadius: BorderRadius.circular(20),
      border: editing ? Border.all(color: SpColors.blue, width: 1) : null,
    );
    if (!editing) {
      return GestureDetector(
        onTap: _startTyping,
        child: Container(
          height: 40,
          decoration: deco,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              const Icon(Icons.search, size: 18, color: SpColors.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _mode == _Mode.results ? _query : '搜索帖子、昵称或群组',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _mode == _Mode.results ? SpColors.text : SpColors.muted, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      height: 40,
      decoration: deco,
      padding: const EdgeInsets.only(left: 14, right: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _ctl,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: _submit,
              onChanged: (_) => setState(() {}),
              cursorColor: SpColors.blue,
              style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '搜索帖子、昵称或群组',
                hintStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 15),
              ),
            ),
          ),
          if (_ctl.text.isNotEmpty)
            GestureDetector(
              onTap: () => setState(_ctl.clear),
              child: Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(right: 6),
                decoration: const BoxDecoration(color: SpColors.blue, shape: BoxShape.circle),
                child: const Icon(Icons.close, size: 14, color: Colors.black),
              ),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _tabBar(TabController c, List<String> names) => PreferredSize(
    preferredSize: const Size.fromHeight(49),
    child: Container(
      height: 49,
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: SpColors.divider, width: 0.5)),
      ),
      child: TabBar(
        controller: c,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        labelPadding: const EdgeInsets.symmetric(horizontal: 16),
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        indicator: const UnderlineTabIndicator(
          borderSide: BorderSide(color: SpColors.blue, width: 4),
          borderRadius: BorderRadius.all(Radius.circular(2)),
        ),
        labelColor: SpColors.text,
        unselectedLabelColor: SpColors.muted,
        labelStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w700),
        unselectedLabelStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w500),
        overlayColor: WidgetStateProperty.all(Colors.white10),
        tabs: [for (final n in names) Tab(height: 48, text: n)],
      ),
    ),
  );

  /// Floating translucent header (X: black ~85% + blur) that hides on scroll
  /// down and returns on scroll up.
  Widget _floatingScaffold({required PreferredSizeWidget tabs, required Widget body}) {
    return NestedScrollView(
      floatHeaderSlivers: true,
      headerSliverBuilder: (context, inner) => [
        SliverOverlapAbsorber(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          sliver: SliverAppBar(
            floating: true,
            snap: true,
            pinned: false,
            automaticallyImplyLeading: false,
            backgroundColor: SpColors.bg.withValues(alpha: 0.88),
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            toolbarHeight: 53,
            titleSpacing: 0,
            title: _headerRow(editing: false),
            bottom: tabs,
          ),
        ),
      ],
      body: body,
    );
  }

  Widget _overlapSafe(Widget sliverList, String storageKey) => Builder(
    builder: (context) => CustomScrollView(
      key: PageStorageKey(storageKey),
      slivers: [
        SliverOverlapInjector(handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
        sliverList,
        const SliverToBoxAdapter(child: SizedBox(height: 120)), // room under FAB / bottom bar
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
        children: [for (var i = 0; i < names.length; i++) _overlapSafe(_trendSliver(i), 'explore$i')],
      ),
    );
  }

  Widget _trendSliver(int tab) {
    final topics = _topicsFor(tab);
    final sec = tab == 0 ? null : widget.sections[tab - 1];
    final secPosts = sec == null ? const <SpPost>[] : widget.posts.where((p) => p.section == sec).toList();
    final children = <Widget>[
      if (tab == 0) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            '附中热门',
            style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
      ],
      for (final t in topics) _trendRow(t),
      if (sec != null && secPosts.isNotEmpty) ...[
        if (topics.isNotEmpty) const Divider(height: 1, thickness: 0.5, color: SpColors.divider),
        for (final p in secPosts) _post(p),
      ],
      if (topics.isEmpty && secPosts.isEmpty) _empty(sec == null ? '还没有热门内容' : '「$sec」还没有帖子'),
    ];
    return SliverList(delegate: SliverChildListDelegate(children));
  }

  Widget _trendRow(SpTopic t) => InkWell(
    onTap: () => _submit(t.query ?? t.title),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.category, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  t.title,
                  style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                if (t.meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(t.meta, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 13)),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 0, right: 8),
            child: Icon(Icons.more_vert, size: 18, color: SpColors.muted),
          ),
        ],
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
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '最近',
                    style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: '清除全部',
                  onPressed: () {
                    setState(() => _recent = []);
                    widget.onRecentChanged?.call(const []);
                  },
                  icon: const Icon(Icons.close, size: 20, color: SpColors.muted),
                ),
              ],
            ),
          ),
        );
        for (final r in _recent) {
          rows.add(
            ListTile(
              onTap: () => _submit(r),
              leading: const Icon(Icons.history, color: SpColors.muted),
              title: Text(r, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15)),
              trailing: IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.close, size: 18, color: SpColors.muted),
                onPressed: () {
                  setState(() => _recent.remove(r));
                  widget.onRecentChanged?.call(List.unmodifiable(_recent));
                },
              ),
            ),
          );
        }
      } else {
        rows.add(
          const Padding(
            padding: EdgeInsets.fromLTRB(32, 32, 32, 0),
            child: Text(
              '试着搜索帖子、昵称或群组',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 15),
            ),
          ),
        );
      }
    } else {
      rows.add(
        ListTile(
          onTap: () => _submit(q),
          leading: const Icon(Icons.search, color: SpColors.text),
          title: Text('搜索「$q」', style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15)),
        ),
      );
      for (final t
          in (widget.topics.isNotEmpty ? widget.topics : _derivedTopics()).where((t) => _hit(t.title, q)).take(3)) {
        rows.add(
          ListTile(
            onTap: () => _submit(t.query ?? t.title),
            leading: const Icon(Icons.trending_up, color: SpColors.muted),
            title: Text(t.title, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15)),
          ),
        );
      }
      final ppl = _matchPeople(q).take(5).toList();
      if (ppl.isNotEmpty) rows.add(const Divider(height: 1, thickness: 0.5, color: SpColors.divider));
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
          const Divider(height: 1, thickness: 0.5, color: SpColors.divider),
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: rows),
          ),
        ],
      ),
    );
  }

  // ---- results
  Widget _results(BuildContext context) {
    final q = _query;
    final posts = _matchPosts(q);
    final latest = List.of(posts)..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    final top = List.of(posts)..sort((a, b) => (b.likes + b.reposts * 2).compareTo(a.likes + a.reposts * 2));
    final media = posts.where((p) => p.hasMedia).toList();
    final ppl = _matchPeople(q);
    final grp = _matchGroups(q);

    SliverList list(List<Widget> c, String emptyText) =>
        SliverList(delegate: SliverChildListDelegate(c.isEmpty ? [_empty(emptyText)] : c));

    return _floatingScaffold(
      tabs: _tabBar(_resultTabs, _resultTabNames),
      body: TabBarView(
        controller: _resultTabs,
        children: [
          _overlapSafe(
            list([
              if (ppl.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    '用户',
                    style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                for (final u in ppl.take(3)) _personRow(u),
                if (ppl.length > 3)
                  InkWell(
                    onTap: () => _resultTabs.animateTo(2),
                    child: const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('查看全部', style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.blue, fontSize: 15)),
                    ),
                  ),
                const Divider(height: 1, thickness: 0.5, color: SpColors.divider),
              ],
              for (final p in top) _post(p),
            ], '没有找到匹配的帖子'),
            'r0',
          ),
          _overlapSafe(list([for (final p in latest) _post(p)], '没有找到匹配的帖子'), 'r1'),
          _overlapSafe(list([for (final u in ppl) _personRow(u)], '没有找到匹配的用户'), 'r2'),
          _overlapSafe(_mediaGrid(media), 'r3'),
          _overlapSafe(list([for (final g in grp) _groupRow(g)], '没有找到匹配的群组'), 'r4'),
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
            child: SpImage(asset: media[i].imageAsset, file: media[i].imageFile, radius: 0, aspect: 1),
          ),
          childCount: media.length,
        ),
      ),
    );
  }

  // ---- rows
  Widget _post(SpPost p) =>
      widget.postBuilder?.call(context, p) ??
      SpPostTile(post: p, onTap: widget.onPostTap == null ? null : () => widget.onPostTap!(p));

  Widget _personRow(SpPerson u, {bool compact = false}) => InkWell(
    onTap: () => widget.onPersonTap?.call(u),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpAvatar(glyph: u.glyph, size: compact ? 36 : 40),
          const SizedBox(width: 12),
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
                        style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (u.verified) const SpVerified(),
                  ],
                ),
                Text('@${u.handle}', style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 15)),
                if (!compact && u.bio.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(u.bio, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15)),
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
    return SizedBox(
      height: 32,
      child: TextButton(
        onPressed: widget.onFollowToggle == null ? null : () => widget.onFollowToggle!(u),
        style: TextButton.styleFrom(
          backgroundColor: on ? Colors.transparent : SpColors.text,
          foregroundColor: on ? SpColors.text : Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: StadiumBorder(side: on ? const BorderSide(color: SpColors.buttonBorder) : BorderSide.none),
          textStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        child: Text(on ? '已关注' : '关注'),
      ),
    );
  }

  Widget _groupRow(SpGroup g) => InkWell(
    onTap: () => widget.onGroupTap?.call(g),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: SpColors.chip, borderRadius: BorderRadius.circular(8)),
            child: Icon(g.glyph, color: SpColors.text, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.name,
                  style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text(
                  [if (g.members > 0) '群组成员 · ${g.members}', if (g.intro.isNotEmpty) g.intro].join('  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 48, 32, 48),
    child: Text(
      t,
      textAlign: TextAlign.center,
      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 15),
    ),
  );
}
