// Post composer.
//
// Exact from snapshot: classes `Composer` (+ `_ComposerState`, same library as
// the home page) and `Compose`; identifier `clearPhoto`; strings
// '附中有什么新鲜事？', '发布你的回复', '回复 @', '添加图片', '发布', '关闭',
// '仅保存在本机', '无法打开图片', '来自 '.
// `Compose` is reconstructed as the small "what's happening" prompt row shown
// at the top of the feed — its real role is inferred from the name only.

part of 'main.dart';

class Composer extends StatefulWidget {
  const Composer({super.key, this.replyTo, this.board = Forum.publicBoard, this.group});

  final Post? replyTo;
  final String board;
  final String? group;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final TextEditingController _text = TextEditingController();
  String? _photo;
  late String _board = widget.board;
  bool _busy = false;

  bool get _canPost => _text.text.trim().isNotEmpty || _photo != null;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await Forum.instance.photo();
      if (path != null && mounted) setState(() => _photo = path);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? '无法打开图片');
    } catch (_) {
      if (mounted) toast(context, '无法打开图片');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void clearPhoto() {
    final p = _photo;
    setState(() => _photo = null);
    if (p != null && !p.startsWith('assets/')) {
      // Native side copied the picture into app storage; remove our copy.
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }

  void _publish() {
    if (!_canPost) return;
    final post = Post(
      id: 'p${DateTime.now().microsecondsSinceEpoch}',
      author: Forum.me,
      body: _text.text.trim(),
      board: _board,
      group: widget.group,
      parent: widget.replyTo?.id,
      image: _photo,
      mine: true,
    );
    Forum.instance.add(post);
    Navigator.of(context).pop(post);
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.replyTo;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _canPost ? _publish : null,
              child: const Text('发布'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (reply != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 52),
              child: Text('回复 @${reply.author}',
                  style: const TextStyle(color: Color(0xFF1D9BF0))),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Avatar(name: Forum.me),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  maxLines: null,
                  minLines: 3,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 18),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: reply != null ? '发布你的回复' : '附中有什么新鲜事？',
                  ),
                ),
              ),
            ],
          ),
          if (_photo != null)
            Padding(
              padding: const EdgeInsets.only(left: 52, top: 8),
              child: Stack(
                children: [
                  photoView(_photo!),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: IconButton.filledTonal(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: clearPhoto,
                    ),
                  ),
                ],
              ),
            ),
          if (reply == null && widget.group == null)
            Padding(
              padding: const EdgeInsets.only(left: 52, top: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final b in Forum.instance.boards)
                    ChoiceChip(
                      label: Text(b),
                      selected: _board == b,
                      onSelected: (_) => setState(() => _board = b),
                    ),
                ],
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFF2F3336), width: 0.5))),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: '添加图片',
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.image_outlined, color: Color(0xFF1D9BF0)),
                onPressed: _photo == null ? _pick : null,
              ),
              const Spacer(),
              const Text('仅保存在本机', style: TextStyle(color: Color(0xFF71767B), fontSize: 12)),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// "What's happening" row at the top of the feed; opens [Composer].
class Compose extends StatelessWidget {
  const Compose({super.key, this.board = Forum.publicBoard});

  final String board;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Composer(board: board),
      )),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF2F3336), width: 0.5))),
        child: const Row(
          children: [
            Avatar(name: Forum.me),
            SizedBox(width: 12),
            Expanded(
              child: Text('附中有什么新鲜事？',
                  style: TextStyle(color: Color(0xFF71767B), fontSize: 17)),
            ),
            Icon(Icons.image_outlined, color: Color(0xFF1D9BF0)),
          ],
        ),
      ),
    );
  }
}
