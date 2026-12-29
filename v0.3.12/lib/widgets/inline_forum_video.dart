import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/media/media_geometry_scope.dart';
import 'package:tweaxy/media/video_seek_gesture.dart';
import 'package:tweaxy/widgets/video_post_actions.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable, Uint8List;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/media_state_glyph.dart';
import 'package:flutter/rendering.dart';

/// A local attachment only. No remote/fallback URL or preloading of unseen media.
abstract interface class ForumPlaybackDriver {
  Future<void> initialize();
  Future<void> setMuted(bool muted);
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
  double get aspectRatio;
  Widget surface();
}

abstract interface class ForumPlaybackPosition {
  Duration get position;
  Future<void> seekTo(Duration position);
}

@immutable
class ForumVideoStatus {
  const ForumVideoStatus({
    this.duration = Duration.zero,
    this.position = Duration.zero,
    this.buffered = Duration.zero,
    this.buffering = false,
    this.playing = false,
    this.error = false,
    this.completed = false,
  });
  final Duration duration, position, buffered;
  final bool buffering, playing, error, completed;

  // Native controllers also notify for fields that the forum does not draw.
  // A byte-for-byte unchanged public status must not invalidate a view.
  @override
  bool operator ==(Object other) =>
      other is ForumVideoStatus &&
      duration == other.duration &&
      position == other.position &&
      buffered == other.buffered &&
      buffering == other.buffering &&
      playing == other.playing &&
      error == other.error &&
      completed == other.completed;
  @override
  int get hashCode => Object.hash(
    duration,
    position,
    buffered,
    buffering,
    playing,
    error,
    completed,
  );
}

abstract interface class ForumPlaybackVolume {
  double get volume;
  Future<void> setVolume(double gain);
}

abstract interface class ForumPlaybackLoop {
  Future<void> setLooping(bool repeat);
}

abstract interface class ForumPlaybackStatus {
  ValueListenable<ForumVideoStatus> get status;
  Future<void> setSpeed(double speed);
}

class _VideoTimeline {
  Duration position = Duration.zero;
  _VideoTimeline(String path) {
    final match = _displaySize.firstMatch(path);
    if (match == null) return;
    final width = int.parse(match[1]!), height = int.parse(match[2]!);
    if (width > 0 && height > 0 && width <= 4096 && height <= 4096) {
      measured = true;
      intrinsicRatio = width / height;
      aspect.value = intrinsicRatio!;
    }
  }
  // Written during native import, using rotation-aware display dimensions.
  // Older attachments still fall back to a cached poster or the decoder.
  static final _displaySize = RegExp(
    r'/forum_media/video[-0-9]+--([0-9]{1,4})-([0-9]{1,4})[.](mp4|mov|webm|3gp|mkv)$',
  );
  double? intrinsicRatio;
  final aspect = ValueNotifier<double>(16 / 9);
  double get aspectRatio => aspect.value;
  set aspectRatio(double value) => aspect.value = intrinsicRatio ?? value;
  double speed = 1;
  bool measured = false;
  bool looping = true, landscapeRequested = false;
  Uint8List? poster;
}

const _mediaChannel = MethodChannel('campus.media.playback');

class _FileDriver
    implements
        ForumPlaybackDriver,
        ForumPlaybackPosition,
        ForumPlaybackStatus,
        ForumPlaybackLoop,
        ForumPlaybackVolume {
  _FileDriver(this.path);
  String? privateAccount;
  static const _decoder = MethodChannel('campus.video.local');
  static int _serial = DateTime.now().microsecondsSinceEpoch;
  final int _id = _serial++;
  final String path;
  final _status = ValueNotifier(const ForumVideoStatus());
  bool _retired = false, _opened = false, _focus = false, _reading = false;
  int? _texture;
  Timer? _poll;
  int _clockRevision = 0;
  VoidCallback? onFocusLost;
  double _lastGain = 1, _gain = 0, _ratio = 16 / 9;
  @override
  double get volume => _gain;
  @override
  ValueListenable<ForumVideoStatus> get status => _status;

  // Commands carry their own session IDs. A late prepare/position callback
  // can never update another tile or draw a retired texture.
  Future<void> _call(String command, [num? value]) async {
    if (_retired) return;
    final reading = command == 'status';
    final revision = _clockRevision;
    if (!reading) _clockRevision++;
    Map<String, Object?>? state;
    try {
      state = await _decoder.invokeMapMethod<String, Object?>(command, {
        'id': _id,
        if (value != null) 'value': value,
        if (command == 'open') 'path': path,
        if (command == 'open' && privateAccount != null)
          'account': privateAccount,
      });
    } finally {
      // A status read may have begun both before a command AND while the
      // command was pending. Invalidate either old observation once the
      // actual command completes; it cannot restart a paused poll timer.
      if (!reading) _clockRevision++;
    }
    if (_retired || state == null || (reading && revision != _clockRevision))
      return;
    if (command == 'open') {
      _texture = state['texture'] as int;
      _ratio = (state['ratio'] as num).toDouble();
      _opened = true;
    }
    final duration = Duration(milliseconds: state['duration'] as int);
    final complete = state['completed'] == true;
    final playing = state['playing'] == true && !complete;
    final buffering = state['buffering'] == true && !complete;
    _status.value = ForumVideoStatus(
      duration: duration,
      buffered: duration,
      position: complete
          ? duration
          : Duration(milliseconds: state['position'] as int),
      playing: playing,
      buffering: buffering,
      completed: complete,
    );
    if (_retired) return;
    if (playing || buffering) {
      _poll ??= Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _read(),
      );
    } else {
      _stopPolling();
    }
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  Future<void> _read() async {
    if (_reading || _retired) return;
    _reading = true;
    final revision = _clockRevision;
    try {
      await _call('status');
    } catch (error) {
      // A failed stale status request is not a failure of a more recent
      // successful pause/seek/play or a reason to discard its native lease.
      if (revision != _clockRevision) return;
      _stopPolling();
      if (!_retired &&
          !(error is PlatformException && error.code == 'video_suspended'))
        _status.value = const ForumVideoStatus(error: true);
    } finally {
      _reading = false;
    }
  }

  @override
  Future<void> initialize() async {
    if (!hasNativeMediaChannels) {
      throw UnsupportedError('Native mobile video required');
    }
    if (!await File(path).exists()) throw StateError('Video is missing');
    if (_retired) return;
    // The current decoder is the only owner of platform audio events.
    // iOS may interrupt even muted playback, before any audio focus request.
    _mediaChannel.setMethodCallHandler(_nativeMediaEvent);
    await _call('open');
  }

  Future<void> _volume(double gain) async {
    await _call('gain', gain);
    _gain = gain;
  }

  Future<void> _abandon() async {
    if (!_focus) return;
    _focus = false;
    try {
      await _mediaChannel.invokeMethod<void>('abandonFocus');
    } catch (_) {}
  }

  Future<void> _nativeMediaEvent(MethodCall call) async {
    if (call.method != 'focusLost' || _retired) return;
    // Native may have already muted or retired the texture. Focus loss
    // remains true even if this final gain command races the close.
    try {
      await _volume(0);
    } catch (_) {
      _gain = 0;
    } finally {
      await _abandon();
      if (!_retired) onFocusLost?.call();
    }
  }

  @override
  Future<void> setMuted(bool muted) =>
      _setGain(muted ? 0 : _lastGain, requestWhilePaused: false);
  @override
  Future<void> setVolume(double gain) =>
      _setGain(gain, requestWhilePaused: false);
  Future<void> _setGain(double raw, {required bool requestWhilePaused}) async {
    if (_retired) return;
    final gain = raw.clamp(0.0, 1.0);
    if (gain > 0 &&
        hasNativeMediaChannels &&
        !_focus &&
        (_status.value.playing ||
            _status.value.buffering ||
            requestWhilePaused)) {
      if (await _mediaChannel.invokeMethod<bool>('requestFocus') != true)
        throw StateError('Audio focus denied');
      _focus = true;
      if (_retired) {
        await _abandon();
        return;
      }
    }
    if (!_retired) {
      await _volume(gain);
      if (gain > 0) _lastGain = gain;
    }
    if (gain == 0) await _abandon();
  }

  @override
  Future<void> play() async {
    if (_gain > 0 && hasNativeMediaChannels && !_focus) {
      try {
        await _setGain(_gain, requestWhilePaused: true);
      } catch (_) {
        await _volume(0);
        onFocusLost?.call();
      }
    }
    if (!_retired) await _call('play');
  }

  @override
  Future<void> pause() async {
    if (!_retired && _opened) await _call('pause');
    await _abandon();
  }

  @override
  Future<void> dispose() async {
    if (_retired) return;
    _retired = true;
    _stopPolling();
    _mediaChannel.setMethodCallHandler(null);
    await _abandon();
    try {
      await _decoder.invokeMethod<void>('dispose', {'id': _id});
    } finally {
      _status.dispose();
    }
  }

  @override
  Future<void> setSpeed(double speed) => _call('speed', speed);
  @override
  Future<void> setLooping(bool repeat) => _call('repeat', repeat ? 1 : 0);
  @override
  double get aspectRatio => _ratio;
  @override
  Widget surface() => _texture == null
      ? const SizedBox.shrink()
      : Texture(textureId: _texture!);
  @override
  Duration get position => _status.value.position;
  @override
  Future<void> seekTo(Duration p) async {
    await _call(
      'seek',
      p.inMilliseconds.clamp(0, _status.value.duration.inMilliseconds),
    );
    // Android's MediaPlayer seek is asynchronous and returns its old actual
    // clock. iOS AVPlayer acknowledges from its seek completion callback.
    if (!usesIosMediaChannels && !_retired && !_status.value.playing) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await _read();
    }
  }
}

enum _Phase { idle, loading, playing, paused, failed }

