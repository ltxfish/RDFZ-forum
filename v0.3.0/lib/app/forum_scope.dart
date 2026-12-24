import 'package:flutter/widgets.dart';

import 'package:tweaxy/data/models.dart';

/// Provides the single [ForumStore] (a ChangeNotifier) to the whole tree.
/// `ForumScope.of(context)` subscribes (rebuilds on notifyListeners);
/// `ForumScope.read(context)` does not.
class ForumScope extends InheritedNotifier<ForumStore> {
  const ForumScope({super.key, required ForumStore store, required super.child})
      : super(notifier: store);

  static ForumStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ForumScope>();
    assert(scope != null, 'ForumScope not found above this context');
    return scope!.notifier!;
  }

  static ForumStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ForumScope>();
    assert(scope != null, 'ForumScope not found above this context');
    return scope!.notifier!;
  }
}

extension ForumContext on BuildContext {
  ForumStore get forum => ForumScope.of(this);
  ForumStore get forumRead => ForumScope.read(this);
}
