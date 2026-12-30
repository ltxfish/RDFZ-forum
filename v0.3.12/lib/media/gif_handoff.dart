import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

typedef GifOpeningSnapshot = ({
  ui.Image image,
  int frameIndex,
  String sourceKey,
  bool playing,
});

/// Only move an idle, already native-sized codec with its one ready successor.
/// There is never an in-flight getNextFrame() or a timer in this parcel.
typedef GifPlayback = ({
  ui.Codec codec,
  ui.FrameInfo next,
  int index,
  int loops,
  Duration deadline,
});

abstract interface class GifFrameOwner {
  GifOpeningSnapshot? snapshot({bool departing = false});
  GifPlayback? takePlayback();
  void restorePlayback(GifOpeningSnapshot frame, GifFrameOwner sender);
}

/// A mounted anchor can capture exactly its current owned GIF frame on an
/// explicit image tap. No global pixel cache or extra frame-tick clone.
class GifCaptureController {
  GifFrameOwner? _owner;

  void bind(GifFrameOwner owner) {
    _owner = owner;
  }

  void unbind(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
  }

  GifOpeningSnapshot? capture() {
    try {
      return _owner?.snapshot();
    } catch (_) {
      return null;
    }
  }
}

class GifCaptureScope extends InheritedWidget {
  const GifCaptureScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final GifCaptureController controller;
  static GifCaptureController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GifCaptureScope>()?.controller;
  @override
  bool updateShouldNotify(GifCaptureScope oldWidget) =>
      !identical(oldWidget.controller, controller);
}

/// Scoped to one navigation. A detail Hero only needs the image. The single
/// GIF viewer can also take over playback, without re-reading frames 0..n.
class GifFrameHandoff extends ValueNotifier<ui.Image?>
    with WidgetsBindingObserver {
  GifFrameHandoff(GifOpeningSnapshot captured, {GifCaptureController? anchor})
    : frameIndex = captured.frameIndex,
      playing = captured.playing,
      sourceKey = captured.sourceKey,
      _anchor = anchor,
      super(captured.image);
  final int frameIndex;
  final bool playing;
  final String sourceKey;
  final GifCaptureController? _anchor;
  final viewer = GifCaptureController();
  GifPlayback? _pending;

  void beginViewer() {
    if (value != null && playing && _claimed) {
      _pending = _anchor?._owner?.takePlayback();
    }
  }

  GifPlayback? takePlayback(String key) {
    if (key != sourceKey || value == null) return null;
    final ready = _pending;
    _pending = null;
    return ready;
  }

  // Called only for a committed pop. A cancelled swipe never moves playback.
  void finishViewer() {
    final sender = viewer._owner, target = _anchor?._owner;
    if (_closed || !playing || sender == null || target == null) return;
    final frame = sender.snapshot(departing: true);
    if (frame == null) return;
    try {
      if (frame.sourceKey == sourceKey) target.restorePlayback(frame, sender);
    } finally {
      frame.image.dispose();
    }
  }

  bool _claimed = false, _closed = false;
  bool get claimed => _claimed;
  bool claim() {
    if (_closed || _claimed || value == null) return false;
    _claimed = true;
    WidgetsBinding.instance.addObserver(this);
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) clear();
    return true;
  }

  void clear() {
    if (_closed) return;
    _pending?.next.image.dispose();
    _pending?.codec.dispose();
    _pending = null;
    final image = value;
    if (image == null) return;
    value = null;
    image.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) clear();
  }

  @override
  void dispose() {
    if (_closed) return;
    if (_claimed) WidgetsBinding.instance.removeObserver(this);
    clear();
    _closed = true;
    super.dispose();
  }
}