class _Tile extends ChangeNotifier {
  _Tile(this.path, this.timeline, this.privateAccount, this.privateAccess);
  final String? privateAccount;
  final ForumPrivateVideoAccess? privateAccess;
  String path;
  final _VideoTimeline timeline;
  bool autoplay = true, visible = false, manual = false, paused = false;
  bool scrolling = false;
  @override
  void dispose() {
    timeline.aspect.dispose();
    super.dispose();
  }

  bool failed = false, muted = true, alive = true, changingVolume = false;
  double fraction = 0, distance = 1;
  bool ready = false,
      pinned = false,
      commanding = false,
      scrubbing = false,
      ended = false;
  int views = 0;
  ForumPlaybackStatus? observed;
  VoidCallback? statusListener;
  void detachStatus() {
    if (statusListener != null)
      observed?.status.removeListener(statusListener!);
    observed = null;
    statusListener = null;
  }

  void invalidateView() => notifyListeners();
  _Phase phase = _Phase.idle;
  ForumPlaybackDriver? driver;

  void show(_Phase value, [ForumPlaybackDriver? next]) {
    if (phase == value && identical(driver, next)) return;
    phase = value;
    driver = next;
    if (alive) notifyListeners();
  }

  void refresh() {
    if (alive) notifyListeners();
  }
}

/// One texture/decoder lease across all mounted lists and routes. All resources
/// are released before a replacement starts. Stale initializations cannot play.
class ForumVideoCoordinator {
  ForumVideoCoordinator({ForumPlaybackDriver Function(String)? createPlayer})
    : _create = createPlayer ?? _FileDriver.new;
  static final shared = ForumVideoCoordinator();
  final ForumPlaybackDriver Function(String) _create;
  final Set<_Tile> _tiles = {};
  // Keep geometry only, never frames or controllers, for recycled rows.
  final Map<String, double> _aspectCache = {};
  void _remember(_Tile tile, double ratio) {
    if (!ratio.isFinite || ratio <= 0 || !tile.alive) return;
    tile.timeline
      ..aspectRatio = ratio
      ..measured = true;
    if (tile.privateAccount != null) return;
    _aspectCache.remove(tile.path);
    _aspectCache[tile.path] = ratio;
    if (_aspectCache.length > 64) _aspectCache.remove(_aspectCache.keys.first);
  }

  void _restoreAspect(_Tile tile) {
    if (tile.privateAccount != null) return;
    final previous = _aspectCache[tile.path];
    if (previous != null && !tile.timeline.measured) {
      tile.timeline
        ..aspectRatio = previous
        ..measured = true;
    }
  }

  _Tile? _desired, _leased, _waiting;
  ForumPlaybackDriver? _driver;
  Timer? _settle;
  Future<void> _released = Future<void>.value();
  int _epoch = 0;
  bool _foreground = true, _scheduled = false, _closed = false;
  static const settleDelay = Duration(milliseconds: 140);

  void _recomputeSoon() {
    if (_scheduled || _closed) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_closed) _recompute();
    });
  }

  bool _eligible(_Tile t, {required bool retain}) {
    if (!t.alive || !t.visible || t.failed || t.privateAccess?.permits == false)
      return false;
    if (t.paused && !(retain && t.ready)) return false;
    if (t.pinned) return true;
    if (t.manual && !t.paused) return t.fraction >= .05;
    if (!t.autoplay && !(retain && t.ready && t.paused)) return false;
    // Never open another decoder while a drag or fling is still moving.
    // Keep the playing muted surface through a quick reversal, without
    // extending audible playback, privacy gates or off-screen lifetime.
    if (t.scrolling) {
      if (!retain) return false;
      if (t.ready && t.muted && !t.paused) return t.fraction >= .08;
    }
    return t.fraction >= (retain ? .45 : .60);
  }

  double _score(_Tile t) =>
      (t.pinned ? 100 : 0) +
      (t.manual && !t.paused ? 10 : 0) +
      (t.paused ? -2 : 0) +
      t.fraction -
      .2 * t.distance;

  void _recompute() {
    _Tile? best;
    if (_foreground) {
      final current = _desired;
      if (current != null && _eligible(current, retain: true)) best = current;
      for (final t in _tiles) {
        if (!_eligible(t, retain: false)) continue;
        if (best == null ||
            _score(t) > _score(best) + (best == current ? .10 : .001)) {
          best = t;
        }
      }
    }
    if (_desired != null && !_eligible(_desired!, retain: true)) _select(null);
    if (!_foreground || best == null || best == _desired) {
      _settle?.cancel();
      _waiting = null;
      if (best == null) _select(null);
      return;
    }
    if (best.manual || best.pinned) {
      _settle?.cancel();
      _waiting = null;
      _select(best);
    } else if (_waiting != best) {
      _waiting = best;
      _settle?.cancel();
      final candidate = best;
      _settle = Timer(settleDelay, () {
        _waiting = null;
        if (!_closed && _foreground && _eligible(candidate, retain: false)) {
          _select(candidate);
        }
      });
    }
  }

  Future<void> _retire(ForumPlaybackDriver player) async {
    try {
      await player.pause();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }

  void _select(_Tile? next) {
    if (next == _desired) return;
    final serial = ++_epoch;
    _desired = next;
    final last = _leased, player = _driver;
    _leased = null;
    _driver = null;
    if (last != null) {
      if (last.ready && player is ForumPlaybackPosition) {
        last.timeline.position = (player as ForumPlaybackPosition).position;
      }
      last.detachStatus();
      last.ready = false;
      last.commanding = false;
      last.scrubbing = false;
      last.muted = true;
      last.changingVolume = false;
      last.show(last.failed ? _Phase.failed : _Phase.idle);
    }
    if (player != null) {
      // Release begins immediately, even when initialize() has not returned.
      final release = _retire(player);
      final prior = _released;
      _released = Future.wait<void>([prior, release]).then((_) {});
    }
    if (next == null) return;
    unawaited(_start(next, serial));
  }

  bool _current(_Tile t, int serial) =>
      !_closed &&
      _foreground &&
      _epoch == serial &&
      _desired == t &&
      _eligible(t, retain: true);

  Future<void> _start(_Tile t, int serial) async {
    await _released;
    if (!_current(t, serial)) return;
    try {
      final player = _create(t.path);
      if (player is _FileDriver) player.privateAccount = t.privateAccount;
      _leased = t;
      _driver = player;
      t.show(_Phase.loading);
      await player.initialize().timeout(const Duration(seconds: 15));
      if (!_current(t, serial)) return;
      final aspect = player.aspectRatio;
      _remember(t, aspect);
      await player.setMuted(true);
      if (!_current(t, serial)) return;
      if (player is ForumPlaybackPosition &&
          t.timeline.position > Duration.zero) {
        await (player as ForumPlaybackPosition).seekTo(t.timeline.position);
        if (!_current(t, serial)) return;
      }
      if (player is ForumPlaybackStatus && t.timeline.speed != 1) {
        await (player as ForumPlaybackStatus).setSpeed(t.timeline.speed);
        if (!_current(t, serial)) return;
      }
      if (player is ForumPlaybackLoop && !t.timeline.looping) {
        await (player as ForumPlaybackLoop).setLooping(false);
        if (!_current(t, serial)) return;
      }
      if (!t.paused) await player.play();
      if (!_current(t, serial)) return;
      t.ready = true;
      if (player is _FileDriver)
        player.onFocusLost = () {
          if (t.driver == player) {
            t.muted = true;
            t.changingVolume = false;
            // A real iOS AVAudioSession interruption may pause the player
            // rather than only remove audio. Keep the controls truthful.
            final current = player.status.value;
            if (usesIosMediaChannels &&
                !current.playing &&
                !current.buffering &&
                !current.completed) {
              t.paused = true;
              t.show(_Phase.paused, player);
            } else {
              t.refresh();
            }
          }
        };
      if (player is ForumPlaybackStatus) {
        final observed = player as ForumPlaybackStatus;
        t.observed = observed;
        t.statusListener = () {
          if (_driver != player || _closed) return;
          if (observed.status.value.error) {
            t.failed = true;
            _select(null);
            _recomputeSoon();
          } else if (observed.status.value.completed &&
              !t.timeline.looping &&
              !t.ended) {
            t.ended = true;
            t.paused = true;
            t.show(_Phase.paused, player);
          }
        };
        observed.status.addListener(t.statusListener!);
      }
      t.show(t.paused ? _Phase.paused : _Phase.playing, player);
    } catch (error) {
      if (_epoch != serial || _closed || !t.alive) return;
      if (_suspension(error)) return;
      t.failed = true;
      t.show(_Phase.failed);
      _select(null);
      _recomputeSoon();
    }
  }

  // A native iOS interruption can beat the framework lifecycle message.
  // Retire the real lease and wait for the genuine next foreground event
  // rather than turning an authorized video into a permanent failed tile.
  bool _suspension(Object error) {
    if (error is! PlatformException || error.code != 'video_suspended') {
      return false;
    }
    _setForeground(false);
    return true;
  }

  void _setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (!value) {
      _settle?.cancel();
      _waiting = null;
      _select(null);
    }
    _recomputeSoon();
  }

  void _remove(_Tile t) {
    _tiles.remove(t);
    if (_desired == t) _select(null);
    if (_waiting == t) {
      _settle?.cancel();
      _waiting = null;
    }
    _recomputeSoon();
  }

  Future<void> _tap(_Tile t) async {
    if (t.commanding || t.scrubbing) return;
    final p = t.driver;
    if (t.ready && p != null && t == _leased) {
      final pause = t.phase == _Phase.playing;
      t.commanding = true;
      t.paused = pause;
      t.manual = true;
      try {
        if (pause) {
          await p.pause();
        } else {
          if (t.ended && p is ForumPlaybackPosition)
            await (p as ForumPlaybackPosition).seekTo(Duration.zero);
          t.ended = false;
          await p.play();
        }
        if (t.alive && _driver == p)
          t.show(pause ? _Phase.paused : _Phase.playing, p);
      } catch (error) {
        if (t == _leased && !_suspension(error)) {
          t.failed = true;
          _select(null);
        }
      } finally {
        t.commanding = false;
        t.refresh();
      }
    } else if (t.phase == _Phase.loading) {
      t.manual = false;
      t.paused = true;
    } else {
      for (final other in _tiles) other.manual = false;
      t.manual = true;
      t.paused = false;
      t.failed = false;
      t.show(_Phase.idle);
    }
    _recomputeSoon();
    t.refresh();
  }

  Future<bool> _seek(_Tile t, Duration seek) async {
    final p = t.driver;
    if (t != _leased || p is! ForumPlaybackPosition || t.commanding)
      return false;
    t.commanding = true;
    try {
      await (p as ForumPlaybackPosition).seekTo(seek);
      if (t != _leased || !t.alive || t.driver != p) return false;
      // Never draw the requested target as though it were the media clock.
      // Native MediaPlayer may still be resolving an asynchronous seek.
      t.timeline.position = (p as ForumPlaybackPosition).position;
      if (t.ended &&
          p is ForumPlaybackStatus &&
          seek < (p as ForumPlaybackStatus).status.value.duration) {
        t.ended = false;
      }
      return true;
    } catch (error) {
      if (t == _leased && !_suspension(error)) {
        t.failed = true;
        _select(null);
      }
      return false;
    } finally {
      t.commanding = false;
      t.refresh();
    }
  }

  Future<void> _speed(_Tile t, double speed) async {
    final p = t.driver;
    if (t != _leased ||
        p is! ForumPlaybackStatus ||
        t.commanding ||
        t.scrubbing)
      return;
    t.commanding = true;
    try {
      await (p as ForumPlaybackStatus).setSpeed(speed);
      if (t == _leased) t.timeline.speed = speed;
    } catch (_) {
    } finally {
      t.commanding = false;
      t.refresh();
    }
  }

  Future<void> _loop(_Tile t) async {
    final p = t.driver;
    if (t != _leased || p is! ForumPlaybackLoop || t.commanding || t.scrubbing)
      return;
    t.commanding = true;
    final repeat = !t.timeline.looping;
    try {
      await (p as ForumPlaybackLoop).setLooping(repeat);
      if (t == _leased) t.timeline.looping = repeat;
    } catch (_) {
    } finally {
      t.commanding = false;
      t.refresh();
    }
  }

  Future<void> _gain(_Tile t, double gain) async {
    final p = t.driver;
    if (t != _leased ||
        p is! ForumPlaybackVolume ||
        t.changingVolume ||
        t.scrubbing)
      return;
    t.changingVolume = true;
    t.refresh();
    try {
      await (p as ForumPlaybackVolume).setVolume(gain);
      if (t == _leased && t.driver == p) t.muted = gain == 0;
    } catch (_) {
    } finally {
      if (t == _leased && t.driver == p) {
        t.changingVolume = false;
        t.refresh();
      }
    }
  }

  Future<void> _mute(_Tile t) async {
    final p = t.driver;
    if (t != _leased || p == null || t.changingVolume || t.scrubbing) return;
    final value = !t.muted;
    t.changingVolume = true;
    t.refresh();
    try {
      await p.setMuted(value);
      if (p == t.driver && t == _leased) {
        t.muted = value;
      }
    } catch (_) {
      // Display the last confirmed volume; allow retry.
    } finally {
      if (t == _leased && p == t.driver) {
        t.changingVolume = false;
        t.refresh();
      }
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _settle?.cancel();
    _select(null);
    _tiles.clear();
  }
}

