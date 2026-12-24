// X-style post detail page ("帖子") with reply list and reply composer bar.
//
// Structure (X Android thread view, dark):
//   AppBar: ← 帖子
//   Author row: avatar 40 · name ✓ / @handle · [关注] · ⋮
//   Body text 17sp, full-colour media card r16, 来自 <分区>
//   "下午1:48 · 2026年12月23日 · 8.6万 查看"
//   ─ stats row (转帖 / 喜欢次数 / 书签) ─ action row ─
//   Replies: feed-style tiles with "回复 @handle"
//   Bottom bar: 发布你的回复 field; focused → "回复 @handle" + 回复 pill.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cd_common.dart';
import 'cd_store.dart';
import 'cd_style.dart';
import 'compose_screen.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({
    super.key,
    required this.postId,
    this.focusReply = false,
  });

  final String postId;

  /// Open with the reply bar focused (tapping the reply icon in the feed).
  final bool focusReply;

  static Future<void> open(
    BuildContext context,
    String postId, {
    bool focusReply = false,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PostDetailScreen(postId: postId, focusReply: focusReply),
    ),
  );

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final TextEditingController _reply = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _reply.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
    _scroll.addListener(() {
      final s = _scroll.offset > 0.5;
      if (s != _scrolled) setState(() => _scrolled = s);
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => CdStore.markViewed(widget.postId),
    );
    if (widget.focusReply) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
  }

  @override
  void dispose() {
    _reply.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _sendReply(CdPost p) {
    final t = _reply.text.trim();
    if (t.isEmpty || t.characters.length > CdDims.charLimit) return;
    CdStore.addReply(p.id, t);
    _reply.clear();
    _focus.unfocus();
    HapticFeedback.lightImpact();
    cdToast(context, '已回复');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CdStore.listenable,
      builder: (context, _) {
        final post = CdStore.post(widget.postId);
        return Scaffold(
          backgroundColor: CdColors.bg,
          appBar: AppBar(
            backgroundColor: CdColors.bg,
            surfaceTintColor: Colors.transparent,
            foregroundColor: CdColors.text,
            elevation: 0,
            scrolledUnderElevation: 0,
            titleSpacing: 4,
            title: const Text('帖子', style: CdText.title),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(0.6),
              child: Container(
                height: 0.6,
                color: _scrolled ? CdColors.divider : Colors.transparent,
              ),
            ),
          ),
          body: post == null
              ? const Center(child: Text('这条帖子已不存在', style: CdText.muted))
              : _body(post),
        );
      },
    );
  }

  Widget _body(CdPost p) {
    final replies = CdStore.replies(p.id);
    return Column(
      children: <Widget>[
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _focus.unfocus(),
            child: ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemCount: 1 + (replies.isEmpty ? 1 : replies.length),
              itemBuilder: (c, i) {
                if (i == 0)
                  return _Header(post: p, onReply: () => _focus.requestFocus());
                if (replies.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text('还没有回复，来说点什么吧。', style: CdText.muted),
                    ),
                  );
                }
                return _ReplyTile(
                  reply: replies[i - 1],
                  parentHandle: p.author.handle,
                );
              },
            ),
          ),
        ),
        _ReplyBar(
          post: p,
          controller: _reply,
          focus: _focus,
          onSend: () => _sendReply(p),
          onExpand: () async {
            _focus.unfocus();
            await ComposeScreen.open(context, replyTo: p);
          },
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.post, required this.onReply});
  final CdPost post;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final p = post;
    final mine = p.author.isMe;
    return Padding(
      padding: const EdgeInsets.fromLTRB(CdDims.sidePad, 12, CdDims.sidePad, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CdAvatar(p.author),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            p.author.name,
                            style: CdText.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (p.author.verified) const CdVerified(),
                      ],
                    ),
                    Text(
                      '@${p.author.handle}',
                      style: CdText.muted,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!mine) _FollowButton(userId: p.author.id),
              IconButton(
                tooltip: '更多',
                onPressed: () => _more(context, p),
                icon: const Icon(
                  Icons.more_vert,
                  color: CdColors.muted,
                  size: 20,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (p.text.isNotEmpty)
            SelectableText(p.text, style: CdText.detailBody),
          if (p.image != null) ...<Widget>[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => _viewImage(context, p.image!),
              child: CdMedia(p.image!),
            ),
          ],
          if (p.board != null && p.board!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text('来自 ${p.board}', style: CdText.muted),
          ],
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              style: CdText.muted,
              children: <InlineSpan>[
                TextSpan(text: cdStamp(p.at)),
                if (p.views > 0) ...<InlineSpan>[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: cdCount(p.views),
                    style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: CdColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const TextSpan(text: ' 浏览'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _stats(p),
          const Divider(height: 1, thickness: 0.6, color: CdColors.divider),
          SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                _Act(icon: Icons.chat_bubble_outline, onTap: onReply),
                _Act(
                  icon: Icons.repeat_rounded,
                  active: p.reposted,
                  activeColor: CdColors.repost,
                  onTap: () {
                    final on = CdStore.toggleRepost(p.id);
                    if (on != null) cdToast(context, on ? '你已转发' : '已取消转发');
                  },
                ),
                _Act(
                  icon: p.liked ? Icons.favorite : Icons.favorite_border,
                  active: p.liked,
                  activeColor: CdColors.like,
                  onTap: () => CdStore.toggleLike(p.id),
                ),
                _Act(
                  icon: p.bookmarked ? Icons.bookmark : Icons.bookmark_border,
                  active: p.bookmarked,
                  activeColor: CdColors.blue,
                  onTap: () {
                    final on = CdStore.toggleBookmark(p.id);
                    if (on != null) cdToast(context, on ? '已收藏' : '已移出收藏');
                  },
                ),
                _Act(icon: Icons.ios_share, onTap: () => CdStore.share(p.id)),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 0.6, color: CdColors.divider),
        ],
      ),
    );
  }

  Widget _stats(CdPost p) {
    final items = <MapEntry<int, String>>[
      MapEntry<int, String>(p.reposts, '转发'),
      MapEntry<int, String>(p.likes, '喜欢'),
    ].where((e) => e.key > 0).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: <Widget>[
        const Divider(height: 1, thickness: 0.6, color: CdColors.divider),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Wrap(
            spacing: 20,
            runSpacing: 6,
            children: <Widget>[
              for (final e in items)
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(text: cdCount(e.key), style: CdText.stat),
                      TextSpan(
                        text: ' ${e.value}',
                        style: CdText.muted.copyWith(fontSize: 14),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static void _more(BuildContext context, CdPost p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: CdColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('帖子选项', style: CdText.title),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded, color: CdColors.text),
              title: const Text('复制文字', style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: CdColors.text)),
              onTap: () {
                Clipboard.setData(ClipboardData(text: p.text));
                Navigator.pop(c);
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share, color: CdColors.text),
              title: const Text('分享帖子', style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: CdColors.text)),
              onTap: () {
                Navigator.pop(c);
                CdStore.share(p.id);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static void _viewImage(BuildContext context, String path) {
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (c, _, __) => GestureDetector(
          onTap: () => Navigator.pop(c),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: Stack(
                children: <Widget>[
                  Center(
                    child: InteractiveViewer(
                      maxScale: 4,
                      child: CdImage(path, fit: BoxFit.contain),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(c),
                      icon: const Icon(Icons.close, color: Colors.white),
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

class _FollowButton extends StatelessWidget {
  const _FollowButton({required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context) {
    final on = CdStore.isFollowing(userId);
    return SizedBox(
      height: 32,
      child: Material(
        color: on ? Colors.transparent : CdColors.text,
        shape: StadiumBorder(
          side: on
              ? const BorderSide(color: CdColors.chipBorder)
              : BorderSide.none,
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => CdStore.toggleFollow(userId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                on ? '正在关注' : '关注',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: on ? CdColors.text : CdColors.bg,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Act extends StatelessWidget {
  const _Act({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor = CdColors.blue,
    this.label,
    this.size = 22,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final Color activeColor;
  final String? label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : CdColors.muted;
    return InkResponse(
      onTap: onTap,
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: size, color: color),
            if (label != null && label!.isNotEmpty) ...<Widget>[
              const SizedBox(width: 4),
              Text(label!, style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: color, fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReplyTile extends StatelessWidget {
  const _ReplyTile({required this.reply, required this.parentHandle});
  final CdReply reply;
  final String parentHandle;

  @override
  Widget build(BuildContext context) {
    final r = reply;
    final to = parentHandle;
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: CdColors.divider, width: 0.6)),
      ),
      padding: const EdgeInsets.fromLTRB(CdDims.sidePad, 12, CdDims.sidePad, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CdAvatar(r.author, size: CdDims.replyAvatar),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        r.author.name,
                        style: CdText.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (r.author.verified) const CdVerified(size: 15),
                    Flexible(
                      child: Text(
                        ' @${r.author.handle} · ${r.ago}',
                        style: CdText.muted,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      const TextSpan(text: '回复 ', style: CdText.muted),
                      TextSpan(
                        text: '@$to',
                        style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                          color: CdColors.blue,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(r.text, style: CdText.body),
                Row(
                  children: <Widget>[
                    _Act(
                      icon: Icons.chat_bubble_outline,
                      size: 18,
                      onTap: () {},
                    ),
                    const Spacer(),
                    _Act(
                      icon: r.liked ? Icons.favorite : Icons.favorite_border,
                      size: 18,
                      active: r.liked,
                      activeColor: CdColors.like,
                      label: cdCount(r.likes),
                      onTap: () => CdStore.toggleReplyLike(r.id),
                    ),
                    const Spacer(flex: 3),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyBar extends StatelessWidget {
  const _ReplyBar({
    required this.post,
    required this.controller,
    required this.focus,
    required this.onSend,
    required this.onExpand,
  });
  final CdPost post;
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onSend;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final open = focus.hasFocus;
    final len = controller.text.characters.length;
    final can = controller.text.trim().isNotEmpty && len <= CdDims.charLimit;
    return Container(
      decoration: const BoxDecoration(
        color: CdColors.bg,
        border: Border(top: BorderSide(color: CdColors.divider, width: 0.6)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(44, 0, 0, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          const TextSpan(text: '回复 ', style: CdText.small),
                          TextSpan(
                            text: '@${post.author.handle}',
                            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                              color: CdColors.blue,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  CdAvatar(CdStore.me, size: CdDims.barAvatar),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 38),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: open ? Colors.transparent : CdColors.field,
                        borderRadius: BorderRadius.circular(open ? 8 : 999),
                      ),
                      child: TextField(
                        controller: controller,
                        focusNode: focus,
                        maxLines: open ? 5 : 1,
                        minLines: 1,
                        cursorColor: CdColors.blue,
                        style: CdText.body,
                        textInputAction: TextInputAction.newline,
                        decoration: const InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: '发布你的回复',
                          hintStyle: CdText.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (open)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 34),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        tooltip: '全屏回复',
                        onPressed: onExpand,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.open_in_full,
                          color: CdColors.blue,
                          size: 20,
                        ),
                      ),
                      const Spacer(),
                      CdCharRing(length: len),
                      const SizedBox(width: 12),
                      CdPill(label: '回复', onTap: can ? onSend : null),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
