import 'package:flutter/widgets.dart';

/// Local viewport geometry events, not an extra scroll controller or a
/// per-frame poll. A size-changing paragraph can move the next cached
/// attachment entirely out of view without changing ScrollPosition.pixels.
/// Consumers use the same real post-layout visibility measurement as scrolling.
class MediaGeometryViewport extends StatefulWidget {
  const MediaGeometryViewport({super.key, required this.child});
  final Widget child;

  static Listenable? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MediaGeometryScope>()?.signal;

  @override
  State<MediaGeometryViewport> createState() => _MediaGeometryViewportState();
}

class _GeometrySignal extends ChangeNotifier {
  void changed() => notifyListeners();
}

class _MediaGeometryViewportState extends State<MediaGeometryViewport> {
  final _signal = _GeometrySignal();

  @override
  void dispose() {
    _signal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _MediaGeometryScope(
    signal: _signal,
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _signal.changed();
        return false;
      },
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          // Dispatched during actual layout. Listeners only queue their
          // existing post-frame measurement; never build during layout.
          _signal.changed();
          return false;
        },
        child: widget.child,
      ),
    ),
  );
}

class _MediaGeometryScope extends InheritedWidget {
  const _MediaGeometryScope({required this.signal, required super.child});
  final Listenable signal;

  @override
  bool updateShouldNotify(_MediaGeometryScope oldWidget) =>
      !identical(oldWidget.signal, signal);
}
