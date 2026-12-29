import 'package:tweaxy/media/media_contact.dart';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/media_hero.dart';

class IndexedPhotoTag {
  const IndexedPhotoTag(this.index, this.tags);
  final int index;
  final List<PhotoHeroTag> tags;
  PhotoHeroTag get tag => tags[index];
}

class ForumPhotoMosaic extends StatefulWidget {
  const ForumPhotoMosaic({
    super.key,
    required this.sources,
    required this.onOpen,
    this.radius = 14,
    this.maxHeight = 320,
    this.firstTag,
    this.authorityFor,
  });
  final List<String> sources;
  final void Function(int, Object) onOpen;
  final double radius, maxHeight;
  final PhotoHeroTag? firstTag;
  final MediaPhotoAuthority? Function(String source)? authorityFor;
  @override
  State<ForumPhotoMosaic> createState() => _MosaicState();
}

class _MosaicState extends State<ForumPhotoMosaic> {
  late List<PhotoHeroTag> _tags;
  void _setup() {
    _tags = [
      for (var i = 0; i < math.min(4, widget.sources.length); i++)
        if (i == 0 &&
            widget.firstTag?.source == localMediaProvider(widget.sources[i]))
          widget.firstTag!
        else
          PhotoHeroTag(localMediaProvider(widget.sources[i])),
    ];
  }

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(ForumPhotoMosaic old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.sources, widget.sources) ||
        old.firstTag != widget.firstTag)
      _setup();
  }

  Widget _image(int i) => Semantics(
    button: true,
    label: '查看第 ${i + 1} 张，共 ${_tags.length} 张',
    child: MediaPhotoAnchor(
      image: _tags[i].source,
      sharedTag: _tags[i],
      seedThumbnail: true,
      authority: widget.authorityFor?.call(widget.sources[i]),
      radius: 0,
      onOpen: (_) =>
          widget.onOpen(i, IndexedPhotoTag(i, List.unmodifiable(_tags))),
      child: SizedBox.expand(
        child: BoundedPhoto(
          image: _tags[i].source,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              const Center(child: Icon(Icons.broken_image_outlined)),
        ),
      ),
    ),
  );
  Widget _pair(int a, int b, {bool vertical = false}) => Flex(
    direction: vertical ? Axis.vertical : Axis.horizontal,
    children: [
      Expanded(child: _image(a)),
      vertical ? const SizedBox(height: 2) : const SizedBox(width: 2),
      Expanded(child: _image(b)),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (_tags.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, c) {
        final w = c.maxWidth.isFinite
            ? c.maxWidth
            : MediaQuery.sizeOf(context).width;
        final h = math.min(
          widget.maxHeight,
          w * (_tags.length == 2 ? .66 : .82),
        );
        final child = switch (_tags.length) {
          1 => _image(0),
          2 => _pair(0, 1),
          3 => Row(
            children: [
              Expanded(flex: 2, child: _image(0)),
              const SizedBox(width: 2),
              Expanded(child: _pair(1, 2, vertical: true)),
            ],
          ),
          _ => Column(
            children: [
              Expanded(child: _pair(0, 1)),
              const SizedBox(height: 2),
              Expanded(child: _pair(2, 3)),
            ],
          ),
        };
        return SizedBox(
          width: w,
          height: h,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class ForumPhotoDraft extends StatelessWidget {
  const ForumPhotoDraft({
    super.key,
    required this.sources,
    required this.onRemove,
    required this.onReorder,
    required this.onAdd,
    this.enabled = true,
  });
  final List<String> sources;
  final ValueChanged<int> onRemove;
  final ReorderCallback onReorder;
  final VoidCallback onAdd;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 112,
      child: Row(
        children: [
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              buildDefaultDragHandles: false,
              itemCount: sources.length,
              onReorder: (a, b) {
                if (enabled) onReorder(a, b);
              },
              proxyDecorator: (child, index, a) =>
                  MediaQuery.disableAnimationsOf(context)
                  ? child
                  : Material(
                      color: Colors.transparent,
                      child: ScaleTransition(
                        scale: Tween(begin: 1.0, end: 1.035).animate(a),
                        child: child,
                      ),
                    ),
              itemBuilder: (ctx, i) => Padding(
                key: ValueKey(sources[i]),
                padding: const EdgeInsets.only(right: 6),
                child: ReorderableDelayedDragStartListener(
                  index: i,
                  enabled: enabled,
                  child: SizedBox(
                    width: 100,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: BoundedPhoto(
                            image: localMediaProvider(sources[i]),
                            fit: BoxFit.cover,
                            loadingPlaceholder:
                                const AttachmentPreviewPlaceholder(
                                  compact: true,
                                ),
                            errorBuilder: (_, __, ___) =>
                                const AttachmentPreviewPlaceholder(
                                  compact: true,
                                  failed: true,
                                ),
                          ),
                        ),
                        Positioned(
                          top: 3,
                          right: 3,
                          child: MediaIconContact(
                            tooltip: '移除第 ${i + 1} 张图片',
                            onPressed: enabled ? () => onRemove(i) : null,
                            onMedia: true,
                            disc: const Color(0xad000000),
                            icon: const Icon(Icons.close_rounded, size: 17),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (sources.length < 4)
            MediaIconContact(
              tooltip: '继续添加图片',
              onPressed: enabled ? onAdd : null,
              icon: const Icon(Icons.add_photo_alternate_outlined),
            ),
        ],
      ),
    );
  }
}
