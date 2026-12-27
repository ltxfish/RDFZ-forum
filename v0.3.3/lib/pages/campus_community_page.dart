import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_community_repository.dart';
import 'package:tweaxy/settings/campus_service_status_page.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

typedef CampusCommunityPostBuilder =
    Widget Function(BuildContext context, CampusCommunityPost post);
typedef CampusCommunityPostOpener =
    void Function(BuildContext context, CampusCommunityPost post);

String _message(Object error) =>
    error is CampusApiFailure ? error.message : '暂时无法完成操作，请重试。';

/// Production community route. Never imports ForumStore, the offline example
/// directory or local media paths. All displayed records are confirmed by the
/// configured authenticated service.
class CampusCommunityPage extends StatefulWidget {
  const CampusCommunityPage({
    super.key,
    this.initialDiscovery = false,
    this.postBuilder,
    this.onOpenPost,
    this.onCompose,
  });
  final bool initialDiscovery;
  final CampusCommunityPostBuilder? postBuilder;
  final CampusCommunityPostOpener? onOpenPost;
  final void Function(BuildContext context, String communityId)? onCompose;

  @override
  State<CampusCommunityPage> createState() => _CampusCommunityPageState();
}

class _CommunityListState {
  bool loading = false, loaded = false;
  int generation = 0;
  String? nextCursor, error;
  CampusCancellation? signal;
  List<CampusCommunitySummary> items = [];

  void clear() {
    signal?.cancel();
    generation++;
    signal = null;
    loading = false;
    loaded = false;
    nextCursor = error = null;
    items = [];
  }
}