class ForumVideoScope extends InheritedWidget {
  const ForumVideoScope({
    super.key,
    required this.coordinator,
    required super.child,
  });
  final ForumVideoCoordinator coordinator;
  static ForumVideoCoordinator of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ForumVideoScope>()
          ?.coordinator ??
      ForumVideoCoordinator.shared;
  @override
  bool updateShouldNotify(ForumVideoScope old) =>
      old.coordinator != coordinator;
}

/// A mounted feed row owns this anchor. Unlike a post-id registry, it
/// cannot hand an unrelated retained timeline's decoder to a new route.
class ForumVideoAnchor {
  _InlineForumVideoState? _owner;

  ForumVideoHandoff? beginDetail(String postId) => _owner?._beginDetail(postId);
}

/// Opaque, explicit transfer shared only by the clicked inline video,
/// its detail endpoint, and subsequent fullscreen route. The coordinator
/// still owns one decoder; this object never allocates another player.
class ForumVideoHandoff {
  ForumVideoHandoff._(this._origin, this._tile, this._group, this._tag);
  final _InlineForumVideoState _origin;
  final _Tile _tile;
  final ForumVideoCoordinator _group;
  final Object _tag;
  Animation<double>? _routeAnimation;
  bool _finished = false;

  void observeRoute(PageRoute<dynamic> route) {
    if (_finished) return;
    _routeAnimation?.removeStatusListener(_changed);
    _routeAnimation = route.animation;
    _routeAnimation?.addStatusListener(_changed);
    if (_routeAnimation != null) _changed(_routeAnimation!.status);
  }

  void _changed(AnimationStatus status) {
    if (_finished || !_origin.mounted || !identical(_origin._tile, _tile))
      return;
    final covered = status == AnimationStatus.completed;
    _origin._setTransferCovered(covered);
  }

  void finish() {
    if (_finished) return;
    _finished = true;
    _routeAnimation?.removeStatusListener(_changed);
    _routeAnimation = null;
    _origin._finishDetail(_tile);
  }
}

/// A fullscreen media route keeps its original non-opaque fade and shared
/// Hero texture, but delegates start/update/cancel/commit to the same SDK
/// predictive-back host used by real application pages. No snapshot of a
/// native texture is permitted during navigation.
/// The decoder surface is the static child. Dragging changes only its
/// transform and the scrim; a short drag reverses from the live offset.
class _VideoPullDown extends StatefulWidget {
  const _VideoPullDown({required this.child});
  final Widget child;
  @override
  State<_VideoPullDown> createState() => _VideoPullDownState();
}

