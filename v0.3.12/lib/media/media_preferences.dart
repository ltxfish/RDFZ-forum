import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Existing Android media channels now have an iOS counterpart. The
// framework platform also permits an explicit iOS widget-test simulation
// with a mocked native messenger; a Linux Android-theme fixture remains
// the original host-only fallback.
bool get usesIosMediaChannels =>
    Platform.isIOS ||
    (kDebugMode && debugDefaultTargetPlatformOverride == TargetPlatform.iOS);
bool get hasNativeMediaChannels => Platform.isAndroid || usesIosMediaChannels;

class MediaPlaybackPreferences {
  static const _channel = MethodChannel('campus.media.playback');
  static final dataSaver = ValueNotifier<bool>(false);
  static final loaded = ValueNotifier<bool>(!hasNativeMediaChannels);
  static Future<void>? _loading;
  static int _revision = 0;
  static bool get allowsAutoplay => loaded.value && !dataSaver.value;
  static Future<void> ensureLoaded() => _loading ??= _read();
  static Future<void> _read() async {
    if (!hasNativeMediaChannels) {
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
    if (hasNativeMediaChannels)
      try {
        await _channel.invokeMethod<void>('setDataSaver', enabled);
      } catch (_) {
        if (rev == _revision) dataSaver.value = old;
      }
  }
}