class _CampusCommunityPageState extends State<CampusCommunityPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _mine = _CommunityListState(), _discover = _CommunityListState();
  late bool _isDiscovery = widget.initialDiscovery;
  CampusSessionController? _controller;
  CampusCommunityRepository? _repository;
  int _epoch = -1;
  String _submittedQuery = '';

  bool get _ready =>
      _controller?.backend.configured == true && _controller?.session != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = CampusBackendScope.maybeOf(context);
    if (!identical(current, _controller) || (current?.epoch ?? -1) != _epoch) {
      _mine.clear();
      _discover.clear();
      _controller = current;
      _epoch = current?.epoch ?? -1;
      _repository = current == null ? null : CampusCommunityRepository(current);
      _query.clear();
      _submittedQuery = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ready) _load(_isDiscovery, reset: true);
      });
    }
  }

  Future<void> _load(bool discovery, {required bool reset}) async {
    final repository = _repository;
    if (!_ready || repository == null) return;
    final state = discovery ? _discover : _mine;
    if (!reset && (state.loading || state.nextCursor == null)) return;
    final epoch = _epoch;
    final generation = ++state.generation;
    final cursor = reset ? null : state.nextCursor;
    final signal = CampusCancellation();
    state.signal?.cancel();
    setState(() {
      state.signal = signal;
      state.loading = true;
      state.error = null;
      if (reset) {
        state.items = [];
        state.loaded = false;
        state.nextCursor = null;
      }
    });
    bool current() =>
        mounted &&
        epoch == _epoch &&
        generation == state.generation &&
        identical(repository, _repository) &&
        _ready;
    try {
      final page = discovery
          ? await repository.discoverCommunities(
              query: _submittedQuery,
              cursor: cursor,
              cancellation: signal,
            )
          : await repository.myCommunities(
              cursor: cursor,
              cancellation: signal,
            );
      if (!current()) return;
      setState(() {
        final unique = <String, CampusCommunitySummary>{
          for (final item in state.items) item.id: item,
          for (final item in page.items) item.id: item,
        };
        state.items = unique.values.toList();
        state.loaded = true;
        state.nextCursor = page.nextCursor == cursor ? null : page.nextCursor;
      });
    } catch (error) {
      if (current()) {
        setState(() {
          state.error = _message(error);
          if (error is CampusApiFailure &&
              (error.kind == CampusFailureKind.forbidden ||
                  error.kind == CampusFailureKind.unauthenticated)) {
            state.items = [];
            state.loaded = false;
          }
        });
      }
    } finally {
      if (current()) {
        setState(() {
          state.loading = false;
          state.signal = null;
        });
      }
    }
  }

  void _select(bool discovery) {
    if (_isDiscovery == discovery) return;
    _focus.unfocus();
    setState(() => _isDiscovery = discovery);
    final state = discovery ? _discover : _mine;
    if (!state.loaded && !state.loading) _load(discovery, reset: true);
  }

  void _search(String value) {
    _focus.unfocus();
    _submittedQuery = value.trim();
    _load(true, reset: true);
  }

  Future<void> _open(CampusCommunitySummary item) async {
    final repository = _repository;
    if (!_ready || repository == null) return;
    _focus.unfocus();
    await Navigator.of(context).push(
      ForumMaterialPageRoute<void>(
        builder: (_) => CampusCommunityDetailPage(
          repository: repository,
          communityId: item.id,
          postBuilder: widget.postBuilder,
          onOpenPost: widget.onOpenPost,
          onCompose: widget.onCompose,
        ),
      ),
    );
    if (!mounted || !identical(repository, _repository) || !_ready) return;
    // A detail may have joined/left a community. Reconcile both lists from
    // service state rather than manufacturing membership locally.
    _mine.clear();
    _discover.clear();
    _load(_isDiscovery, reset: true);
  }

  Future<void> _create() async {
    final repository = _repository;
    if (!_ready || repository == null) return;
    final result = await Navigator.of(context).push(
      ForumMaterialPageRoute<CampusCommunitySummary>(
        builder: (_) => _CommunityEditor(repository: repository),
      ),
    );
    if (result == null ||
        !mounted ||
        !identical(repository, _repository) ||
        !_ready)
      return;
    setState(() => _isDiscovery = false);
    _mine.clear();
    _discover.clear();
    await _open(result);
  }

  @override
  void dispose() {
    _mine.clear();
    _discover.clear();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final state = _isDiscovery ? _discover : _mine;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('社群'),
        backgroundColor: p.background,
        foregroundColor: p.primaryText,
        elevation: 0,
        actions: [
          TextButton(
            key: const Key('online-community-create'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _ready ? _create : null,
            child: const Text('创建'),
          ),
        ],
      ),
      body: !_ready
          ? _ServiceUnavailable(
              configured: _controller?.backend.configured == true,
            )
          : SafeArea(
              top: false,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _SectionChoice(
                          label: '我的社群',
                          selected: !_isDiscovery,
                          onTap: () => _select(false),
                        ),
                      ),
                      Expanded(
                        child: _SectionChoice(
                          label: '发现社群',
                          selected: _isDiscovery,
                          onTap: () => _select(true),
                        ),
                      ),
                    ],
                  ),
                  Divider(height: .5, color: p.divider),
                  if (_isDiscovery)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: MotionTextField(
                              key: const Key('online-community-search'),
                              controller: _query,
                              focusNode: _focus,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(128),
                              ],
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                              ),
                              textInputAction: TextInputAction.search,
                              onSubmitted: _search,
                              decoration: _lineInput(
                                context,
                                '搜索社群',
                                hint: true,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const Key('online-community-search-submit'),
                            onPressed: () => _search(_query.text),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            child: const Text('搜索'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () => _load(_isDiscovery, reset: true),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                        children: [
                          if (state.loading && state.items.isEmpty)
                            const _WaitLine(text: '加载中'),
                          if (state.error != null)
                            _RetryLine(
                              message: state.error!,
                              onRetry: () => _load(
                                _isDiscovery,
                                reset: state.items.isEmpty,
                              ),
                            ),
                          if (state.loaded &&
                              state.items.isEmpty &&
                              !state.loading &&
                              state.error == null)
                            _QuietEmpty(
                              text: _isDiscovery ? '没有找到匹配的社群' : '还没有加入社群',
                            ),
                          for (final item in state.items)
                            _CommunityRow(item: item, onTap: () => _open(item)),
                          if (state.loading && state.items.isNotEmpty)
                            const _WaitLine(text: '加载中'),
                          if (state.nextCursor != null && !state.loading)
                            TextButton(
                              key: const Key('online-community-more'),
                              onPressed: () =>
                                  _load(_isDiscovery, reset: false),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('查看更多'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SectionChoice extends StatelessWidget {
  const _SectionChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ShellContact(
          scale: 1,
          radius: 18,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 5,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? p.primaryText : p.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 22,
                    height: 2,
                    decoration: BoxDecoration(
                      color: selected ? p.selectionAccent : Colors.transparent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommunityRow extends StatelessWidget {
  const _CommunityRow({required this.item, required this.onTap});
  final CampusCommunitySummary item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final meta = item.pending
        ? '申请中'
        : item.memberCount != null
        ? '${item.memberCount} 位成员'
        : item.joined
        ? '已加入'
        : item.permissions.canJoin
        ? '可加入'
        : null;
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: ShellContact(
            radius: 12,
            scale: 1,
            feedbackInsets: const EdgeInsets.symmetric(vertical: 3),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Mark(name: item.name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              color: p.primaryText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (item.intro.isNotEmpty)
                            Text(
                              item.intro,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: p.secondaryText,
                              ),
                            ),
                          if (meta != null)
                            Text(
                              meta,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.secondaryText,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 8),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: p.secondaryText,
                        size: 19,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Divider(height: .5, color: p.divider),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.name, this.size = 44});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: p.background,
          borderRadius: BorderRadius.circular(size * .22),
          border: Border.all(color: p.divider, width: .7),
        ),
        alignment: Alignment.center,
        child: Text(
          name.trim().isEmpty ? '社' : name.characters.first,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: size * .42,
            fontWeight: FontWeight.w600,
            color: p.primaryText,
          ),
        ),
      ),
    );
  }
}

class CampusCommunityDetailPage extends StatefulWidget {
  const CampusCommunityDetailPage({
    super.key,
    required this.repository,
    required this.communityId,
    this.postBuilder,
    this.onOpenPost,
    this.onCompose,
  });
  final CampusCommunityRepository repository;
  final String communityId;
  final CampusCommunityPostBuilder? postBuilder;
  final CampusCommunityPostOpener? onOpenPost;
  final void Function(BuildContext context, String communityId)? onCompose;

  @override
  State<CampusCommunityDetailPage> createState() =>
      _CampusCommunityDetailPageState();
}

class _CampusCommunityDetailPageState extends State<CampusCommunityDetailPage> {
  CampusCommunitySummary? _community;
  final _members = <CampusCommunityMember>[];
  final _posts = <CampusCommunityPost>[];
  String? _memberCursor, _postCursor, _error, _contentError;
  bool _detailLoading = true,
      _contentLoading = false,
      _memberTab = false,
      _privateHidden = true,
      _busy = false,
      _memberLoaded = false,
      _postLoaded = false;
  CampusCancellation? _detailSignal, _contentSignal;
  int _request = 0, _contentGeneration = 0;
  late final int _routeEpoch;
  bool get _routeCurrent =>
      mounted &&
      _repository.controller.isCurrent(_routeEpoch) &&
      _repository.controller.session != null;
  String? _joinMutation, _leaveMutation, _deleteMutation;
  CampusCommunityRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    _routeEpoch = _repository.controller.epoch;
    _repository.controller.addListener(_sessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadDetail();
    });
  }

  void _sessionChanged() {
    if (mounted && !_routeCurrent) {
      _detailSignal?.cancel();
      _request++;
      setState(() {
        _clearPrivate();
        _community = null;
        _detailLoading = false;
        _busy = false;
        _joinMutation = _leaveMutation = _deleteMutation = null;
        _error = '登录状态已更改，请返回社群列表。';
      });
    }
  }

  void _clearPrivate() {
    _contentSignal?.cancel();
    _contentGeneration++;
    _privateHidden = true;
    _members.clear();
    _posts.clear();
    _memberCursor = _postCursor = null;
    _memberLoaded = _postLoaded = false;
    _contentLoading = false;
    _contentError = null;
  }

  Future<void> _loadDetail({bool preserveError = false}) async {
    if (!_routeCurrent || _busy) return;
    final token = ++_request;
    _detailSignal?.cancel();
    final signal = CampusCancellation();
    _detailSignal = signal;
    if (!_routeCurrent) return;
    setState(() {
      _detailLoading = true;
      _clearPrivate();
      if (!preserveError) _error = null;
    });
    try {
      final g = await _repository.communityDetail(
        widget.communityId,
        cancellation: signal,
      );
      if (!_routeCurrent || token != _request) return;
      setState(() {
        _community = g;
        // A timed-out operation can have committed remotely. A subsequent
        // authoritative detail resolves that old intent; a new join/leave
        // must never reuse its already-completed idempotency key.
        final joinedAfterRequest =
            _joinMutation != null && (g.joined || g.pending);
        final leftAfterRequest =
            _leaveMutation != null && !g.joined && !g.pending;
        if (joinedAfterRequest) _joinMutation = null;
        if (leftAfterRequest) _leaveMutation = null;
        _privateHidden = !g.joined;
        if (!_repository.mayReadPosts(g) && _repository.mayReadMembers(g)) {
          _memberTab = true;
        } else if (_memberTab && !_repository.mayReadMembers(g)) {
          _memberTab = false;
        }
        if (!preserveError || joinedAfterRequest || leftAfterRequest)
          _error = null;
      });
      if (g.joined) await _loadContent(reset: true);
    } catch (error) {
      if (_routeCurrent && token == _request) {
        setState(() {
          _community = null;
          _error = _message(error);
        });
      }
    } finally {
      if (_routeCurrent && token == _request)
        setState(() => _detailLoading = false);
    }
  }

  Future<void> _loadContent({required bool reset}) async {
    final g = _community;
    final member = _memberTab;
    if (g == null || _privateHidden || _busy) return;
    if (member ? !_repository.mayReadMembers(g) : !_repository.mayReadPosts(g))
      return;
    final cursor = reset
        ? null
        : member
        ? _memberCursor
        : _postCursor;
    if (!reset && (cursor == null || _contentLoading)) return;
    final order = ++_contentGeneration;
    final signal = CampusCancellation();
    _contentSignal?.cancel();
    _contentSignal = signal;
    setState(() {
      _contentLoading = true;
      _contentError = null;
      if (reset) {
        if (member) {
          _members.clear();
          _memberCursor = null;
          _memberLoaded = false;
        } else {
          _posts.clear();
          _postCursor = null;
          _postLoaded = false;
        }
      }
    });
    bool current() =>
        mounted &&
        order == _contentGeneration &&
        identical(g, _community) &&
        !_privateHidden &&
        (member ? _repository.mayReadMembers(g) : _repository.mayReadPosts(g));
    try {
      if (member) {
        final result = await _repository.members(
          g,
          cursor: cursor,
          cancellation: signal,
        );
        if (!current()) return;
        setState(() {
          final seen = _members.map((v) => v.id).toSet();
          _members.addAll(result.items.where((v) => seen.add(v.id)));
          _memberCursor = result.nextCursor == cursor
              ? null
              : result.nextCursor;
          _memberLoaded = true;
        });
      } else {
        final result = await _repository.posts(
          g,
          cursor: cursor,
          cancellation: signal,
        );
        if (!current()) return;
        setState(() {
          final seen = _posts.map((v) => v.id).toSet();
          _posts.addAll(result.items.where((v) => seen.add(v.id)));
          _postCursor = result.nextCursor == cursor ? null : result.nextCursor;
          _postLoaded = true;
        });
      }
    } catch (error) {
      if (!_routeCurrent || order != _contentGeneration) return;
      if (error is CampusApiFailure &&
          (error.kind == CampusFailureKind.forbidden ||
              error.kind == CampusFailureKind.unauthenticated)) {
        setState(() {
          _clearPrivate();
          _community = null;
          _error = _message(error);
        });
      } else {
        setState(() => _contentError = _message(error));
      }
    } finally {
      if (_routeCurrent && order == _contentGeneration) {
        setState(() => _contentLoading = false);
      }
    }
  }

  Future<void> _join() async {
    final g = _community;
    if (_busy || g == null || !g.permissions.canJoin || g.pending) return;
    final mutation = _joinMutation ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await _repository.joinCommunity(g, mutationId: mutation);
      if (!_routeCurrent) return;
      _joinMutation = null;
      setState(() {
        _community = next;
        _privateHidden = !next.joined;
      });
    } catch (error) {
      if (_routeCurrent) setState(() => _error = _message(error));
    } finally {
      if (_routeCurrent) {
        setState(() => _busy = false);
        // A timeout may still have committed. Obtain authoritative detail.
        await _loadDetail(preserveError: true);
      }
    }
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _leave() async {
    final g = _community;
    if (_busy || g == null || !g.permissions.canLeave) return;
    if (!await _confirm('退出社群？', '退出后将无法查看社群内的帖子与成员。', '退出') ||
        !mounted ||
        !identical(g, _community))
      return;
    final mutation = _leaveMutation ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _error = null;
      _clearPrivate();
    });
    try {
      final next = await _repository.leaveCommunity(g, mutationId: mutation);
      if (!_routeCurrent) return;
      _leaveMutation = null;
      setState(() => _community = next);
    } catch (error) {
      if (_routeCurrent) setState(() => _error = _message(error));
    } finally {
      if (_routeCurrent) {
        setState(() => _busy = false);
        // Do not restore a stale roster on failure: only a new authoritative
        // detail may grant access after withdrawal is attempted.
        await _loadDetail(preserveError: true);
      }
    }
  }

  Future<void> _edit() async {
    final g = _community;
    if (_busy || g == null || !g.permissions.canUpdate) return;
    final result = await Navigator.of(context).push(
      ForumMaterialPageRoute<CampusCommunitySummary>(
        builder: (_) => _CommunityEditor(repository: _repository, community: g),
      ),
    );
    if (result != null && _routeCurrent) await _loadDetail();
  }

  Future<void> _delete() async {
    final g = _community;
    if (_busy || g == null || !g.permissions.canDelete) return;
    if (!await _confirm('删除社群？', '删除后社群将不可访问。此操作无法通过客户端撤销。', '删除') ||
        !mounted ||
        !identical(g, _community))
      return;
    final mutation = _deleteMutation ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _error = null;
      _clearPrivate();
    });
    try {
      await _repository.deleteCommunity(g, mutationId: mutation);
      if (!_routeCurrent) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (_routeCurrent) {
        setState(() {
          _busy = false;
          _error = _message(error);
        });
        await _loadDetail(preserveError: true);
      }
    }
  }

  @override
  void dispose() {
    _repository.controller.removeListener(_sessionChanged);
    _detailSignal?.cancel();
    _contentSignal?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final g = _community;
    final canPosts =
        g != null && !_privateHidden && _repository.mayReadPosts(g);
    final canMembers =
        g != null && !_privateHidden && _repository.mayReadMembers(g);
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('社群'),
        backgroundColor: p.background,
        foregroundColor: p.primaryText,
        elevation: 0,
      ),
      floatingActionButton:
          g != null &&
              canPosts &&
              g.permissions.canPost &&
              widget.onCompose != null
          ? ConstrainedBox(
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              child: FloatingActionButton(
                heroTag: null,
                tooltip: '发帖',
                backgroundColor: p.primaryText,
                foregroundColor: p.background,
                elevation: 0,
                shape: const CircleBorder(),
                onPressed: _busy
                    ? null
                    : () => widget.onCompose!(context, g.id),
                child: const Icon(Icons.add_rounded, size: 23),
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _loadDetail,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 76),
            children: [
              if (_detailLoading && g == null) const _WaitLine(text: '加载中'),
              if (_error != null)
                _RetryLine(
                  message: _error!,
                  onRetry: _busy || !_routeCurrent ? null : () => _loadDetail(),
                ),
              if (g != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Mark(name: g.name, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name,
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w600,
                              color: p.primaryText,
                            ),
                          ),
                          if (g.intro.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              g.intro,
                              style: TextStyle(
                                fontSize: 15,
                                color: p.primaryText,
                              ),
                            ),
                          ],
                          if (g.memberCount != null)
                            Text(
                              '${g.memberCount} 位成员',
                              style: TextStyle(
                                fontSize: 14,
                                color: p.secondaryText,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (g.pending)
                      Text('申请中', style: TextStyle(color: p.secondaryText)),
                    if (!g.joined &&
                        !g.pending &&
                        g.permissions.canJoin &&
                        g.listed)
                      FilledButton(
                        key: const Key('online-community-join'),
                        onPressed: _busy ? null : _join,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(_busy ? '请稍候' : '加入社群'),
                      ),
                    if (g.joined && g.permissions.canLeave)
                      TextButton(
                        key: const Key('online-community-leave'),
                        onPressed: _busy ? null : _leave,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: const Text('退出社群'),
                      ),
                    if (g.permissions.canUpdate)
                      TextButton(
                        key: const Key('online-community-edit'),
                        onPressed: _busy ? null : _edit,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: const Text('编辑'),
                      ),
                    if (g.permissions.canDelete)
                      TextButton(
                        key: const Key('online-community-delete'),
                        onPressed: _busy ? null : _delete,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: p.danger,
                        ),
                        child: const Text('删除'),
                      ),
                    if (_busy) const _WaitGlyph(),
                  ],
                ),
                if (canPosts || canMembers) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (canPosts)
                        Expanded(
                          child: _SectionChoice(
                            label: '帖子',
                            selected: !_memberTab || !canMembers,
                            onTap: () {
                              if (_memberTab) {
                                setState(() => _memberTab = false);
                                _loadContent(reset: true);
                              }
                            },
                          ),
                        ),
                      if (canMembers)
                        Expanded(
                          child: _SectionChoice(
                            label: '成员',
                            selected: _memberTab || !canPosts,
                            onTap: () {
                              if (!_memberTab) {
                                setState(() => _memberTab = true);
                                _loadContent(reset: true);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                  Divider(height: .5, color: p.divider),
                  if (_contentError != null)
                    _RetryLine(
                      message: _contentError!,
                      onRetry: () => _loadContent(reset: true),
                    ),
                  if (_contentLoading) const _WaitLine(text: '加载中'),
                  if (_memberTab && canMembers || !canPosts && canMembers) ...[
                    if (_memberLoaded &&
                        _members.isEmpty &&
                        !_contentLoading &&
                        _contentError == null)
                      const _QuietEmpty(text: '暂无成员'),
                    for (final member in _members) _MemberLine(member: member),
                    if (_memberCursor != null && !_contentLoading)
                      TextButton(
                        onPressed: () => _loadContent(reset: false),
                        child: const Text('查看更多'),
                      ),
                  ] else if (canPosts) ...[
                    if (_postLoaded &&
                        _posts.isEmpty &&
                        !_contentLoading &&
                        _contentError == null)
                      const _QuietEmpty(text: '暂无帖子'),
                    for (final post in _posts)
                      widget.postBuilder?.call(context, post) ??
                          _PostLine(
                            post: post,
                            onTap: widget.onOpenPost == null
                                ? null
                                : () => widget.onOpenPost!(context, post),
                          ),
                    if (_postCursor != null && !_contentLoading)
                      TextButton(
                        onPressed: () => _loadContent(reset: false),
                        child: const Text('查看更多'),
                      ),
                  ],
                ] else if (!g.joined && !g.pending && !_busy)
                  const _QuietEmpty(text: '加入后可查看社群内容。')
                else if (g.joined &&
                    !canPosts &&
                    !canMembers &&
                    !_busy &&
                    !_detailLoading)
                  const _QuietEmpty(text: '暂无查看权限。'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberLine extends StatelessWidget {
  const _MemberLine({required this.member});
  final CampusCommunityMember member;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final role = switch (member.membership) {
      CampusCommunityMembership.owner => '群主',
      CampusCommunityMembership.moderator => '管理员',
      _ => null,
    };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              _Mark(name: member.displayName, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.displayName,
                      style: TextStyle(fontSize: 15, color: p.primaryText),
                    ),
                    if (member.handle != null)
                      Text(
                        member.handle!,
                        style: TextStyle(fontSize: 13, color: p.secondaryText),
                      ),
                  ],
                ),
              ),
              if (role != null)
                Text(
                  role,
                  style: TextStyle(fontSize: 13, color: p.secondaryText),
                ),
            ],
          ),
        ),
        Divider(height: .5, color: p.divider),
      ],
    );
  }
}

