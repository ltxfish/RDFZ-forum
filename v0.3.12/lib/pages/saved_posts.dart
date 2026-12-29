import 'package:flutter/material.dart';
import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';

enum _Kind {
  all('全部', Icons.bookmarks_outlined),
  photos('图片', Icons.photo_outlined),
  video('视频', Icons.play_circle_outline_rounded),
  files('文件', Icons.description_outlined),
  text('文字', Icons.notes_rounded);

  const _Kind(this.label, this.icon);
  final String label;
  final IconData icon;
  bool includes(Post p) => switch (this) {
    all => true,
    photos => p.images.isNotEmpty,
    video => p.videoFile != null,
    files => p.files.isNotEmpty,
    text => p.images.isEmpty && p.videoFile == null && p.files.isEmpty,
  };
}

enum _Order {
  original('默认顺序'),
  newest('最新发布'),
  liked('点赞最多');

  const _Order(this.label);
  final String label;
}

/// The route and the retained bottom tab both use this projection. No separate
/// saved-post cache: visibility and undo are always taken from ForumStore.
class SavedPostsPage extends StatefulWidget {
  const SavedPostsPage({super.key, this.reselect});
  final Listenable? reselect;
  @override
  State<SavedPostsPage> createState() => _SavedPostsPageState();
}

class _SavedPostsPageState extends State<SavedPostsPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  _Kind _kind = _Kind.all;
  _Order _order = _Order.original;

  @override
  void initState() {
    super.initState();
    widget.reselect?.addListener(_reselected);
  }

  @override
  void didUpdateWidget(SavedPostsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reselect != widget.reselect) {
      oldWidget.reselect?.removeListener(_reselected);
      widget.reselect?.addListener(_reselected);
    }
  }

  @override
  void dispose() {
    widget.reselect?.removeListener(_reselected);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reselected() {
    if (_scroll.hasClients && _scroll.offset.abs() > 1) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 330),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      _focus.requestFocus();
    }
  }

  void _change(VoidCallback change) {
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    setState(change);
  }

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    final p = CampusPalette.of(context);
    final all = s.bookmarks;
    final query = _text.text.trim();
    final found = query.isEmpty
        ? all
        : all.where((post) => s.matchesPost(post, query)).toList();
    final visible = found.where(_kind.includes).toList();
    if (_order != _Order.original) {
      final times = {
        for (final post in visible) post.id: postTime(post.timeLabel, post.at),
      };
      visible.sort((a, b) {
        if (_order == _Order.liked && a.likes != b.likes)
          return b.likes.compareTo(a.likes);
        final delta = times[b.id]!.compareTo(times[a.id]!);
        return delta != 0 ? delta : a.id.compareTo(b.id);
      });
    }
    final noResults = all.isNotEmpty || query.isNotEmpty || _kind != _Kind.all;
    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.reselect == null ? 2 : 16,
                3,
                6,
                2,
              ),
              child: Row(
                children: [
                  if (widget.reselect == null) const BackButton(),
                  if (widget.reselect != null) ...[
                    const FunctionMark(
                      Icons.bookmark_rounded,
                      ForumTone.sky,
                      size: 32,
                      presentation: DiscoveryMarkPresentation.ink,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      '收藏',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: p.primaryText,
                      ),
                    ),
                  ),
                  PopupMenuButton<_Order>(
                    tooltip: '排序方式',
                    initialValue: _order,
                    onSelected: (order) => _change(() => _order = order),
                    itemBuilder: (_) => [
                      for (final order in _Order.values)
                        CheckedPopupMenuItem(
                          value: order,
                          checked: order == _order,
                          child: Text(order.label),
                        ),
                    ],
                    child: ShellContact(
                      radius: 18,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            children: [
                              Text(
                                _order.label,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.selectionAccent,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                Icons.sort_rounded,
                                color: p.selectionAccent,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: LocalFilterField(
                fieldKey: const Key('bookmark-filter'),
                controller: _text,
                focus: _focus,
                hint: '搜索收藏',
                onChanged: (_) => _change(() {}),
              ),
            ),
            FilterStrip<_Kind>(
              items: [
                for (final kind in _Kind.values)
                  (
                    value: kind,
                    label: kind.label,
                    icon: kind.icon,
                    count: found.where(kind.includes).length,
                  ),
              ],
              value: _kind,
              presentation: DiscoveryFilterPresentation.paper,
              onSelect: (kind) => _change(() => _kind = kind),
            ),
            Divider(height: .5, thickness: .5, color: p.divider),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 12,
                ),
                itemCount: visible.isEmpty ? 1 : visible.length,
                itemBuilder: (ctx, i) {
                  if (visible.isEmpty) {
                    if (!noResults)
                      return const DiscoveryEmpty(
                        '我的收藏',
                        '轻触帖子下方的书签，就能收藏到这里。',
                        Icons.bookmark_outline_rounded,
                        ForumTone.sky,
                        markPresentation: DiscoveryMarkPresentation.ink,
                      );
                    return DiscoveryEmpty(
                      '没有匹配的收藏',
                      '可以换个关键词，或查看全部收藏。',
                      Icons.search_off_rounded,
                      ForumTone.violet,
                      markPresentation: DiscoveryMarkPresentation.ink,
                      action: TextButton(
                        onPressed: () => _change(() {
                          _text.clear();
                          _kind = _Kind.all;
                          _focus.unfocus();
                        }),
                        child: const Text('重置筛选'),
                      ),
                    );
                  }
                  final post = visible[i];
                  return KeyedSubtree(
                    key: ValueKey('saved-${post.id}'),
                    child: opaquePostTile(ctx, s, post),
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
