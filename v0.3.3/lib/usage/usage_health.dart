import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Optional, device-local foreground time reminder. This is not account age
/// verification, a parental lock, or a server-enforced usage restriction.
const usageBudgets = <int>[0, 30, 60, 90, 120];
// The local day can be 25 hours at a daylight-saving rollback. A generous
// corruption bound is not a compliance limit and does not alter elapsed time.
const _dayMs = 172800000;

String _dayKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';
DateTime _midnight(DateTime t) => t.isUtc
    ? DateTime.utc(t.year, t.month, t.day)
    : DateTime(t.year, t.month, t.day);
DateTime _nextMidnight(DateTime t) => t.isUtc
    ? DateTime.utc(t.year, t.month, t.day + 1)
    : DateTime(t.year, t.month, t.day + 1);

@immutable
class UsageHealthRecord {
  const UsageHealthRecord({
    this.day = '',
    this.foregroundMs = 0,
    this.budgetMinutes = 0,
    this.notified = false,
  });
  final String day;
  final int foregroundMs;
  final int budgetMinutes;
  final bool notified;

  factory UsageHealthRecord.fromJson(String? raw) {
    if (raw == null) return const UsageHealthRecord();
    final value = jsonDecode(raw);
    if (value is! Map<String, dynamic> ||
        value.length != 5 ||
        value['schema'] != 1 ||
        value['day'] is! String ||
        value['foregroundMs'] is! int ||
        value['budgetMinutes'] is! int ||
        value['notified'] is! bool) {
      throw const FormatException('Invalid device usage record');
    }
    final day = value['day'] as String;
    final ms = value['foregroundMs'] as int;
    final budget = value['budgetMinutes'] as int;
    if ((day.isNotEmpty && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) ||
        ms < 0 ||
        ms > _dayMs ||
        !usageBudgets.contains(budget) ||
        (budget == 0 &&
            (ms != 0 || day.isNotEmpty || value['notified'] == true)) ||
        (budget != 0 && day.isEmpty)) {
      throw const FormatException('Invalid device usage record values');
    }
    return UsageHealthRecord(
      day: day,
      foregroundMs: ms,
      budgetMinutes: budget,
      notified: value['notified'] as bool,
    );
  }

  String toJson() => jsonEncode({
    'schema': 1,
    'day': day,
    'foregroundMs': foregroundMs,
    'budgetMinutes': budgetMinutes,
    'notified': notified,
  });
}

abstract interface class UsageHealthPersistence {
  Future<String?> read();
  Future<void> write(String record);
}

/// The app's Android runner uses a private, dedicated preferences record. No
/// network, no plugin dependency, no account or identity data involved.
class NativeUsageHealthPersistence implements UsageHealthPersistence {
  const NativeUsageHealthPersistence();
  static const _channel = MethodChannel('campus.usage.health');
  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');
  @override
  Future<void> write(String record) =>
      _channel.invokeMethod<void>('write', record);
}

/// Intended for explicit non-native embeddings and tests, never as a claim
/// that data survived process restart in that environment.
class MemoryUsageHealthPersistence implements UsageHealthPersistence {
  String? record;
  @override
  Future<String?> read() async => record;
  @override
  Future<void> write(String value) async => record = value;
}

class UsageHealthController extends ChangeNotifier {
  UsageHealthController({
    required this.persistence,
    DateTime Function()? wallNow,
    Duration Function()? elapsed,
  }) : _wallNow = wallNow ?? DateTime.now,
       _elapsed = elapsed ?? _stopwatchClock();

  static Duration Function() _stopwatchClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  final UsageHealthPersistence persistence;
  final DateTime Function() _wallNow;
  final Duration Function() _elapsed;
  UsageHealthRecord _record = const UsageHealthRecord();
  bool _ready = false, _loading = false, _disposed = false;
  bool _foreground = false, _readError = false, _writeError = false;
  bool _reminder = false;
  DateTime? _wallMark;
  Duration? _elapsedMark;
  Timer? _timer;
  Future<bool> _writeTail = Future.value(true);
  String? _lastQueued;
  int _writeRevision = 0;

