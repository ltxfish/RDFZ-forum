import 'package:flutter/widgets.dart';

import 'package:tweaxy/data/models.dart';

/// Provides the same store to routes and retained tabs. A tab may use a gated
/// notification signal without changing the authoritative store or read access.
class ForumScope extends InheritedNotifier<Listenable> {
  const ForumScope({
    super.key,
    required this.store,
    Listenable? updates,
    required super.child,
  }) : super(notifier: updates ?? store);

  final ForumStore store;

  static ForumStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ForumScope>();
    assert(scope != null, 'ForumScope not found above this context');
    return scope!.store;
  }

  static ForumStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ForumScope>();
    assert(scope != null, 'ForumScope not found above this context');
    return scope!.store;
  }

  @override
  bool updateShouldNotify(ForumScope oldWidget) =>
      oldWidget.store != store || super.updateShouldNotify(oldWidget);
}

/// An interactive or actually visible covered tab observes the store. On
/// return, publish a synchronous update before paint if anything changed
/// while it was hidden. Visible drawer underlays must obey revocation even
/// though they cannot yet be focused, touched, announced, or play media.
class RetainedForumScope extends StatefulWidget {
  const RetainedForumScope({
    super.key,
    required this.store,
    required this.active,
    this.observeCovered = false,
    required this.child,
  });
  final ForumStore store;
  final bool active;
  final bool observeCovered;
  bool get observesStore => active || observeCovered;
  final Widget child;

  @override
  State<RetainedForumScope> createState() => _RetainedForumScopeState();
}

class _TabUpdates extends ChangeNotifier {
  void changed() => notifyListeners();
}

class _RetainedForumScopeState extends State<RetainedForumScope> {
  final _updates = _TabUpdates();
  late int _seen;

  @override
  void initState() {
    super.initState();
    _seen = widget.store.changeRevision;
    if (widget.observesStore) widget.store.addListener(_changed);
  }

  void _changed() {
    // While the compact tab is exposed beneath a moving page, its options
    // menu resolves the latest view count on demand. Keep all content and
    // permission notifications synchronous, including nested notifications.
    if (!widget.active &&
        widget.observeCovered &&
        widget.store.onlyViewChangedSince(_seen)) {
      _seen = widget.store.changeRevision;
      return;
    }
    _seen = widget.store.changeRevision;
    _updates.changed();
  }

  @override
  void didUpdateWidget(RetainedForumScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.observesStore &&
        (!widget.observesStore || oldWidget.store != widget.store)) {
      oldWidget.store.removeListener(_changed);
    }
    if (widget.observesStore &&
        (!oldWidget.observesStore || oldWidget.store != widget.store)) {
      widget.store.addListener(_changed);
      if (oldWidget.store != widget.store) {
        _seen = widget.store.changeRevision;
        _updates.changed();
      } else if (_seen != widget.store.changeRevision) {
        _changed();
      }
    }
  }

  @override
  void dispose() {
    if (widget.observesStore) widget.store.removeListener(_changed);
    _updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ForumScope(store: widget.store, updates: _updates, child: widget.child);
}

extension ForumContext on BuildContext {
  ForumStore get forum => ForumScope.of(this);
  ForumStore get forumRead => ForumScope.read(this);
}
