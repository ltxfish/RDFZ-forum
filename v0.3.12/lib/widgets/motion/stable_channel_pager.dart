import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

/// One public TabController contract for this pager, with one animation
/// clock. Ordinary index/offset/animateTo use the same native timing and
/// listener semantics. When a finger takes a temporary physical slot map,
/// its real logical position owns that clock until the native scroll settles.
/// No shadow timeline or second indicator animator.
class StableChannelTabController extends ChangeNotifier
    implements TabController {
  StableChannelTabController({
    required this.length,
    required int initialIndex,
    required TickerProvider vsync,
    required this.animationDuration,
  }) : assert(length > 0),
       assert(initialIndex >= 0 && initialIndex < length),
       _index = initialIndex,
       _previous = initialIndex,
       _clock = AnimationController.unbounded(
         vsync: vsync,
         value: initialIndex.toDouble(),
       );

  @override
  final int length;
  @override
  final Duration animationDuration;
  int _index, _previous;
  AnimationController? _clock;
  int _epoch = 0;
  bool _changing = false, _mappedPointer = false;
  bool get ownsMappedPointer => _mappedPointer;

  @override
  int get index => _index;
  @override
  int get previousIndex => _previous;
  @override
  bool get indexIsChanging => _changing;
  @override
  Animation<double>? get animation => _clock?.view;

  @override
  set index(int value) => _select(value);
  @override
  double get offset => _clock!.value - _index;
  @override
  set offset(double value) {
    assert(value >= -1 && value <= 1 && !_changing);
    if (value != offset) _clock!.value = _index + value;
  }

  @override
  void animateTo(int value, {Duration? duration, Curve curve = Curves.ease}) =>
      _select(value, duration: duration ?? animationDuration, curve: curve);

  void _select(int value, {Duration? duration, Curve curve = Curves.ease}) {
    assert(value >= 0 && value < length);
    if (value == _index && !_mappedPointer || length < 2) return;
    final epoch = ++_epoch;
    _mappedPointer = false;
    if (value != _index) {
      _previous = _index;
      _index = value;
    }
    _changing = true;
    if (duration != null && duration > Duration.zero) {
      notifyListeners();
      _clock!
          .animateTo(value.toDouble(), duration: duration, curve: curve)
          .whenCompleteOrCancel(() {
            if (_clock == null || epoch != _epoch) return;
            _changing = false;
            notifyListeners();
          });
    } else {
      _clock!.value = value.toDouble();
      _changing = false;
      notifyListeners();
    }
  }

  void beginMappedPointer(double logicalPosition) {
    if (!_mappedPointer) {
      ++_epoch;
      _clock!.stop();
      _mappedPointer = true;
      _changing = true;
      _clock!.value = logicalPosition;
      notifyListeners();
    } else {
      _clock!.value = logicalPosition;
    }
  }

  void followMappedPointer(
    double logicalPosition, {
    required int low,
    required int high,
    required bool forward,
  }) {
    assert(_mappedPointer);
    // If the real finger travels beyond the original two-panel segment,
    // the new two actual endpoints become the live indicator pair as well.
    final changedPair =
        low != high &&
        !((low == _index && high == _previous) ||
            (high == _index && low == _previous));
    if (changedPair) {
      _previous = forward ? low : high;
      _index = forward ? high : low;
    }
    _clock!.value = logicalPosition;
    if (changedPair) notifyListeners();
  }

  void finishMappedPointer(int selected) {
    assert(_mappedPointer);
    ++_epoch;
    _mappedPointer = false;
    _changing = true;
    if (selected != _index) {
      _previous = _index;
      _index = selected;
    }
    // ScrollEnd is the native page's actual endpoint, not a guessed time.
    _clock!.value = selected.toDouble();
    _changing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    ++_epoch;
    _clock?.dispose();
    _clock = null;
    super.dispose();
  }
}

/// A PageView for the forum's stable-ID channel roster. It retains the native
/// page snapping, drag arena, child lifetime and TabController semantics.
///
/// A non-neighbour programmatic turn needs two adjacent physical slots to
/// show only its actual source and target. Keep that mapping until the latest
/// accepted turn finishes. A second tap can then reverse the same two mounted
/// panels instead of swapping an already-swapped list and briefly displaying
/// a third channel. Every settle belongs to the operation that started it.
class StableChannelPager extends StatefulWidget {
  const StableChannelPager({
    super.key,
    required this.controller,
    required this.children,
  });
  final TabController controller;
  final List<Widget> children;

  @override
  State<StableChannelPager> createState() => _StableChannelPagerState();
}

class _StableChannelPagerState extends State<StableChannelPager> {
  late final PageController _pages;
  late List<int> _order;
  late int _target;
  int _ticket = 0;
  bool _programmatic = false;
  bool _syncing = false;
  bool _gestureOwned = false;
  double? _lastMappedPage;