class _PostLine extends StatelessWidget {
  const _PostLine({required this.post, this.onTap});
  final CampusCommunityPost post;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final body = post.payload['body'];
    final text = body is String ? body : '';
    return Column(
      children: [
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    color: p.primaryText,
                  ),
                ),
              ),
            ),
          )
        else if (onTap != null)
          TextButton(onPressed: onTap, child: const Text('查看帖子'))
        else
          const Text('帖子内容暂不可显示。'),
        Divider(height: .5, color: p.divider),
      ],
    );
  }
}

class _CommunityEditor extends StatefulWidget {
  const _CommunityEditor({required this.repository, this.community});
  final CampusCommunityRepository repository;
  final CampusCommunitySummary? community;
  @override
  State<_CommunityEditor> createState() => _CommunityEditorState();
}

class _CommunityEditorState extends State<_CommunityEditor> {
  late final _name = TextEditingController(text: widget.community?.name ?? '');
  late final _intro = TextEditingController(
    text: widget.community?.intro ?? '',
  );
  final _nameFocus = FocusNode(), _introFocus = FocusNode();
  late bool _listed = widget.community?.listed ?? false;
  late CampusCommunitySummary? _current = widget.community;
  bool _busy = false;
  late final int _routeEpoch;
  bool get _routeCurrent =>
      mounted &&
      widget.repository.controller.isCurrent(_routeEpoch) &&
      widget.repository.controller.session != null;
  String? _error, _mutationId;

