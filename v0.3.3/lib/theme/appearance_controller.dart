import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';

/// UI preferences are deliberately separate from the forum snapshot and media
/// storage. A theme click never serializes posts, changes identity or reopens
/// the Navigator. Write requests are serialized, so rapid reversal persists
/// the last choice rather than whichever native request happens to finish.
class AppearanceController extends ChangeNotifier {
  AppearanceController({
    MethodChannel? channel,
    bool initialDark = true,
    bool welcomePending = true,
    bool persistent = true,
  }) : _channel = channel ?? const MethodChannel('campus.local'),
       _mode = initialDark
           ? CampusAppearanceMode.dark
           : CampusAppearanceMode.light,
       _welcomePending = welcomePending,
       _persistent = persistent;

  AppearanceController.memory({
    bool initialDark = true,
    bool welcomePending = false,
  }) : this(
         initialDark: initialDark,
         welcomePending: welcomePending,
         persistent: false,
       );

  final MethodChannel _channel;
  final bool _persistent;
  CampusAppearanceMode _mode;
  CampusAccent _accent = CampusAccent.blue;
  Color? _customAccent;
  bool _localExperienceActive = true;
  CampusReadingSize _readingSize = CampusReadingSize.standard;
  bool _welcomePending;
  bool _disposed = false;
  int _revision = 0;
  Future<void> _tail = Future.value();
  String? _saveError;

  CampusAppearanceMode get mode => _mode;
  CampusAccent get accent => _accent;
  Color? get customAccent => _customAccent;
  bool get localExperienceActive => _localExperienceActive;
  CampusReadingSize get readingSize => _readingSize;
  bool get isDark => mode == CampusAppearanceMode.system
      ? mode.resolveDark(
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
        )
      : mode == CampusAppearanceMode.dark;
  bool get welcomePending => _welcomePending;
  String? get saveError => _saveError;
  Future<void> get settled => _tail;

  /// This tiny read must never stall startup indefinitely. An older native
  /// host or a missing preference defaults to the original dark theme.
  Future<void> load() async {
    if (!_persistent || _disposed) return;
    final revision = _revision;
    try {
      final raw = await _channel
          .invokeMapMethod<String, Object?>('readAppearance')
          .timeout(const Duration(milliseconds: 800));
      if (raw == null || _disposed || revision != _revision) return;
      final dark = raw['dark'];
      final done = raw['welcomeDone'];
      final legacyMode = dark is bool
          ? (dark ? CampusAppearanceMode.dark : CampusAppearanceMode.light)
          : _mode;
      final nextMode = _parse(
        CampusAppearanceMode.values,
        raw['mode'],
        legacyMode,
      );
      final nextAccent = _parse(
        CampusAccent.values,
        raw['accent'],
        CampusAccent.blue,
      );
      final rawColor = raw['customAccent'];
      final nextCustom =
          rawColor is int && rawColor >= 0xFF000000 && rawColor <= 0xFFFFFFFF
          ? Color(rawColor)
          : null;
      final active = raw['localExperienceActive'];
      final nextActive = active is bool ? active : true;
      final nextReading = _parse(
        CampusReadingSize.values,
        raw['readingSize'],
        CampusReadingSize.standard,
      );
      final nextWelcome = done is bool ? !done : _welcomePending;
      if (nextMode != _mode ||
          nextAccent != _accent ||
          nextCustom != _customAccent ||
          nextActive != _localExperienceActive ||
          nextReading != _readingSize ||
          nextWelcome != _welcomePending) {
        _mode = nextMode;
        _accent = nextAccent;
        _customAccent = nextCustom;
        _localExperienceActive = nextActive;
        _readingSize = nextReading;
        _welcomePending = nextWelcome;
        notifyListeners();
      }
    } on MissingPluginException {
      // Widget/profile tools, or an old host, keep a working in-memory mode.
    } on PlatformException {
      // Appearance is independent of the primary data-load/error path.
    } on TimeoutException {
      // Avoid preventing entry to the existing offline forum.
    }
  }

  static T _parse<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final item in values) {
      if (item.name == raw) return item;
    }
    return fallback;
  }

  void setDark(bool value) =>
      setMode(value ? CampusAppearanceMode.dark : CampusAppearanceMode.light);

  void setMode(CampusAppearanceMode value) {
    if (_disposed || value == _mode) return;
    _mode = value;
    _changed();
  }

  void setAccent(CampusAccent value) {
    if (_disposed || (value == _accent && _customAccent == null)) return;
    _accent = value;
    _customAccent = null;
    _changed();
  }

  void setCustomAccent(Color value) {
    final opaque = Color(value.toARGB32() | 0xFF000000);
    if (_disposed || _customAccent == opaque) return;
    _customAccent = opaque;
    _changed();
  }

  /// Leave the LOCAL experience, not a remote school session. Keep all forum
  /// data and preferences. The gate remains closed on a subsequent launch.
  void leaveLocalExperience() {
    if (_disposed || !_localExperienceActive) return;
    _localExperienceActive = false;
    _changed();
  }

  void enterLocalExperience() {
    if (_disposed || _localExperienceActive) return;
    _localExperienceActive = true;
    _changed();
  }

  void setReadingSize(CampusReadingSize value) {
    if (_disposed || value == _readingSize) return;
    _readingSize = value;
    _changed();
  }

  void resetAppearance() {
    if (_disposed) return;
    if (_mode == CampusAppearanceMode.dark &&
        _accent == CampusAccent.blue &&
        _customAccent == null &&
        _readingSize == CampusReadingSize.standard) {
      if (_saveError != null) retrySave();
      return;
    }
    _mode = CampusAppearanceMode.dark;
    _accent = CampusAccent.blue;
    _customAccent = null;
    _readingSize = CampusReadingSize.standard;
    // Do not change welcomePending or any account/forum record.
    _changed();
  }

  void completeWelcome() {
    if (_disposed || !_welcomePending) return;
    _welcomePending = false;
    _changed();
  }

  void _changed() {
    _revision++;
    notifyListeners();
    if (_persistent) _enqueue();
  }

  void retrySave() {
    if (_persistent && !_disposed) _enqueue();
  }

  void _enqueue() {
    // Explicit legacy dark/light with default accent/text remains exactly
    // compatible with old native hosts. The new native reader/writer treats
    // absent optional values as the default, including reset.
    final custom =
        _mode == CampusAppearanceMode.system ||
        _accent != CampusAccent.blue ||
        _readingSize != CampusReadingSize.standard;
    final snapshot = <String, Object>{
      'dark': isDark,
      'welcomeDone': !_welcomePending,
      if (!_localExperienceActive) 'localExperienceActive': false,
      if (_customAccent != null) 'customAccent': _customAccent!.toARGB32(),
      if (custom) ...{
        'mode': _mode.name,
        'accent': _accent.name,
        'readingSize': _readingSize.name,
      },
    };
    _tail = _tail.then((_) async {
      try {
        await _channel.invokeMethod<void>('writeAppearance', snapshot);
        if (!_disposed && _saveError != null) {
          _saveError = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed && _saveError == null) {
          _saveError = '外观设置未能保存';
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;

  static AppearanceController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'AppearanceScope must be above the app.');
    return controller!;
  }
}