  TabController get _tabs => widget.controller;
  StableChannelTabController? get _stable => _tabs is StableChannelTabController
      ? _tabs as StableChannelTabController
      : null;
  List<int> get _natural =>
      List<int>.generate(widget.children.length, (i) => i);
  bool get _isNatural {
    for (int i = 0; i < _order.length; i++) {
      if (_order[i] != i) return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    assert(widget.children.length == _tabs.length);
    _order = _natural;
    _target = _tabs.index;
    _pages = PageController(initialPage: _target);
    _listen(_tabs);
  }

  void _listen(TabController tabs) {
    tabs.addListener(_selectionChanged);
    tabs.animation?.addListener(_selectionChanged);
  }

  void _unlisten(TabController tabs) {
    tabs.removeListener(_selectionChanged);
    tabs.animation?.removeListener(_selectionChanged);
  }

  @override
  void didUpdateWidget(covariant StableChannelPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(widget.children.length == _tabs.length);
    if (oldWidget.controller != _tabs) {
      // The real scope roster or motion policy changed. No pending old
      // membership/page identity may survive the new authorized controller.
      _unlisten(oldWidget.controller);
      _ticket++;
      _programmatic = false;
      _gestureOwned = false;
      _lastMappedPage = null;
      _order = _natural;
      _target = _tabs.index;
      if (_pages.hasClients) _jump(_target.toDouble());
      _listen(_tabs);
    }
  }

  @override
  void dispose() {
    _ticket++;
    _unlisten(_tabs);
    _pages.dispose();
    super.dispose();
  }

  void _jump(double page) {
    if (!_pages.hasClients) return;
    final prior = _syncing;
    _syncing = true;
    try {
      if ((page - page.round()).abs() < .00001) {
        _pages.jumpToPage(page.round());
      } else {
        // Viewport fraction remains exactly one. When reserving a different
        // pair of physical slots, retain the actual painted page fraction.
        _pages.jumpTo(
          _pages.position.minScrollExtent +
              page * _pages.position.viewportDimension,
        );
      }
    } finally {
      _syncing = prior;
    }
  }

  void _selectionChanged() {
    if (!mounted || _syncing || !_pages.hasClients) return;
    if (_tabs.index == _target) {
      // Genuine reselect while the native finger holds a mapped pair:
      // its accepted real tab command may keep the logical index but resume
      // a programmatic turn from the physically painted position.
      if (_gestureOwned &&
          _stable != null &&
          !_stable!.ownsMappedPointer &&
          _tabs.indexIsChanging) {
        _drive(_target, _target);
      }
      return;
    }
    final previousTarget = _target;
    _target = _tabs.index;
    _drive(previousTarget, _target);
  }

  void _drive(int previousTarget, int logicalTarget) {
    final ticket = ++_ticket;
    final wasTurning = _programmatic || _gestureOwned;
    _programmatic = true;
    _gestureOwned = false;
    _lastMappedPage = null;
    final duration = _tabs.animationDuration;
    if (duration == Duration.zero) {
      _finish(ticket, logicalTarget);
      return;
    }
    final last = _order.length - 1;
    final at = (_pages.page ?? _target.toDouble()).clamp(0.0, last.toDouble());
    final nearest = at.round();
    final exact = (at - nearest).abs() < .00001;
    final low = exact ? nearest : at.floor();
    final high = exact ? nearest : at.ceil();
    var physicalTarget = _order.indexOf(logicalTarget);
    if (physicalTarget < 0) return;

    if (!wasTurning &&
        exact &&
        _isNatural &&
        (physicalTarget - low).abs() > 1) {
      // Initial non-neighbour turn: just the two real endpoints, as with
      // the native adjacent-page warp, with a stable identity arrangement.
      final adjacent = physicalTarget > low
          ? physicalTarget - 1
          : physicalTarget + 1;
      final next = List<int>.of(_order);
      next[low] = _order[adjacent];
      next[adjacent] = _order[low];
      setState(() => _order = next);
      _jump(adjacent.toDouble());
    } else if (physicalTarget < low || physicalTarget > high) {
      // An actual third selection during a turn may need a neighbouring
      // slot. Do not disturb either currently painted endpoint or its
      // fraction. If the pair is at an edge, move the entire pair intact.
      if ((physicalTarget - low).abs() > 1 &&
              (physicalTarget - high).abs() > 1 ||
          wasTurning && physicalTarget != low && physicalTarget != high) {
        final direction = logicalTarget > previousTarget ? 1 : -1;
        final shift = direction > 0 && high == last
            ? -1
            : direction < 0 && low == 0
            ? 1
            : 0;
        final movedLow = low + shift;
        final movedHigh = high + shift;
        physicalTarget = direction > 0 ? movedHigh + 1 : movedLow - 1;
        final fixed = <int, int>{
          movedLow: _order[low],
          movedHigh: _order[high],
          physicalTarget: logicalTarget,
        };
        final remaining = _order
            .where((id) => !fixed.values.contains(id))
            .iterator;
        final next = List<int>.generate(_order.length, (i) {
          if (fixed.containsKey(i)) return fixed[i]!;
          remaining.moveNext();
          return remaining.current;
        });
        setState(() => _order = next);
        if (shift != 0) _jump(at + shift);
      }
    }
    // For a reversal to either live physical endpoint, neither the existing
    // element nor its actual position is replaced. The previous future may
    // complete on cancellation, but its ticket is now inert.
    unawaited(
      _pages
          .animateToPage(physicalTarget, duration: duration, curve: Curves.ease)
          .then((_) {
            if (!mounted || ticket != _ticket || _gestureOwned) return;
            // A real pointer hold can cancel DrivenScrollActivity before the
            // ScrollStartNotification carrying dragDetails. Its Future can
            // complete even though it has NOT arrived. Keep the live map;
            // the native finger or ballistic scroll now owns the position.
            if (_pages.hasClients &&
                (_pages.page! - physicalTarget).abs() > .001) {
              _programmatic = false;
              _gestureOwned = true;
              _beginMappedGrab();
              return;
            }
            _finish(ticket, logicalTarget);
          }),
    );
  }

  void _finish(int ticket, int selected) {
    if (!mounted || ticket != _ticket) return;
    _programmatic = false;
    if (!_isNatural) setState(() => _order = _natural);
    // The selected real child remains the same keyed element while its
    // physical slot is restored. Both updates happen before the next paint.
    if (_pages.hasClients && (_pages.page! - selected).abs() > .00001)
      _jump(selected.toDouble());
  }

  double _logicalPosition(double page) {
    final index = page.floor().clamp(0, _order.length - 1);
    final next = page.ceil().clamp(0, _order.length - 1);
    return _order[index] +
        (_order[next] - _order[index]) * (page - index).clamp(0.0, 1.0);
  }

  void _beginMappedGrab() {
    final owner = _stable;
    if (_isNatural || owner == null || !_pages.hasClients) return;
    final page = _pages.page!.clamp(0.0, (_order.length - 1).toDouble());
    _lastMappedPage = page;
    owner.beginMappedPointer(_logicalPosition(page));
  }

  void _followMappedGrab(double page) {
    final owner = _stable!;
    final low = page.floor().clamp(0, _order.length - 1);
    final high = page.ceil().clamp(0, _order.length - 1);
    owner.followMappedPointer(
      _logicalPosition(page),
      low: _order[low],
      high: _order[high],
      forward: page >= (_lastMappedPage ?? page),
    );
    _target = owner.index;
    _lastMappedPage = page;
  }

  // Native drag owns scroll position. A cancelled programmatic future must
  // not restore an old map while the user's actual finger is still moving.
  bool _scroll(ScrollNotification event) {
    if (event.depth != 0 || _syncing || !_pages.hasClients) return false;
    if (event is ScrollStartNotification && event.dragDetails != null) {
      if (_programmatic) _ticket++;
      _programmatic = false;
      _gestureOwned = true;
      _beginMappedGrab();
    }
    if (_programmatic || !_gestureOwned) return false;
    final page = _pages.page!.clamp(0.0, (_order.length - 1).toDouble());
    final prior = _syncing;
    _syncing = true;
    try {
      if (event is ScrollUpdateNotification &&
          _stable?.ownsMappedPointer == true) {
        _followMappedGrab(page);
      } else if (event is ScrollUpdateNotification && !_tabs.indexIsChanging) {
        final logical = _logicalPosition(page);
        if ((logical - _tabs.index).abs() > 1) {
          _target = _order[page.round()];
          _tabs.index = _target;
        }
        _tabs.offset = (logical - _tabs.index).clamp(-1.0, 1.0);
      } else if (event is ScrollEndNotification) {
        final selected = _order[page.round()];
        _target = selected;
        _gestureOwned = false;
        final mapped = _stable?.ownsMappedPointer == true;
        _lastMappedPage = null;
        _finish(_ticket, selected);
        if (mapped) {
          _stable!.finishMappedPointer(selected);
        } else {
          _tabs.index = selected;
          if (!_tabs.indexIsChanging) _tabs.offset = 0;
        }
      }
    } finally {
      _syncing = prior;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: PageView(
          controller: _pages,
          // Match the original forum TabBarView's native paging physics.
          physics: const PageScrollPhysics().applyTo(
            const ClampingScrollPhysics(),
          ),
          children: [
            for (final i in _order)
              Semantics(
                key: ValueKey(widget.children[i].key ?? i),
                role: SemanticsRole.tabPanel,
                child: widget.children[i],
              ),
          ],
        ),
      );
}
