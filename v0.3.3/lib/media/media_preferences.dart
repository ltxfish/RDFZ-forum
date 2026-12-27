import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class MediaPlaybackPreferences {
  static const _channel = MethodChannel('campus.media.playback');
  static final dataSaver = ValueNotifier<bool>(false);
  static final loaded = ValueNotifier<bool>(!Platform.isAndroid);
  static Future<void>? _loading;
  static int _revision = 0;
  static bool get allowsAutoplay => loaded.value && !dataSaver.value;
  static Future<void> ensureLoaded() => _loading ??= _read();
  static Future<void> _read() async {
    if (!Platform.isAndroid) {
      loaded.value = true;
      return;
    }
    final rev = _revision;
    try {
      final v = await _channel.invokeMethod<bool>('readDataSaver');
      if (v != null && rev == _revision) dataSaver.value = v;
    } catch (_) {
      if (rev == _revision) dataSaver.value = true;
    } finally {
      loaded.value = true;
    }
  }

  static Future<void> setDataSaver(bool enabled) async {
    final rev = ++_revision;
    final old = dataSaver.value;
    dataSaver.value = enabled;
    loaded.value = true;
    if (Platform.isAndroid)
      try {
        await _channel.invokeMethod<void>('setDataSaver', enabled);
      } catch (_) {
        if (rev == _revision) dataSaver.value = old;
      }
  }
}