  bool get ready => _ready;
  bool get loading => _loading;
  bool get readError => _readError;
  bool get writeError => _writeError;
  bool get reminderVisible => _reminder && _foreground;
  int get budgetMinutes => _record.budgetMinutes;
  Duration get today => Duration(milliseconds: _record.foregroundMs);
  bool get enabled => _ready && budgetMinutes > 0;
  @visibleForTesting
  bool get hasPendingTimer => _timer?.isActive ?? false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (_loading || _ready || _disposed) return;
    _loading = true;
    _readError = false;
    _changed();
    try {
      final raw = await persistence.read();
      if (_disposed) return;
      _record = UsageHealthRecord.fromJson(raw);
      _lastQueued = raw;
      _ready = true;
      _rollTo(_wallNow());
      _beginIfActive();
      _evaluateReminder();
      _schedule();
      // Persist a date rollover only if a real record was present/opted in.
      if (raw != null && _record.toJson() != raw) unawaited(_persist());
    } catch (_) {
      // Do not overwrite unread/invalid prior storage with a fabricated zero.
      if (!_disposed) _readError = true;
    } finally {
      _loading = false;
      _changed();
    }
  }

  void setForeground(bool foreground) {
    if (_disposed || _foreground == foreground) return;
    if (_foreground) _checkpoint(showReminder: false);
    _foreground = foreground;
    if (foreground) {
      _rollTo(_wallNow());
      _beginIfActive();
      _evaluateReminder();
      if (enabled) unawaited(_persist());
    } else {
      _elapsedMark = null;
      _wallMark = null;
    }
    _schedule();
    _changed();
  }

  void _rollTo(DateTime wall) {
    if (!_ready || budgetMinutes == 0 || _record.day == _dayKey(wall)) return;
    _record = UsageHealthRecord(
      day: _dayKey(wall),
      budgetMinutes: budgetMinutes,
    );
    _reminder = false;
  }

  void _beginIfActive() {
    if (_foreground && enabled) {
      _wallMark = _wallNow();
      _elapsedMark = _elapsed();
    } else {
      _wallMark = null;
      _elapsedMark = null;
    }
  }

  void _checkpoint({bool showReminder = true}) {
    if (!_ready || budgetMinutes == 0) return;
    final endWall = _wallNow(), endElapsed = _elapsed();
    final startWall = _wallMark, startElapsed = _elapsedMark;
    if (_foreground && startWall != null && startElapsed != null) {
      final delta = math.max(0, (endElapsed - startElapsed).inMilliseconds);
      final oldDay = _record.day;
      final newDay = _dayKey(endWall);
      var contribution = delta;
      if (oldDay != newDay) {
        // Only the current date is retained. When wall/monotonic clocks agree,
        // allocate precisely the portion after local midnight (including DST).
        final wallDelta = endWall.difference(startWall).inMilliseconds;
        if (wallDelta >= 0 && (wallDelta - delta).abs() <= 5000) {
          contribution = math.min(
            delta,
            math.max(0, endWall.difference(_midnight(endWall)).inMilliseconds),
          );
        }
        // If a user changes the wall clock, elapsed foreground time still comes
        // from Stopwatch, never from the wall jump. This is no anti-tamper lock.
        _rollTo(endWall);
      }
      _record = UsageHealthRecord(
        day: newDay,
        foregroundMs: math.min(_dayMs, _record.foregroundMs + contribution),
        budgetMinutes: budgetMinutes,
        notified: _record.notified,
      );
      _wallMark = endWall;
      _elapsedMark = endElapsed;
    } else {
      _rollTo(endWall);
    }
    if (showReminder) _evaluateReminder();
    unawaited(_persist());
  }

  void _evaluateReminder() {
    if (!_foreground ||
        !enabled ||
        _record.notified ||
        _record.foregroundMs < budgetMinutes * 60000)
      return;
    _record = UsageHealthRecord(
      day: _record.day,
      foregroundMs: _record.foregroundMs,
      budgetMinutes: budgetMinutes,
      notified: true,
    );
    _reminder = true;
  }

  void dismissReminder() {
    if (!_reminder) return;
    _reminder = false;
    _changed();
  }

  /// Turns off counting *and* erases the old aggregate; no hidden tracking.
  /// An increased budget preserves today's measured time, but creates a new
  /// reminder only if the user changed the actual target.
  Future<bool> setBudget(int minutes) async {
    if (!usageBudgets.contains(minutes)) throw ArgumentError.value(minutes);
    if (!_ready || _disposed) return false;
    _checkpoint(showReminder: false);
    if (minutes != budgetMinutes || minutes == 0) {
      _record = minutes == 0
          ? const UsageHealthRecord()
          : UsageHealthRecord(
              day: _dayKey(_wallNow()),
              foregroundMs: _record.foregroundMs,
              budgetMinutes: minutes,
            );
      _reminder = false;
    }
    _beginIfActive();
    _evaluateReminder();
    _schedule();
    _changed();
    return _persist();
  }

  /// Save retry does not change the preference or falsely reset the timer.
  Future<bool> retrySave() => _persist(force: true);
  Future<bool> clear() async {
    if (_loading || _disposed) return false;
    if (_ready) return setBudget(0);
    if (!_readError) return false;
    // An explicitly confirmed erase can recover even from malformed storage.
    _record = const UsageHealthRecord();
    _ready = true;
    _readError = false;
    _changed();
    return _persist(force: true);
  }

  Future<bool> _persist({bool force = false}) {
    if (!_ready) return Future.value(false);
    final encoded = _record.toJson();
    if (!force && !_writeError && _lastQueued == encoded) return _writeTail;
    _lastQueued = encoded;
    final revision = ++_writeRevision;
    _writeTail = _writeTail.then((_) async {
      bool success;
      try {
        await persistence.write(encoded);
        success = true;
      } catch (_) {
        success = false;
      }
      if (revision == _writeRevision && _writeError == success) {
        _writeError = !success;
        _changed();
      }
      return success;
    });
    return _writeTail;
  }

  // One coarse scheduled wake, no Ticker, no periodic background loop. The
  // threshold and midnight use an earlier wake only when necessary. A killed
  // process can lose at most the recent uncommitted foreground checkpoint.
  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_foreground || !enabled) return;
    final wall = _wallNow();
    final untilMidnight = math.max(
      1,
      _nextMidnight(wall).difference(wall).inMilliseconds,
    );
    var ms = math.min(60000, untilMidnight);
    if (!_record.notified) {
      ms = math.min(
        ms,
        math.max(1, budgetMinutes * 60000 - _record.foregroundMs),
      );
    }
    _timer = Timer(Duration(milliseconds: ms), () {
      if (_disposed || !_foreground || !enabled) return;
      _checkpoint();
      _schedule();
      _changed();
    });
  }

  @visibleForTesting
  Future<bool> checkpointForTest() {
    _checkpoint();
    _schedule();
    _changed();
    return _writeTail;
  }

  @override
  void dispose() {
    if (_foreground && enabled) _checkpoint(showReminder: false);
    _timer?.cancel();
    _timer = null;
    _disposed = true;
    super.dispose();
  }
}

/// Value identity scope: the forum root does not subscribe to minute ticks.
class UsageHealthScope extends InheritedWidget {
  const UsageHealthScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final UsageHealthController controller;
  static UsageHealthController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<UsageHealthScope>()
      ?.controller;
  @override
  bool updateShouldNotify(UsageHealthScope oldWidget) =>
      oldWidget.controller != controller;
}

/// Only Flutter's actual resumed lifecycle counts, not paused/hidden/inactive.
class UsageHealthLifecycle extends StatefulWidget {
  const UsageHealthLifecycle({
    super.key,
    required this.controller,
    required this.child,
  });
  final UsageHealthController controller;
  final Widget child;
  @override
  State<UsageHealthLifecycle> createState() => _UsageHealthLifecycleState();
}

class _UsageHealthLifecycleState extends State<UsageHealthLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Initial platform lifecycle can arrive after runApp; don't invent resumed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.setForeground(
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      );
      unawaited(widget.controller.load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      widget.controller.setForeground(state == AppLifecycleState.resumed);
  @override
  void didUpdateWidget(UsageHealthLifecycle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.setForeground(false);
      widget.controller.setForeground(
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      );
      unawaited(widget.controller.load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.setForeground(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
