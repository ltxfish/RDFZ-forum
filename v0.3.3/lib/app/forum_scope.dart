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

/// Only an interactive tab subscribes to the store. On reactivation, publish
/// one refresh synchronously (before paint), so hidden state is never shown
/// stale and privacy/review changes are visible as soon as the page returns.
class RetainedForumScope extends StatefulWidget {
  const RetainedForumScope({
    super.key,
    required this.store,
    required this.active,
    required this.child,
  });
  final ForumStore store;
  final bool active;
  final Widget child;

  @override
  State<RetainedForumScope> createState() => _RetainedForumScopeState();
}

class _TabUpdates extends ChangeNotifier {
  void changed() => notifyListeners();
}

class _RetainedForumScopeState extends State<RetainedForumScope> {
  final _updates = _TabUpdates();

  @override
  void initState() {
    super.initState();
    if (widget.active) widget.store.addListener(_changed);
  }

  void _changed() => _updates.changed();

  @override
  void didUpdateWidget(RetainedForumScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active &&
        (!widget.active || oldWidget.store != widget.store)) {
      oldWidget.store.removeListener(_changed);
    }
    if (widget.active &&
        (!oldWidget.active || oldWidget.store != widget.store)) {
      widget.store.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    if (widget.active) widget.store.removeListener(_changed);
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