  @override
  void initState() {
    super.initState();
    _routeEpoch = widget.repository.controller.epoch;
    widget.repository.controller.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (!mounted || _routeCurrent) return;
    _nameFocus.unfocus();
    _introFocus.unfocus();
    _name.clear();
    _intro.clear();
    setState(() {
      _current = null;
      _busy = false;
      _mutationId = null;
      _error = '登录状态已更改，请返回社群列表。';
    });
  }

  void _draftChanged() {
    if (_error != null || _mutationId != null) {
      setState(() {
        _error = null;
        _mutationId = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_busy || !_routeCurrent) return;
    final n = _name.text.trim(), i = _intro.text.trim();
    if (n.isEmpty || n.characters.length > 16) {
      setState(() => _error = '请输入 1–16 个字的社群名称。');
      _nameFocus.requestFocus();
      return;
    }
    if (i.characters.length > 4096) {
      setState(() => _error = '社群简介不得超过 4096 个字。');
      _introFocus.requestFocus();
      return;
    }
    final mutation = _mutationId ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _error = null;
    });
    _nameFocus.unfocus();
    _introFocus.unfocus();
    try {
      var current = _current;
      if (current != null && !widget.repository.isCurrent(current)) {
        final fresh = await widget.repository.communityDetail(current.id);
        if (!_routeCurrent) return;
        if (!fresh.permissions.canUpdate) {
          throw const CampusApiFailure(CampusFailureKind.forbidden);
        }
        if (fresh.name == n && fresh.intro == i && fresh.listed == _listed) {
          Navigator.of(context).pop(fresh);
          return;
        }
        if (fresh.revision != current.revision) {
          // Conflicting remote edit: retain the person's draft and require a
          // new explicit save rather than silently overwriting that version.
          setState(() {
            _current = fresh;
            _mutationId = null;
            _error = '社群资料已更新，请核对后重新保存。';
          });
          return;
        }
        current = _current = fresh;
      }
      final saved = current == null
          ? await widget.repository.createCommunity(
              name: n,
              intro: i,
              listed: _listed,
              mutationId: mutation,
            )
          : await widget.repository.updateCommunity(
              current,
              name: n,
              intro: i,
              listed: _listed,
              mutationId: mutation,
            );
      if (_routeCurrent) Navigator.of(context).pop(saved);
    } catch (error) {
      if (_routeCurrent) setState(() => _error = _message(error));
    } finally {
      if (_routeCurrent) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    widget.repository.controller.removeListener(_sessionChanged);
    _name.dispose();
    _intro.dispose();
    _nameFocus.dispose();
    _introFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final editing = widget.community != null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(
          title: Text(editing ? '编辑社群' : '创建社群'),
          backgroundColor: p.background,
          foregroundColor: p.primaryText,
          elevation: 0,
          actions: [
            TextButton(
              key: const Key('online-community-editor-submit'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _busy || !_routeCurrent ? null : _submit,
              child: Text(
                _busy
                    ? '保存中'
                    : editing
                    ? '保存'
                    : '创建',
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Center(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _name,
                  builder: (_, v, __) => _Mark(name: v.text, size: 56),
                ),
              ),
              const SizedBox(height: 18),
              MotionTextField(
                key: const Key('online-community-editor-name'),
                controller: _name,
                focusNode: _nameFocus,
                enabled: !_busy && _routeCurrent,
                maxLength: 16,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                ),
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _introFocus.requestFocus(),
                onChanged: (_) => _draftChanged(),
                decoration: _lineInput(context, '社群名称'),
              ),
              const SizedBox(height: 12),
              MotionTextField(
                key: const Key('online-community-editor-intro'),
                controller: _intro,
                focusNode: _introFocus,
                enabled: !_busy && _routeCurrent,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                ),
                onChanged: (_) => _draftChanged(),
                decoration: _lineInput(context, '社群简介（选填）'),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                key: const Key('online-community-editor-listed'),
                contentPadding: EdgeInsets.zero,
                title: const Text('在社群目录中显示'),
                subtitle: const Text('关闭后仅有权限的成员可发现'),
                value: _listed,
                onChanged: _busy || !_routeCurrent
                    ? null
                    : (v) {
                        setState(() => _listed = v);
                        _draftChanged();
                      },
              ),
              if (_busy) const _WaitLine(text: '保存中'),
              if (_error != null)
                _RetryLine(
                  message: _error!,
                  onRetry: _busy || !_routeCurrent ? null : _submit,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration _lineInput(
  BuildContext context,
  String label, {
  bool hint = false,
}) {
  final p = CampusPalette.of(context);
  return InputDecoration(
    labelText: hint ? null : label,
    hintText: hint ? label : null,
    floatingLabelBehavior: hint
        ? FloatingLabelBehavior.never
        : FloatingLabelBehavior.always,
    filled: false,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 8),
    border: UnderlineInputBorder(
      borderSide: BorderSide(color: p.strongBorder, width: .7),
    ),
    enabledBorder: UnderlineInputBorder(
      borderSide: BorderSide(color: p.strongBorder, width: .7),
    ),
    focusedBorder: UnderlineInputBorder(
      borderSide: BorderSide(color: p.selectionAccent, width: 1.2),
    ),
  );
}

class _ServiceUnavailable extends StatelessWidget {
  const _ServiceUnavailable({required this.configured});
  final bool configured;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(configured ? '请先登录。' : '服务尚未配置。', textAlign: TextAlign.center),
          if (!configured)
            TextButton(
              onPressed: () => Navigator.of(context).push(
                ForumMaterialPageRoute<void>(
                  builder: (_) => const CampusServiceStatusPage(),
                ),
              ),
              child: const Text('服务连接'),
            ),
        ],
      ),
    ),
  );
}

class _QuietEmpty extends StatelessWidget {
  const _QuietEmpty({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 15,
        color: CampusPalette.of(context).secondaryText,
      ),
    ),
  );
}

class _RetryLine extends StatelessWidget {
  const _RetryLine({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: TextStyle(
            fontSize: 14,
            color: CampusPalette.of(context).danger,
          ),
        ),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}

class _WaitGlyph extends StatelessWidget {
  const _WaitGlyph();
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? const Icon(Icons.more_horiz, size: 18)
      : SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: CampusPalette.of(context).primaryText,
          ),
        );
}

class _WaitLine extends StatelessWidget {
  const _WaitLine({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [const _WaitGlyph(), const SizedBox(width: 8), Text(text)],
      ),
    ),
  );
}
