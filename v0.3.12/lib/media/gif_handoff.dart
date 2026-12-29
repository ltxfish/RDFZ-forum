import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

typedef GifOpeningSnapshot = ({ui.Image image, int frameIndex});

/// A mounted anchor can capture exactly its current owned GIF frame on an
/// explicit image tap. No global pixel cache or extra frame-tick clone.
class GifCaptureController {
  Object? _owner;
  GifOpeningSnapshot? Function()? _snapshot;

  void bind(Object owner, GifOpeningSnapshot? Function() capture) {
    _owner = owner;
    _snapshot = capture;
  }

  void unbind(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _snapshot = null;
  }

  GifOpeningSnapshot? capture() {
    try {
      return _snapshot?.call();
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

/// The cloned image handle belongs only to this single actual viewer trip.
/// It is neither a decoder nor retained history. Permission loss, background,
/// another page or route completion clears it; real pixels replace it.
class GifFrameHandoff extends ValueNotifier<ui.Image?>
    with WidgetsBindingObserver {
  GifFrameHandoff(GifOpeningSnapshot captured)
    : frameIndex = captured.frameIndex,
      super(captured.image);
  final int frameIndex;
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