class _VideoPullDownState extends State<_VideoPullDown>
    with SingleTickerProviderStateMixin {
  late final _drag = AnimationController(vsync: this);
  bool _leaving = false;
  double get _travel =>
      (MediaQuery.sizeOf(context).height * .43).clamp(130.0, 420.0);

  void _restore() {
    if (!_leaving) {
      _drag.animateBack(
        0,
        duration: const Duration(milliseconds: 225),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _release(DragEndDetails details) async {
    if (_leaving) return;
    if (_drag.value >= .33 ||
        (_drag.value > .045 && details.velocity.pixelsPerSecond.dy > 850)) {
      _leaving = true;
      await Navigator.of(context).maybePop();
      if (mounted && (ModalRoute.isCurrentOf(context) ?? false)) {
        _leaving = false;
        _restore();
      }
    } else {
      _restore();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return ColoredBox(color: Colors.black, child: widget.child);
    }
    final distance = _travel;
    final route = ModalRoute.of(context)?.animation;
    return GestureDetector(
      onVerticalDragStart: (_) => _drag.stop(),
      onVerticalDragUpdate: (e) {
        if (!_leaving)
          _drag.value = (_drag.value + e.delta.dy / distance).clamp(0, 1);
      },
      onVerticalDragEnd: _release,
      onVerticalDragCancel: _restore,
      child: AnimatedBuilder(
        animation: Listenable.merge([_drag, route]),
        child: widget.child,
        builder: (_, child) {
          final t = _drag.value;
          // A single color fill follows the route. The live video stays on
          // the Hero layer without a full-screen intermediate opacity buffer.
          final opacity = (route?.value ?? 1.0) * (1 - .88 * t);
          return ColoredBox(
            color: Colors.black.withValues(alpha: opacity),
            child: Transform.translate(
              offset: Offset(0, t * distance * (1 - .25 * t)),
              child: Transform.scale(scale: 1 - .24 * t, child: child),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }
}

class _ForumVideoRoute extends PageRouteBuilder<void> {
  _ForumVideoRoute({required WidgetBuilder builder, required bool reduced})
    : super(
        opaque: false,
        barrierColor: Colors.transparent,
        allowSnapshotting: false,
        transitionDuration: reduced
            ? Duration.zero
            : const Duration(milliseconds: 220),
        reverseTransitionDuration: reduced
            ? Duration.zero
            : const Duration(milliseconds: 180),
        pageBuilder: (context, _, __) => builder(context),
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SceneMotion.predictiveBackHost<void>(this, child);
}

/// Drive only the clip during a fullscreen flight. The player and its
/// surrounding widgets stay mounted, including on a mid-flight reversal.
class _FlightCorners extends CustomClipper<RRect> {
  _FlightCorners(this.amount, this.lower, this.upper) : super(reclip: amount);
  final Animation<double> amount;
  final double lower, upper;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Offset.zero & size,
    Radius.circular(lower + (upper - lower) * amount.value.clamp(0, 1)),
  );

  @override
  bool shouldReclip(_FlightCorners old) =>
      old.amount != amount || old.lower != lower || old.upper != upper;
}

/// The two actual endpoint radii are part of the transfer, not guessed
/// from whether a route is opening or closing.
class _VideoHeroEndpoint extends StatelessWidget {
  const _VideoHeroEndpoint({required this.radius, required this.child});
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// Private fullscreen is an explicit lease, scoped to the account and
/// durable attachment record. A caller must supply live authorization;
/// private draft playback remains manual and never becomes a public post.
class ForumPrivateVideoAccess {
  const ForumPrivateVideoAccess({required this.changes, required this.allowed});
  final Listenable changes;
  final bool Function() allowed;
  bool get permits {
    try {
      return allowed();
    } catch (_) {
      return false;
    }
  }
}

/// Muted, visibility-driven inline file playback. Each tile can override
/// autoplay for compose previews. Geometry includes nested page/list clips.
class InlineForumVideo extends StatefulWidget {
  const InlineForumVideo({
    super.key,
    required this.filePath,
    required this.postId,
    this.autoplay = true,
    this.inDetail = false,
    this.allowFullscreen = true,
    this.privateAccount,
    this.privateAccess,
    this.anchor,
    this.detailHandoff,
  }) : assert(
         privateAccount == null ||
             (!autoplay && (!allowFullscreen || privateAccess != null)),
       ),
       assert(privateAccess == null || privateAccount != null),
       _expanded = false,
       _viewerTile = null,
       _transitionTag = null;

  InlineForumVideo._viewer({
    required this.filePath,
    required this.postId,
    required _Tile tile,
    required Object tag,
  }) : privateAccount = tile.privateAccount,
       privateAccess = tile.privateAccess,
       autoplay = true,
       inDetail = false,
       allowFullscreen = true,
       anchor = null,
       detailHandoff = null,
       _expanded = true,
       _viewerTile = tile,
       _transitionTag = tag;

  final String filePath, postId;
  final String? privateAccount;
  final ForumPrivateVideoAccess? privateAccess;
  final bool autoplay, allowFullscreen, inDetail;
  final bool _expanded;
  final ForumVideoAnchor? anchor;
  final ForumVideoHandoff? detailHandoff;
  final _Tile? _viewerTile;
  _Tile? get _handoff => detailHandoff?._tile ?? _viewerTile;
  final Object? _transitionTag;
  Object? get _heroIdentity => detailHandoff?._tag ?? _transitionTag;
  @override
  State<InlineForumVideo> createState() => _InlineForumVideoState();
}

/// Observe only the status fields a small piece of chrome actually paints.
/// Position ticks never rebuild a mute/play/fullscreen button, backdrop, or
/// hidden menu. No listener is retained by fully hidden progress chrome.
class _PlaybackField<T> extends StatefulWidget {
  const _PlaybackField({
    required this.source,
    required this.select,
    required this.builder,
  });
  final ValueListenable<ForumVideoStatus> source;
  final T Function(ForumVideoStatus) select;
  final Widget Function(BuildContext, T) builder;
  @override
  State<_PlaybackField<T>> createState() => _PlaybackFieldState<T>();
}

class _PlaybackFieldState<T> extends State<_PlaybackField<T>> {
  late T _value;
  @override
  void initState() {
    super.initState();
    _value = widget.select(widget.source.value);
    widget.source.addListener(_read);
  }

  @override
  void didUpdateWidget(_PlaybackField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.source, widget.source)) {
      oldWidget.source.removeListener(_read);
      widget.source.addListener(_read);
    }
    _value = widget.select(widget.source.value);
  }

  void _read() {
    final next = widget.select(widget.source.value);
    if (next != _value && mounted) setState(() => _value = next);
  }

  @override
  void dispose() {
    widget.source.removeListener(_read);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

typedef _ProgressSample = (Duration, Duration, Duration);

/// One short, reversible clock for fullscreen controls only. A hidden panel
/// immediately loses pointer/semantics ownership, and after the short exit
/// loses its progress listener as well. The live Texture and full route are
/// deliberately not children of an opacity or filter layer here.
class _VideoChromeReveal extends StatefulWidget {
  const _VideoChromeReveal({
    required this.visible,
    required this.reduced,
    required this.builder,
  });
  final bool visible, reduced;
  final Widget Function(Animation<double>, bool, bool) builder;
  @override
  State<_VideoChromeReveal> createState() => _VideoChromeRevealState();
}

class _VideoChromeRevealState extends State<_VideoChromeReveal>
    with SingleTickerProviderStateMixin {
  late bool _retained = widget.visible;
  late final AnimationController _amount = AnimationController(
    vsync: this,
    value: widget.visible ? 1 : 0,
  )..addStatusListener(_done);

  void _done(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !widget.visible &&
        _retained &&
        mounted) {
      setState(() => _retained = false);
    }
  }

  @override
  void didUpdateWidget(_VideoChromeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduced) {
      _retained = widget.visible;
      _amount.stop();
      _amount.value = widget.visible ? 1 : 0;
    } else if (widget.visible != oldWidget.visible) {
      if (widget.visible) _retained = true;
      final target = widget.visible ? 1.0 : 0.0;
      final distance = (target - _amount.value).abs();
      if (distance < .001) {
        _retained = widget.visible;
        _amount.value = target;
      } else {
        final duration = Duration(
          milliseconds: ((widget.visible ? 160 : 130) * distance)
              .round()
              .clamp(1, 160)
              .toInt(),
        );
        if (widget.visible) {
          _amount.animateTo(
            target,
            duration: duration,
            curve: Curves.easeOutCubic,
          );
        } else {
          _amount.animateBack(
            target,
            duration: duration,
            curve: Curves.easeOutCubic,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_amount, _retained, widget.visible);
}

class _VideoBufferIndicator extends StatelessWidget {
  const _VideoBufferIndicator({this.loading = false});
  final bool loading;
  @override
  Widget build(BuildContext context) {
    // For a pending source, the ring surrounds the actual cancel button,
    // rather than being covered by a misleading play glyph.
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Center(
      child: Semantics(
        label: loading ? '视频加载中' : '视频缓冲中',
        child: SizedBox.square(
          dimension: loading ? 56 : 24,
          child: reduced
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white70, width: 2),
                  ),
                )
              : const CircularProgressIndicator(
                  color: Colors.white70,
                  strokeWidth: 2,
                ),
        ),
      ),
    );
  }
}

class _InlineForumVideoState extends State<InlineForumVideo>
    with WidgetsBindingObserver {
  late _Tile _tile;
  final Object _instanceTag = Object();
  bool _opening = false,
      _covered = false,
      _posterRequested = false,
      _chrome = true;
  Timer? _hideChrome, _previewTimer;
  bool _volumeShown = false, _speedShown = false, _revoked = false;
  ForumStore? _accessStore, _originStore;
  ForumPrivateVideoAccess? _privateAccess;
  bool get _canExpand =>
      widget.allowFullscreen &&
      (widget.autoplay ||
          widget.privateAccount != null &&
              widget.privateAccess?.permits == true);
  Animation<double>? _primaryAnimation;
  double? _gainDraft;
  final _scrubValue = ValueNotifier<double?>(null);
  double? get _scrub => _scrubValue.value;
  set _scrub(double? value) => _scrubValue.value = value;
  bool _previewBusy = false;
  int _gesture = 0;
  ForumPlaybackDriver? _scrubDriver;
  bool _resumeScrub = false;
  Future<void> _scrubTail = Future.value();
  void _showChrome() {
    _hideChrome?.cancel();
    if (!mounted) return;
    if (!_chrome) setState(() => _chrome = true);
    if (widget._expanded && _tile.phase == _Phase.playing)
      _hideChrome = Timer(const Duration(seconds: 3), () {
        if (mounted &&
            _scrub == null &&
            !_volumeShown &&
            !_speedShown &&
            _tile.phase == _Phase.playing)
          setState(() => _chrome = false);
      });
  }

  bool _canSkip(ForumPlaybackDriver? player) =>
      widget._expanded &&
      !_revoked &&
      _gate &&
      !_covered &&
      _group?._foreground == true &&
      _group?._leased == _tile &&
      _tile.alive &&
      _tile.ready &&
      player is ForumPlaybackPosition &&
      player is ForumPlaybackStatus &&
      (player as ForumPlaybackStatus).status.value.duration > Duration.zero;

  bool _liveCommandEndpoint(ForumPlaybackDriver player) {
    final group = _group;
    if (!mounted ||
        _revoked ||
        !_tile.alive ||
        !_gate ||
        _covered ||
        group == null ||
        !group._foreground ||
        group._leased != _tile ||
        !identical(_tile.driver, player) ||
        !(ModalRoute.isCurrentOf(context) ?? true) ||
        Navigator.of(context).userGestureInProgress)
      return false;
    // An await can return between layout and the queued post-frame measure.
    // Re-read the current actual geometry before issuing another command.
    _measure();
    return mounted &&
        _tile.alive &&
        _tile.visible &&
        identical(_tile.driver, player) &&
        group._leased == _tile;
  }

  Future<VideoSeekAck?> _skip(int side, Duration? previous) async {
    final p = _tile.driver;
    final group = _group;
    if (!_canSkip(p) ||
        group == null ||
        _tile.scrubbing ||
        _tile.commanding ||
        p == null ||
        !_liveCommandEndpoint(p))
      return null;
    final duration = (p as ForumPlaybackStatus).status.value.duration;
    // During the brief repeat series, advance from the last accepted seek
    // target. The asynchronous platform's last sampled position can lag.
    final start = (previous ?? (p as ForumPlaybackPosition).position)
        .inMilliseconds
        .clamp(0, duration.inMilliseconds);
    final target = (start + side * 5000).clamp(0, duration.inMilliseconds);
    final next = Duration(milliseconds: target);
    if (target == start) return (target: next, deltaMs: 0);
    final accepted = await group._seek(_tile, next);
    if (!mounted || !accepted || !_liveCommandEndpoint(p)) return null;
    // Acknowledge the accepted command; progress remains native status.
    return (target: next, deltaMs: target - start);
  }

  void _toggleFullscreenChrome() {
    if (_chrome) {
      _hideChrome?.cancel();
      setState(() {
        _chrome = false;
        _volumeShown = false;
        _speedShown = false;
      });
    } else {
      _showChrome();
    }
  }

  void _beginScrub(double v) {
    _hideChrome?.cancel();
    final p = _tile.driver;
    if (p == null || _tile.commanding || !_liveCommandEndpoint(p)) return;
    ++_gesture;
    _scrubDriver = p;
    _resumeScrub = _tile.phase == _Phase.playing;
    _tile.scrubbing = true;
    _previewTimer?.cancel();
    _previewTimer = null;
    if (_resumeScrub)
      _scrubTail = _scrubTail
          .then((_) async {
            if (_tile.scrubbing && _liveCommandEndpoint(p)) await p.pause();
          })
          .catchError((_) {});
    _scrub = v;
  }

  void _moveScrub(double v) {
    if (_scrubDriver == null) return;
    _scrub = v;
    if (_previewBusy) return;
    _previewTimer ??= Timer(const Duration(milliseconds: 96), () {
      _previewTimer = null;
      final p = _scrubDriver, target = _scrub;
      if (p == null || target == null) return;
      _previewBusy = true;
      _scrubTail = _scrubTail
          .then((_) async {
            if (_tile.scrubbing &&
                _scrubDriver == p &&
                p is ForumPlaybackPosition &&
                _liveCommandEndpoint(p))
              await (p as ForumPlaybackPosition).seekTo(
                Duration(milliseconds: target.round()),
              );
          })
          .catchError((_) {})
          .whenComplete(() => _previewBusy = false);
    });
  }

  Future<void> _endScrub(double v) async {
    if (_scrubDriver == null) return;
    _previewTimer?.cancel();
    _previewTimer = null;
    final p = _scrubDriver;
    final gesture = _gesture;
    await _scrubTail;
    if (!mounted || gesture != _gesture) return;
    if (p != null && _tile.scrubbing && _liveCommandEndpoint(p)) {
      await _group?._seek(_tile, Duration(milliseconds: v.round()));
      if (!mounted || gesture != _gesture) return;
      // Even if a different harmless command prevented the final seek,
      // restore the user's prior playing state only on the same live,
      // visible endpoint. A failure/revocation retires the lease and fails
      // _liveCommandEndpoint, so cannot restart the stale decoder.
      if (_resumeScrub && _liveCommandEndpoint(p)) {
        try {
          await p.play();
        } catch (_) {}
      }
    }
    // A route departing while scrubbing still delegates continuation to
    // its retained endpoint in _unbind; it must not restart a covered player.
    if (p != null &&
        _tile.driver == p &&
        !(_gate && _tile.visible) &&
        _tile.views > 1)
      return;
    if (!mounted || gesture != _gesture) return;
    if (_tile.driver == p) _tile.scrubbing = false;
    _scrubDriver = null;
    if (mounted) {
      _scrub = null;
      _showChrome();
    }
  }

  ForumVideoCoordinator? _group;
  ValueListenable<double>? _pullMotion;
  Listenable? _geometryEvents;
  Set<ScrollPosition> _positions = {};
  final Set<Animation<double>> _routeAnimations = {};
  bool _rebindScroll = true;
  bool _measurePending = false, _gate = true, _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _tile =
        widget._handoff ??
        _Tile(
          widget.filePath,
          _VideoTimeline(widget.filePath),
          widget.privateAccount,
          widget.privateAccess,
        );
    _tile.views++;
    _bindPrivateAccess();
    if (widget.anchor != null) widget.anchor!._owner = this;
    MediaPlaybackPreferences.dataSaver.addListener(_policyChanged);
    MediaPlaybackPreferences.loaded.addListener(_policyChanged);
    unawaited(MediaPlaybackPreferences.ensureLoaded());
    WidgetsBinding.instance.addObserver(this);
    if (widget._expanded)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showChrome();
      });
  }

  ForumVideoHandoff? _beginDetail(String postId) {
    final group = _group;
    if (group == null ||
        !mounted ||
        _opening ||
        widget._expanded ||
        widget._handoff != null ||
        widget.postId != postId ||
        !_gate ||
        !_tile.alive)
      return null;
    // Read the real mounted geometry now instead of using an old cached
    // percentage from before a scroll/refresh or layout change.
    _measure();
    if (!_tile.visible || _tile.fraction < .20) return null;
    _opening = true;
    if (_tile.ready || _tile.phase == _Phase.loading) {
      _tile.pinned = true;
      _tile.visible = true;
      _tile.fraction = 1;
      _tile.distance = 0;
    } else {
      _tile.pinned = false;
      _tile.visible = false;
    }
    group._recomputeSoon();
    return ForumVideoHandoff._(
      this,
      _tile,
      group,
      widget._heroIdentity ?? _instanceTag,
    );
  }

  void _setTransferCovered(bool covered) {
    if (mounted && _covered != covered) setState(() => _covered = covered);
  }

  void _finishDetail(_Tile tile) {
    if (!mounted || !identical(tile, _tile)) return;
    setState(() {
      _opening = false;
      _covered = false;
    });
    tile.pinned = false;
    _scheduleMeasure();
    _group?._recomputeSoon();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pull = PullMotionScope.maybeOf(context);
    if (!identical(pull, _pullMotion)) {
      _pullMotion?.removeListener(_scheduleMeasure);
      _pullMotion = pull;
      pull?.addListener(_scheduleMeasure);
    }
    final geometry = MediaGeometryViewport.maybeOf(context);
    if (!identical(_geometryEvents, geometry)) {
      _geometryEvents?.removeListener(_scheduleMeasure);
      _geometryEvents = geometry;
      geometry?.addListener(_scheduleMeasure);
    }
    final group = widget.detailHandoff?._group ?? ForumVideoScope.of(context);
    if (group != _group) {
      _group?._remove(_tile);
      _group = group;
      group._tiles.add(_tile);
      group._restoreAspect(_tile);
    }
    _originStore = context.getInheritedWidgetOfExactType<ForumScope>()?.store;
    if (widget._handoff != null && widget.privateAccount == null) {
      final store = _originStore;
      if (!identical(store, _accessStore)) {
        _accessStore?.removeListener(_checkMediaAccess);
        _accessStore = store;
        store?.addListener(_checkMediaAccess);
      }
      _checkMediaAccess();
    } else if (_privateAccess != null) {
      _checkMediaAccess();
    }
    _rebindScroll = true;
    final route = ModalRoute.of(context);
    _primaryAnimation = route?.animation;
    final animations = <Animation<double>>{
      if (route?.animation != null) route!.animation!,
      if (route?.secondaryAnimation != null) route!.secondaryAnimation!,
    };
    for (final a in _routeAnimations.difference(animations)) {
      a.removeStatusListener(_routeChanged);
    }
    for (final a in animations.difference(_routeAnimations)) {
      a.addStatusListener(_routeChanged);
    }
    _routeAnimations
      ..clear()
      ..addAll(animations);
    final life = WidgetsBinding.instance.lifecycleState;
    group._setForeground(life == null || life == AppLifecycleState.resumed);
    _gate = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _policy();
    if (!_opening &&
        !widget._expanded &&
        widget.detailHandoff == null &&
        !_gate) {
      _tile.visible = false;
      _tile.fraction = 0;
      _tile.manual = false;
      group._recomputeSoon();
    }
    _scheduleMeasure();
  }

  void _policy() {
    if (!widget._expanded)
      _tile.autoplay =
          widget.autoplay &&
          !_reduceMotion &&
          MediaPlaybackPreferences.allowsAutoplay;
  }

  void _policyChanged() {
    if (!mounted) return;
    _policy();
    _group?._recomputeSoon();
    _scheduleMeasure();
  }

  void _bindPrivateAccess() {
    final next = widget.privateAccess;
    if (identical(_privateAccess, next)) return;
    _privateAccess?.changes.removeListener(_checkMediaAccess);
    _privateAccess = next;
    next?.changes.addListener(_checkMediaAccess);
  }

  void _checkMediaAccess() {
    if (_revoked || !mounted) return;
    final private = _privateAccess;
    if (private != null) {
      if (!private.permits) _revokeMedia();
      return;
    }
    final store = _accessStore;
    if (widget._handoff == null || store == null) return;
    final permitted =
        store.postById(widget.postId)?.videoFile == widget.filePath;
    if (!permitted) _revokeMedia();
  }

  void _revokeMedia() {
    if (_revoked || !mounted) return;
    _tile.timeline.poster = null;
    _tile.alive = false;
    _tile.pinned = false;
    _tile.visible = false;
    _group?._remove(_tile);
    _tile.ready = false;
    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      final tile = _tile;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (tile.views > 0) tile.invalidateView();
      });
    } else {
      _tile.invalidateView();
    }
    _hideChrome?.cancel();
    _previewTimer?.cancel();
    setState(() {
      _revoked = true;
      _speedShown = false;
      _volumeShown = false;
      _scrub = null;
      _gainDraft = null;
    });
    if (widget._expanded) _closeRevokedRoute();
  }

  void _closeRevokedRoute() {
    // A painted black endpoint must precede the pop: no stale texture or
    // poster may be shown even by the reverse Hero handoff.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _revoked && (ModalRoute.isCurrentOf(context) ?? false)) {
        Navigator.of(context).pop();
      }
    });
  }

  void _closeControls() {
    if (!mounted) return;
    setState(() {
      _speedShown = false;
      _volumeShown = false;
      _gainDraft = null;
    });
    _showChrome();
  }

  void _unbind(_Tile tile, {bool? owner, String? postId}) {
    // A drag can be interrupted by back navigation. Never leave the
    // returning inline tile permanently marked as scrubbing.
    final interrupted = _scrubDriver;
    if (interrupted != null && tile.driver == interrupted && tile.scrubbing) {
      ++_gesture;
      _scrubDriver = null;
      tile.scrubbing = false;
      if (_resumeScrub && tile.views > 1) {
        final group = _group;
        unawaited(
          _scrubTail
              .then((_) async {
                await WidgetsBinding.instance.endOfFrame;
                if (group != null &&
                    group._foreground &&
                    group._leased == tile &&
                    tile.alive &&
                    tile.visible &&
                    tile.driver == interrupted &&
                    !tile.paused &&
                    !tile.scrubbing) {
                  await interrupted.play();
                }
              })
              .catchError((_) {}),
        );
      }
    }
    final wasOwner = owner ?? widget._handoff == null;
    final last = tile.views <= 1;
    final permitted = tile.privateAccount != null
        ? tile.privateAccess?.permits == true
        : _originStore?.postById(postId ?? widget.postId)?.videoFile ==
              tile.path;
    if (last || wasOwner && !permitted) {
      // A disappearing, no-longer-authorized source or final endpoint
      // clears shared pixels immediately. A lawful retained-list recycling
      // while a verified detail remains open does not kill its one lease.
      tile.alive = false;
      tile.timeline.poster = null;
      tile.pinned = false;
      tile.visible = false;
      _group?._remove(tile);
      tile.ready = false;
      if (tile.views > 1)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (tile.views > 0) tile.invalidateView();
        });
    } else if (widget.detailHandoff != null &&
        !_opening &&
        _gate &&
        (_primaryAnimation == null ||
            _primaryAnimation!.status == AnimationStatus.completed)) {
      // The lazy detail header can be recycled by actual scrolling. The
      // underlying feed is covered, so this was the active endpoint.
      tile.visible = false;
      tile.pinned = false;
      tile.manual = false;
      _group?._recomputeSoon();
    }
    if (--tile.views == 0) tile.dispose();
  }

  @override
  void didUpdateWidget(InlineForumVideo old) {
    super.didUpdateWidget(old);
    if (old.anchor != widget.anchor) {
      if (identical(old.anchor?._owner, this)) old.anchor!._owner = null;
      if (widget.anchor != null) widget.anchor!._owner = this;
    }
    if (old.privateAccount != widget.privateAccount ||
        old.privateAccess != widget.privateAccess ||
        old.filePath != widget.filePath ||
        old.postId != widget.postId ||
        !identical(old._handoff, widget._handoff)) {
      final previous = _tile;
      _previewTimer?.cancel();
      _previewTimer = null;
      _scrub = null;
      _unbind(previous, owner: old._handoff == null, postId: old.postId);
      _tile =
          widget._handoff ??
          _Tile(
            widget.filePath,
            _VideoTimeline(widget.filePath),
            widget.privateAccount,
            widget.privateAccess,
          );
      _tile.views++;
      _posterRequested = false;
      _revoked = false;
      _bindPrivateAccess();
      _group?._tiles.add(_tile);
      _group?._restoreAspect(_tile);
    }
    _checkMediaAccess();
    _policy();
    _scheduleMeasure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _group?._setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) _scheduleMeasure();
  }

  @override
  void didChangeMetrics() => _scheduleMeasure();

  void _scheduleMeasure() {
    if (_measurePending || !mounted) return;
    _measurePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurePending = false;
      if (mounted) _measure();
    });
    // Metrics notifications can arrive after the final layout frame.
    // The callback must not wait for an unrelated future touch/position tick.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _routeChanged(AnimationStatus _) => _scheduleMeasure();

  void _bindScroll() {
    final positions = <ScrollPosition>{};
    context.visitAncestorElements((e) {
      if (e is StatefulElement && e.state is ScrollableState) {
        positions.add((e.state as ScrollableState).position);
      }
      return true;
    });
    for (final p in _positions.difference(positions)) {
      p.removeListener(_scheduleMeasure);
      p.isScrollingNotifier.removeListener(_scheduleMeasure);
    }
    for (final p in positions.difference(_positions)) {
      p.addListener(_scheduleMeasure);
      p.isScrollingNotifier.addListener(_scheduleMeasure);
    }
    _positions = positions;
  }

  // Scratch space reused per endpoint. Traverse the render path just once
  // instead of re-walking it from each viewport and ClipRect to the root.
  final _path = <RenderObject>[];
  final _matrix = Matrix4.identity();
  final _cardAnchor = GlobalKey();

  (Rect, Rect) _geometry(RenderBox box, Rect clip) {
    for (RenderObject? n = box; n != null; n = n.parent) {
      _path.add(n);
    }
    _matrix.setIdentity();
    try {
      // As with getTransformTo(null), omit the root physical pixel transform.
      for (int i = _path.length - 2; i > 0; i--) {
        final parent = _path[i];
        if (parent is RenderAbstractViewport || parent is RenderClipRect) {
          clip = clip.intersect(
            MatrixUtils.transformRect(_matrix, parent.paintBounds),
          );
          if (clip.isEmpty) return (Rect.zero, Rect.zero);
        }
        parent.applyPaintTransform(_path[i - 1], _matrix);
      }
      return (MatrixUtils.transformRect(_matrix, box.paintBounds), clip);
    } finally {
      _path.clear();
    }
  }

  void _measure() {
    if (_privateAccess?.permits == false) {
      if (!_revoked) _revokeMedia();
      return;
    }
    if (_opening && !widget._expanded) return;
    if (widget._handoff != null && !_tile.alive) {
      if (!_revoked)
        _revokeMedia();
      else if (widget._expanded && (ModalRoute.isCurrentOf(context) ?? false))
        _closeRevokedRoute();
      return;
    }
    if (widget.detailHandoff != null) {
      final status = _primaryAnimation?.status;
      final flight =
          (status == AnimationStatus.forward && _gate) ||
          status == AnimationStatus.reverse;
      if (flight && (_tile.ready || _tile.phase == _Phase.loading)) {
        _tile.pinned = true;
        _tile.visible = true;
        _tile.fraction = 1;
        _tile.distance = 0;
        _group?._recomputeSoon();
        return;
      }
      _tile.pinned = false;
    }
    if (widget._expanded) {
      if (!_tile.alive && !_revoked) {
        _revokeMedia();
        return;
      }
      if (_revoked) {
        if (ModalRoute.isCurrentOf(context) ?? false) _closeRevokedRoute();
        return;
      }
      final closing =
          ModalRoute.of(context)?.animation?.status == AnimationStatus.reverse;
      _tile.pinned = closing || _gate;
      _tile.visible = _tile.pinned;
      _tile.fraction = _tile.pinned ? 1 : 0;
      _tile.distance = 0;
      _group?._recomputeSoon();
      return;
    }
    if (_rebindScroll) {
      _rebindScroll = false;
      _bindScroll();
    }
    final routeSettled = _routeAnimations.every((a) => !a.isAnimating);
    final box =
        _cardAnchor.currentContext?.findRenderObject() ??
        context.findRenderObject();
    final scrolling = _positions.any((p) => p.isScrollingNotifier.value);
    double fraction = 0, distance = 1;
    if (_gate &&
        routeSettled &&
        box is RenderBox &&
        box.attached &&
        box.hasSize &&
        !box.size.isEmpty) {
      final view = View.of(context);
      final (rect, clip) = _geometry(
        box,
        Offset.zero & (view.physicalSize / view.devicePixelRatio),
      );
      final seen = clip.intersect(rect);
      if (!seen.isEmpty && rect.isFinite && !rect.isEmpty) {
        fraction = (seen.width * seen.height / (rect.width * rect.height))
            .clamp(0, 1);
        distance =
            ((seen.center.dy - clip.center.dy).abs() / math.max(1, clip.height))
                .clamp(0, 1);
      }
    }
    if (fraction > .02 && !_posterRequested) {
      _posterRequested = true;
      unawaited(_loadPoster());
    }
    if (fraction == 0) _tile.manual = false;
    final changed =
        _tile.scrolling != scrolling ||
        _tile.visible != (fraction > 0) ||
        _tile.fraction != fraction ||
        (_group?._tiles.length != 1 && _tile.distance != distance);
    _tile.distance = distance;
    if (!changed) return;
    _tile.scrolling = scrolling;
    _tile.visible = fraction > 0;
    _tile.fraction = fraction;
    _group?._recomputeSoon();
  }

  Future<void> _loadPoster() async {
    if (!hasNativeMediaChannels ||
        widget.privateAccount != null ||
        _tile.timeline.poster != null)
      return;
    final path = widget.filePath;
    try {
      final origin = _tile;
      final result = await _mediaChannel.invokeMapMethod<String, Object?>(
        'posterInfo',
        path,
      );
      if (!mounted ||
          !identical(origin, _tile) ||
          !_tile.alive ||
          widget.filePath != path ||
          result == null)
        return;
      final ratio = result['ratio'] as num?;
      if (ratio != null && !_tile.timeline.measured) {
        _group?._remember(_tile, ratio.toDouble());
      }
      _tile.timeline.poster = result['bytes'] as Uint8List?;
      if (!_tile.ready && _tile.timeline.poster != null) _tile.refresh();
    } catch (_) {}
  }

  @override
  void dispose() {
    _hideChrome?.cancel();
    _previewTimer?.cancel();
    _scrubValue.dispose();
    _accessStore?.removeListener(_checkMediaAccess);
    _privateAccess?.changes.removeListener(_checkMediaAccess);
    if (identical(widget.anchor?._owner, this)) widget.anchor!._owner = null;
    MediaPlaybackPreferences.dataSaver.removeListener(_policyChanged);
    MediaPlaybackPreferences.loaded.removeListener(_policyChanged);
    WidgetsBinding.instance.removeObserver(this);
    _pullMotion?.removeListener(_scheduleMeasure);
    _geometryEvents?.removeListener(_scheduleMeasure);
    _geometryEvents = null;
    _pullMotion = null;
    for (final a in _routeAnimations) {
      a.removeStatusListener(_routeChanged);
    }
    for (final p in _positions) {
      p.removeListener(_scheduleMeasure);
      p.isScrollingNotifier.removeListener(_scheduleMeasure);
    }
    _unbind(_tile);
    super.dispose();
  }

  Widget _poster() => _tile.timeline.poster == null
      ? const ColoredBox(color: Color(0xff121416))
      : Image.memory(
          _tile.timeline.poster!,
          fit: BoxFit.contain,
          gaplessPlayback: true,
        );

  Widget _shuttle(
    BuildContext c,
    Animation<double> amount,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    double endpoint(BuildContext context) {
      final h = context.widget;
      return h is Hero && h.child is _VideoHeroEndpoint
          ? (h.child as _VideoHeroEndpoint).radius
          : 14;
    }

    final lower = endpoint(direction == HeroFlightDirection.push ? from : to);
    final upper = endpoint(direction == HeroFlightDirection.push ? to : from);
    final tile = _tile;
    return Material(
      // The real fullscreen route already owns the black scrim. Painting the
      // entire expanding Hero viewport black here made an oversized floating
      // rectangle around a perfectly valid 16:9 video on a light page.
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: tile,
        builder: (_, __) {
          // Loss of a media lease must remove the complete flight's private
          // pixels in the next actual paint, never expose a stale surface.
          if (!tile.alive) return const ColoredBox(color: Colors.black);
          final player = tile.driver;
          final poster = tile.timeline.poster;
          return Center(
            child: ValueListenableBuilder<double>(
              valueListenable: tile.timeline.aspect,
              builder: (_, ratio, child) =>
                  AspectRatio(aspectRatio: ratio, child: child),
              child: ClipRRect(
                clipper: _FlightCorners(amount, lower, upper),
                child: ColoredBox(
                  color: Colors.black,
                  child: player != null
                      ? player.surface()
                      : poster == null
                      ? const ColoredBox(color: Color(0xff121416))
                      : Image.memory(
                          poster,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _expand() async {
    final group = _group;
    if (group == null ||
        _opening ||
        !mounted ||
        widget._expanded ||
        _revoked ||
        !_tile.alive ||
        !_canExpand)
      return;
    _opening = true;
    if (widget.privateAccount != null) _tile.manual = true;
    _tile.pinned = true;
    _tile.visible = true;
    _tile.fraction = 1;
    _tile.distance = 0;
    if (!_tile.paused) {
      _tile.failed = false;
    }
    group._recomputeSoon();
    final reduced = _reduceMotion;
    final path = widget.filePath;
    final postId = widget.postId;
    final tile = _tile;
    final tag = widget._heroIdentity ?? _instanceTag;
    // The same tile and decoder move along the Hero route, with no reinitialization.
    try {
      final route = _ForumVideoRoute(
        reduced: reduced,
        builder: (pageContext) => ForumVideoScope(
          coordinator: group,
          child: _VideoPullDown(
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: SafeArea(
                      child: InlineForumVideo._viewer(
                        filePath: path,
                        postId: postId,
                        tile: tile,
                        tag: tag,
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: FadeTransition(
                        opacity:
                            ModalRoute.of(pageContext)?.animation ??
                            kAlwaysCompleteAnimation,
                        child: MediaIconContact(
                          tooltip: '关闭视频',
                          onPressed: () => Navigator.of(pageContext).pop(),
                          onMedia: true,
                          disc: Colors.black54,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final trip = Navigator.of(context).push(route);
      void changed(AnimationStatus status) {
        if (mounted) {
          final v = status == AnimationStatus.completed;
          if (_covered != v) setState(() => _covered = v);
        }
      }

      route.animation?.addStatusListener(changed);
      await trip;
      await route.completed;
      route.animation?.removeStatusListener(changed);
    } finally {
      if (tile.timeline.landscapeRequested) {
        tile.timeline.landscapeRequested = false;
        try {
          await SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.portraitUp,
          ]);
        } catch (_) {}
      }
      _opening = false;
      _covered = false;
      tile.pinned = false;
      tile.manual = tile.manual || tile.paused;
      if (mounted) {
        _scheduleMeasure();
        group._recomputeSoon();
      }
    }
  }

  String _time(Duration d) =>
      '${d.inSeconds ~/ 60}:${(d.inSeconds % 60).toString().padLeft(2, "0")}';
  Widget _progress(ForumVideoStatus v) {
    final max = v.duration.inMilliseconds.toDouble();
    if (max <= 0) return const SizedBox.shrink();
    final current = (_scrub ?? v.position.inMilliseconds.toDouble()).clamp(
      0.0,
      max,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Text(
            _time(Duration(milliseconds: current.round())),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 3,
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                secondaryActiveTrackColor: Colors.white60,
                thumbColor: Colors.white,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
              ),
              child: Slider(
                key: const Key('forum-video-progress'),
                value: current,
                max: max,
                secondaryTrackValue: math.max(
                  current,
                  v.buffered.inMilliseconds.toDouble().clamp(0.0, max),
                ),
                semanticFormatterCallback: (ms) =>
                    _time(Duration(milliseconds: ms.round())),
                onChangeStart: _beginScrub,
                onChanged: _moveScrub,
                onChangeEnd: _endScrub,
              ),
            ),
          ),
          Text(
            _time(v.duration),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _rotate() async {
    if (!widget._expanded) return;
    final previousRequest = _tile.timeline.landscapeRequested;
    // iPad multitasking may accept an orientation request without rotating
    // the actual Flutter window. Real metrics, not the request ACK, own
    // the iOS command direction. Remember the request only for exit cleanup.
    final next = usesIosMediaChannels
        ? MediaQuery.orientationOf(context) != Orientation.landscape
        : !previousRequest;
    _tile.timeline.landscapeRequested = next;
    if (mounted) setState(() {});
    try {
      await SystemChrome.setPreferredOrientations(
        next
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      );
    } catch (_) {
      _tile.timeline.landscapeRequested = previousRequest;
      if (mounted) setState(() {});
    }
  }

  Widget _inlineChrome(ValueListenable<ForumVideoStatus>? status) {
    final playing = _tile.phase == _Phase.playing;
    final label = playing
        ? '暂停视频'
        : _tile.ended
        ? '重播视频'
        : '播放视频';
    return Stack(
      fit: StackFit.expand,
      children: [
        Tooltip(
          message: '全屏视频',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _expand,
            child: const SizedBox.expand(),
          ),
        ),
        if (status != null)
          _PlaybackField<bool>(
            source: status,
            select: (v) => v.buffering,
            builder: (_, busy) => busy
                ? const IgnorePointer(child: _VideoBufferIndicator())
                : const SizedBox.shrink(),
          ),
        if (!playing)
          Center(
            child: MediaIconContact(
              onMedia: true,
              disc: Colors.black54,
              glyphSize: 26,
              tooltip: label,
              onPressed: () => _group?._tap(_tile),
              icon: Icon(
                _tile.ended ? Icons.replay_rounded : Icons.play_arrow_rounded,
              ),
            ),
          ),
        Positioned(
          left: 2,
          bottom: 0,
          child: Tooltip(
            message: playing ? label : '打开视频',
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: playing ? () => _group?._tap(_tile) : _expand,
                child: Container(
                  height: 48,
                  constraints: const BoxConstraints(minWidth: 48),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xa5000000),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.open_in_full_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          if (status != null)
                            _PlaybackField<int>(
                              source: status,
                              select: (s) => math.max(
                                0,
                                ((s.duration - s.position).inMilliseconds /
                                        1000)
                                    .ceil(),
                              ),
                              builder: (_, seconds) => Text(
                                ' ${_time(Duration(seconds: seconds))}',
                                textScaler: MediaQuery.textScalerOf(
                                  context,
                                ).clamp(maxScaleFactor: 1.3),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 1,
          bottom: 0,
          child: MediaIconContact(
            onMedia: true,
            glyphSize: 17,
            disc: const Color(0xa5000000),
            tooltip: _tile.muted ? '开启声音' : '静音',
            onPressed: _tile.changingVolume ? null : () => _group?._mute(_tile),
            icon: MediaStateGlyph(
              _tile.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              key: const Key('forum-video-mute-glyph'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _controls(ValueListenable<ForumVideoStatus>? status) {
    final visible =
        !widget._expanded || _chrome || _tile.phase != _Phase.playing;
    if (!widget._expanded) {
      if (_tile.ready &&
          _tile.driver != null &&
          widget.autoplay &&
          widget.allowFullscreen) {
        return _inlineChrome(status);
      }
      return _controlLayout(status, kAlwaysCompleteAnimation, true, true);
    }
    return _VideoChromeReveal(
      visible: visible,
      reduced: _reduceMotion,
      builder: (amount, retained, interactive) =>
          _controlLayout(status, amount, retained, interactive),
    );
  }

  Widget _controlLayout(
    ValueListenable<ForumVideoStatus>? status,
    Animation<double> amount,
    bool visible,
    bool interactive,
  ) {
    // Only small control surfaces move/fade; the actual video remains a
    // separate repaint boundary with identical geometry and media time.
    Widget panel(Widget child, {Offset from = Offset.zero, Key? key}) {
      if (!widget._expanded) return child;
      return IgnorePointer(
        ignoring: !interactive,
        child: ExcludeSemantics(
          excluding: !interactive,
          child: FadeTransition(
            key: key,
            opacity: amount,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: from,
                end: Offset.zero,
              ).animate(amount),
              child: child,
            ),
          ),
        ),
      );
    }

    final playing = _tile.phase == _Phase.playing,
        ready = _tile.ready && _tile.driver != null;
    final label = playing
        ? '暂停视频'
        : _tile.failed
        ? '重试播放视频'
        : _tile.ended
        ? '重播视频'
        : _tile.phase == _Phase.loading
        ? '取消加载视频'
        : '播放视频';
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ready && visible)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: widget._expanded ? 232 : 90,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: amount,
                builder: (_, __) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: .87 * amount.value),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_tile.phase == _Phase.loading)
          const _VideoBufferIndicator(loading: true)
        else if (ready && status != null)
          _PlaybackField<bool>(
            source: status,
            select: (v) => v.buffering,
            builder: (_, busy) =>
                busy ? const _VideoBufferIndicator() : const SizedBox.shrink(),
          ),
        if (_tile.failed)
          const Align(
            alignment: Alignment(0, -.54),
            child: Text(
              '视频暂时无法播放',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ),
        if (!ready)
          Center(
            child: MediaIconContact(
              onMedia: true,
              disc: Colors.black54,
              glyphSize: 24,
              tooltip: label,
              onPressed: () => _group?._tap(_tile),
              icon: MediaStateGlyph(
                _tile.failed
                    ? Icons.refresh
                    : _tile.phase == _Phase.loading
                    ? Icons.close
                    : Icons.play_arrow,
                key: const Key('forum-video-load-glyph'),
              ),
            ),
          ),
        if (ready && visible)
          Positioned(
            left: 0,
            right: 0,
            bottom: widget._expanded ? 12 : 2,
            child: panel(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget._expanded &&
                      widget.privateAccount == null &&
                      _originStore != null &&
                      MediaQuery.sizeOf(context).height >= 360)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: VideoPostActions(
                        store: _originStore!,
                        postId: widget.postId,
                        filePath: widget.filePath,
                        onInteract: _showChrome,
                      ),
                    ),
                  if (status != null)
                    _PlaybackField<_ProgressSample>(
                      source: status,
                      select: (v) => (v.duration, v.position, v.buffered),
                      builder: (_, sample) => sample.$1 > Duration.zero
                          ? ValueListenableBuilder<double?>(
                              valueListenable: _scrubValue,
                              builder: (_, __, ___) => _progress(
                                ForumVideoStatus(
                                  duration: sample.$1,
                                  position: sample.$2,
                                  buffered: sample.$3,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  Row(
                    children: [
                      MediaIconContact(
                        onMedia: true,
                        tooltip: label,
                        onPressed: () => _group?._tap(_tile),
                        icon: MediaStateGlyph(
                          playing ? Icons.pause : Icons.play_arrow,
                          key: const Key('forum-video-play-glyph'),
                        ),
                      ),
                      const Spacer(),
                      if (widget._expanded &&
                          _tile.driver is ForumPlaybackStatus)
                        Tooltip(
                          message: '播放速度',
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              _hideChrome?.cancel();
                              setState(() {
                                _speedShown = !_speedShown;
                                _volumeShown = false;
                              });
                            },
                            child: Text('${_tile.timeline.speed}×'),
                          ),
                        ),
                      if (widget._expanded && _tile.driver is ForumPlaybackLoop)
                        MediaIconContact(
                          onMedia: true,
                          tooltip: _tile.timeline.looping ? '关闭循环' : '开启循环',
                          onPressed: () => _group?._loop(_tile),
                          icon: MediaStateGlyph(
                            _tile.timeline.looping
                                ? Icons.repeat_on
                                : Icons.repeat,
                            key: const Key('forum-video-loop-glyph'),
                          ),
                        ),
                      MediaIconContact(
                        onMedia: true,
                        tooltip: _tile.muted ? '开启声音' : '静音',
                        onPressed: _tile.changingVolume
                            ? null
                            : () => _group?._mute(_tile),
                        icon: MediaStateGlyph(
                          _tile.muted ? Icons.volume_off : Icons.volume_up,
                          key: const Key('forum-video-mute-glyph'),
                        ),
                      ),
                      if (!widget._expanded && _canExpand)
                        MediaIconContact(
                          onMedia: true,
                          tooltip: '全屏视频',
                          onPressed: _expand,
                          icon: const Icon(Icons.fullscreen),
                        ),
                      if (widget._expanded &&
                          MediaQuery.sizeOf(context).width >= 305)
                        MediaIconContact(
                          onMedia: true,
                          tooltip: '退出全屏',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.fullscreen_exit),
                        ),
                    ],
                  ),
                ],
              ),
              key: const Key('forum-video-chrome-bottom'),
              from: const Offset(0, .07),
            ),
          ),
        if (widget._expanded && visible)
          Positioned(
            right: 8,
            top: 8,
            child: panel(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ready && _tile.driver is ForumPlaybackVolume)
                    MediaIconContact(
                      onMedia: true,
                      tooltip: '调整视频音量',
                      // This opens the real level control, not a sound state.
                      // The bottom mute glyph alone reflects actual audio gain.
                      icon: const Icon(Icons.tune_rounded),
                      onPressed: () {
                        _hideChrome?.cancel();
                        setState(() {
                          _volumeShown = !_volumeShown;
                          _speedShown = false;
                        });
                      },
                    ),
                  MediaIconContact(
                    onMedia: true,
                    tooltip:
                        (usesIosMediaChannels
                            ? MediaQuery.orientationOf(context) ==
                                  Orientation.landscape
                            : _tile.timeline.landscapeRequested)
                        ? '竖屏播放'
                        : '横屏播放',
                    onPressed: _rotate,
                    icon: const Icon(Icons.screen_rotation_outlined),
                  ),
                ],
              ),
              from: const Offset(0, -.10),
              key: const Key('forum-video-chrome-top'),
            ),
          ),
        if (widget._expanded &&
            interactive &&
            visible &&
            _volumeShown &&
            _tile.driver is ForumPlaybackVolume)
          Positioned(
            right: 12,
            top: 62,
            child: Material(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 194,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '音量',
                            style: TextStyle(color: Colors.white),
                          ),
                          const Spacer(),
                          Text(
                            '${((_gainDraft ?? (_tile.driver as ForumPlaybackVolume).volume) * 100).round()}%',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                      Slider(
                        key: const Key('forum-video-volume'),
                        value:
                            (_gainDraft ??
                                    (_tile.driver as ForumPlaybackVolume)
                                        .volume)
                                .clamp(0.0, 1.0),
                        onChangeStart: (v) {
                          _hideChrome?.cancel();
                          setState(() => _gainDraft = v);
                        },
                        onChanged: (v) => setState(() => _gainDraft = v),
                        onChangeEnd: (v) async {
                          await _group?._gain(_tile, v);
                          if (mounted) setState(() => _gainDraft = null);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (widget._expanded &&
            interactive &&
            visible &&
            _speedShown &&
            ready &&
            _tile.driver is ForumPlaybackStatus)
          Positioned(
            right: 16,
            bottom: 122,
            child: Material(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(12),
              child: SafeArea(
                top: false,
                bottom: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final rate in [.5, 1.0, 1.5, 2.0])
                        ListTile(
                          key: ValueKey('video-speed-$rate'),
                          dense: true,
                          title: Text(
                            '${rate}×',
                            style: const TextStyle(color: Colors.white),
                          ),
                          trailing: rate == _tile.timeline.speed
                              ? const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 18,
                                )
                              : null,
                          onTap: () async {
                            await _group?._speed(_tile, rate);
                            if (mounted) _closeControls();
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (!ready && !widget._expanded && _canExpand)
          Align(
            alignment: Alignment.topRight,
            child: MediaIconContact(
              onMedia: true,
              tooltip: '全屏视频',
              onPressed: _expand,
              icon: const Icon(Icons.fullscreen),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMeasure();
    if (_revoked) {
      const blank = ColoredBox(
        key: Key('media-revoked-black'),
        color: Colors.black,
      );
      return widget._expanded
          ? blank
          : const AspectRatio(aspectRatio: 16 / 9, child: blank);
    }
    Widget surface = ClipRRect(
      borderRadius: BorderRadius.circular(widget._expanded ? 0 : 14),
      child: ColoredBox(
        color: widget._expanded ? Colors.black : const Color(0xff121416),
        child: ListenableBuilder(
          listenable: _tile,
          builder: (context, _) {
            final p = _tile.driver, ready = _tile.ready && _tile.driver != null;
            final status = p is ForumPlaybackStatus
                ? (p as ForumPlaybackStatus).status
                : null;
            return Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: AspectRatio(
                    aspectRatio: _tile.timeline.aspectRatio,
                    child: RepaintBoundary(
                      child: ready && !_covered ? p!.surface() : _poster(),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: widget._expanded
                      ? VideoSeekTapSurface(
                          key: ValueKey(p),
                          enabled: _canSkip(p),
                          reduced: _reduceMotion,
                          onSeek: _skip,
                          onToggleChrome: _toggleFullscreenChrome,
                        )
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (ready && _canExpand) {
                              _expand();
                            } else if (ready) {
                              _group?._tap(_tile);
                            }
                          },
                        ),
                ),
                // The covered origin owns the shared timeline, not another
                // live progress/chrome subtree. It rejoins only when uncovered.
                if (!_covered) _controls(status),
              ],
            );
          },
        ),
      ),
    );
    if ((_canExpand || widget._expanded) && !_reduceMotion)
      surface = Hero(
        tag: widget._heroIdentity ?? _instanceTag,
        transitionOnUserGestures: true,
        createRectTween: (a, b) => RectTween(begin: a, end: b),
        flightShuttleBuilder: _shuttle,
        child: _VideoHeroEndpoint(
          radius: widget._expanded ? 0 : 14,
          child: surface,
        ),
      );
    return widget._expanded
        ? PopScope(
            canPop: !_speedShown && !_volumeShown,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && (_speedShown || _volumeShown)) _closeControls();
            },
            child: SizedBox.expand(child: surface),
          )
        : ValueListenableBuilder<double>(
            valueListenable: _tile.timeline.aspect,
            child: RepaintBoundary(key: _cardAnchor, child: surface),
            builder: (context, ratio, child) {
              _scheduleMeasure();
              final screen = MediaQuery.sizeOf(context);
              return LayoutBuilder(
                builder: (context, bounds) {
                  final width = bounds.hasBoundedWidth
                      ? bounds.maxWidth
                      : screen.width;
                  final limit = math.min(
                    bounds.maxHeight,
                    math.min(
                      widget.autoplay ? 540.0 : 320.0,
                      screen.height * .62,
                    ),
                  );
                  final height = math.min(limit, width / ratio);
                  final cardWidth = math.min(width, height * ratio);
                  return Align(
                    alignment: widget.inDetail
                        ? Alignment.center
                        : Alignment.centerLeft,
                    widthFactor: widget.inDetail && bounds.hasBoundedWidth
                        ? null
                        : 1,
                    heightFactor: 1,
                    child: SizedBox(
                      key: const Key('forum-video-card'),
                      width: cardWidth,
                      height: height,
                      child: child,
                    ),
                  );
                },
              );
            },
          );
  }
}
