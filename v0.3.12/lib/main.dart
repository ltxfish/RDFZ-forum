// 人大附中论坛 0.3.0 — app shell.
// SplashReveal (镂空开屏) -> HomeShell (XHomeScaffold + 4 tabs in IndexedStack).
import 'widgets/motion/boundary_ink.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/offline_login.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final appearance = AppearanceController();
  // The native launch drawable is black for every saved appearance. Keep
  // its light system icons until the first matching Flutter cover can reveal
  // the actual stored appearance (including a saved light theme).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(CampusPalette.dark.systemOverlay);
  await appearance.load();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);

  // Show TweaXy's MIT notice in 设置和隐私 → 开源许可.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(<String>[
      'TweaXy/cross-platform',
    ], await rootBundle.loadString('LICENSE'));
  });

  // This build has its own Android package and only uses device storage.
  appearance.prepareOfflineLogin();

  // Use the shared singleton so parts that reach ForumStore.instance directly
  // see the same data as widgets reading ForumScope.
  final store = ForumStore.instance;
  // Load persisted data (MethodChannel 'campus.local' read). Do not block the
  // first frame: the splash covers the feed while it loads.
  unawaited(store.load());

  runApp(ForumApp(store: store, appearance: appearance, nativeLaunch: true));
}

class ForumApp extends StatefulWidget {
  const ForumApp({
    super.key,
    required this.store,
    this.appearance,
    this.campusIdentities,
    this.usageHealth,
    this.nativeLaunch = false,
  });
  final bool nativeLaunch;
  final ForumStore store;

  /// Empty in the offline build. Only a verified service adapter may supply
  /// a public identity directory; this does not establish a session.
  final CampusIdentityDirectory? campusIdentities;

  /// Optional injection for actual lifecycle/clock tests. Native launches own
  /// the dedicated local controller; ordinary embeds remain unchanged.
  final UsageHealthController? usageHealth;

  /// The native entry point supplies the persisted controller. Standalone
  /// embed/test callers can opt in explicitly or get an already-entered
  /// in-memory dark shell.
  final AppearanceController? appearance;

  @override
  State<ForumApp> createState() => _ForumAppState();
}

class _ForumAppState extends State<ForumApp> with WidgetsBindingObserver {
  late AppearanceController _appearance;
  UsageHealthController? _usage;
  UsageHealthController? _usageFor(ForumApp value) =>
      value.usageHealth ??
      (value.nativeLaunch
          ? UsageHealthController(
              persistence: const NativeUsageHealthPersistence(),
            )
          : null);
  CampusAccent? _themeAccent;
  Color? _themeCustom;
  DockStyle? _themeStyle;
  MotionStyle? _themeMotion;
  bool? _themeBackdrop;
  Color? _observedCustom;
  bool _observedActive = true;
  late CampusAppearanceMode _observedMode;
  late bool _paintedDark;
  int _sessionEpoch = 0;
  BrandEntryOrigin? _brandDeparture;
  GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  late CampusAccent _observedAccent;
  late CampusReadingSize _observedReadingSize;
  void _prepareThemes() {
    final accent = _appearance.accent;
    final custom = _appearance.customAccent;
    final style = _appearance.dock;
    final hasBackdrop =
        _appearance.background != ForumBackground.plain &&
        _appearance.localExperienceActive;
    if (_themeAccent == accent &&
        _themeCustom == custom &&
        _themeStyle == style &&
        _themeMotion == _appearance.motion &&
        _themeBackdrop == hasBackdrop)
      return;
    _themeStyle = style;
    _themeMotion = _appearance.motion;
    _themeBackdrop = hasBackdrop;
    _themeAccent = accent;
    _themeCustom = custom;
    _lightTheme = buildXTheme(
      brightness: Brightness.light,
      accent: accent,
      customAccent: custom,
      style: style,
      hasBackdrop: hasBackdrop,
      motion: _appearance.motion,
    );
    _darkTheme = buildXTheme(
      accent: accent,
      customAccent: custom,
      style: style,
      hasBackdrop: hasBackdrop,
      motion: _appearance.motion,
    );
  }

  void _observeAppearance() {
    _observedMode = _appearance.mode;
    _paintedDark = _appearance.isDark;
    _observedAccent = _appearance.accent;
    _observedCustom = _appearance.customAccent;
    _observedActive = _appearance.localExperienceActive;
    if (!_observedActive) {
      widget.campusIdentities?.clear();
      widget.store.campusRestrictions?.clear();
    }
    _observedReadingSize = _appearance.readingSize;
    _appearance.addListener(_appearanceChanged);
  }

  void _appearanceChanged() {
    if (_observedMode != _appearance.mode) {
      _observedMode = _appearance.mode;
      // Explicit mode choices are applied by the existing reveal host. A new
      // follow-system mode chooses the actual current platform appearance.
      _paintedDark = _appearance.isDark;
    }
    if (_observedActive != _appearance.localExperienceActive) {
      _observedActive = _appearance.localExperienceActive;
      if (!_observedActive) _brandDeparture = null;
      _themeReveal.currentState?.finishForInteraction();
      // A local session boundary is deliberately unlike a theme update.
      // Dispose every old route immediately (draft editors, private scopes,
      // pending gestures/media) rather than animating their contents over the
      // sign-in screen. The underlying durable store is not erased.
      _sessionEpoch++;
      _navigatorKey = GlobalKey<NavigatorState>();
      // The successfully entered live home is itself the login confirmation.
      // Do not obscure its toolbar with a second transient success surface.
      _receiptNavigation = LocalReceiptNavigatorObserver();
      _navigationMotion = _MotionNavigatorObserver(
        () => _themeReveal.currentState?.finishForInteraction(),
      );
      // Re-entering the local experience does not re-assert an old remote
      // identity either. Only a future verified backend can do so.
      widget.campusIdentities?.clear();
      widget.store.campusRestrictions?.clear();
    }
    if (_observedAccent != _appearance.accent ||
        _observedCustom != _appearance.customAccent ||
        _observedReadingSize != _appearance.readingSize) {
      _observedAccent = _appearance.accent;
      _observedCustom = _appearance.customAccent;
      _observedReadingSize = _appearance.readingSize;
      // A changed accent/font geometry must never wait underneath an old
      // captured full-page theme reveal.
      _themeReveal.currentState?.finishForAppearancePreferenceChange();
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (!mounted || _appearance.mode != CampusAppearanceMode.system) return;
    final desired = _appearance.isDark;
    void apply(bool dark) {
      if (!mounted ||
          _appearance.mode != CampusAppearanceMode.system ||
          _appearance.isDark != dark ||
          _paintedDark == dark)
        return;
      setState(() => _paintedDark = dark);
    }

    final host = _themeReveal.currentState;
    if (host == null || (widget.nativeLaunch && !_saveStatusReady.value)) {
      apply(desired);
      return;
    }
    // The app renders its current system-derived palette until the actual
    // outgoing picture is captured. There is no preference write or fake
    // user tap. A rapid OS reversal cancels or reverses the same host.
    unawaited(
      host.requestAmbientTheme(
        toDark: desired,
        currentDark: _paintedDark,
        apply: apply,
      ),
    );
  }

  bool get _ownsAppearance => widget.appearance == null;
  final _themeReveal = GlobalKey<ThemeRevealHostState>();
  LocalReceiptNavigatorObserver _receiptNavigation =
      LocalReceiptNavigatorObserver();
  // On a real native launch, keep the matching launch cover full-sized.
  // A pending persistence warning becomes visible as soon as the cover
  // finishes, rather than drawing another surface over its first frame.
  late final ValueNotifier<bool> _saveStatusReady = ValueNotifier<bool>(
    !widget.nativeLaunch,
  );
  late _MotionNavigatorObserver _navigationMotion = _MotionNavigatorObserver(
    () => _themeReveal.currentState?.finishForInteraction(),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appearance = widget.appearance ?? AppearanceController.memory();
    _observeAppearance();
    _usage = _usageFor(widget);
  }

  @override
  void didUpdateWidget(covariant ForumApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appearance != widget.appearance) {
      _brandDeparture = null;
      _appearance.removeListener(_appearanceChanged);
      if (oldWidget.appearance == null) _appearance.dispose();
      _appearance = widget.appearance ?? AppearanceController.memory();
      _observeAppearance();
    }
    if (oldWidget.usageHealth != widget.usageHealth ||
        oldWidget.nativeLaunch != widget.nativeLaunch) {
      if (oldWidget.usageHealth == null) _usage?.dispose();
      _usage = _usageFor(widget);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appearance.removeListener(_appearanceChanged);
    if (_ownsAppearance) _appearance.dispose();
    if (widget.usageHealth == null) _usage?.dispose();
    _saveStatusReady.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    final app = CampusIdentityScope(
      viewerId: widget.store.campusSession.memberId,
      directory: widget.campusIdentities,
      child: AppearanceScope(
        controller: _appearance,
        child: ForumScope(
          store: widget.store,
          child: ListenableBuilder(
            listenable: _appearance,
            builder: (context, _) {
              _prepareThemes();
              return MaterialApp(
                title: '人大附中论坛',
                navigatorKey: _navigatorKey,
                debugShowCheckedModeBanner: false,
                scrollBehavior: const CampusScrollBehavior(),
                theme: _lightTheme,
                darkTheme: _darkTheme,
                themeMode: _paintedDark ? ThemeMode.dark : ThemeMode.light,
                // The reveal displays a brief snapshot over the *one* live theme
                // transition. There is no competing long color interpolation.
                themeAnimationDuration: Duration.zero,
                onGenerateRoute: AppRoutes.onGenerateRoute,
                navigatorObservers: [_navigationMotion, _receiptNavigation],
                builder: (context, child) {
                  final mq = MediaQuery.of(context);
                  final live = _SaveErrorLayout(
                    store: widget.store,
                    ready: _saveStatusReady,
                    onGeometryChanged: () =>
                        _themeReveal.currentState?.finishForInteraction(),
                    child: child ?? const SizedBox.shrink(),
                  );
                  // Always keep the same wrapper so changing text scale neither
                  // recreates the active Navigator nor drops editor/scroll state.
                  return MediaQuery(
                    data: mq.copyWith(
                      disableAnimations:
                          mq.disableAnimations ||
                          _appearance.motion == MotionStyle.off,
                      textScaler: _appearance.readingSize.applyTo(
                        mq.textScaler,
                      ),
                    ),
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: CampusPalette.of(context).systemOverlay,
                      child: ThemeRevealHost(
                        key: _themeReveal,
                        child: usage == null
                            ? live
                            : UsageHealthReminderHost(
                                controller: usage,
                                onGeometryChanged: () => _themeReveal
                                    .currentState
                                    ?.finishForInteraction(),
                                child: live,
                              ),
                      ),
                    ),
                  );
                },
                home: _AppearanceHome(
                  store: widget.store,
                  nativeLaunch: widget.nativeLaunch && _sessionEpoch == 0,
                  skipEntrySplash: _sessionEpoch > 0,
                  brandEntry: _brandDeparture,
                  onBrandDeparture: (origin) => _brandDeparture = origin,
                  onNativeLaunchComplete: () => _saveStatusReady.value = true,
                ),
              );
            },
          ),
        ),
      ),
    );
    return usage == null
        ? app
        : UsageHealthScope(
            controller: usage,
            child: UsageHealthLifecycle(controller: usage, child: app),
          );
  }
}

class _MotionNavigatorObserver extends NavigatorObserver {
  _MotionNavigatorObserver(this.interrupt);
  final VoidCallback interrupt;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      interrupt();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      interrupt();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      interrupt();
  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) => interrupt();
}

/// The optional introduction never resets, loads or re-seeds the user's
/// posts. Once finished, enter directly; subsequent normal launches retain
/// the existing short brand-to-header reveal.
class _AppearanceHome extends StatefulWidget {
  const _AppearanceHome({
    required this.store,
    required this.nativeLaunch,
    required this.skipEntrySplash,
    required this.onNativeLaunchComplete,
    required this.brandEntry,
    required this.onBrandDeparture,
  });
  final BrandEntryOrigin? brandEntry;
  final ValueChanged<BrandEntryOrigin?> onBrandDeparture;
  final ForumStore store;
  final bool nativeLaunch, skipEntrySplash;
  final VoidCallback onNativeLaunchComplete;
  @override
  State<_AppearanceHome> createState() => _AppearanceHomeState();
}

class _AppearanceHomeState extends State<_AppearanceHome> {
  bool _enteredFromWelcome = false;
  bool _showSignIn = false;
  bool _launchFinished = false;
  late bool _ready;
  void _loadChanged() {
    if (!_launchFinished && _ready != widget.store.loaded && mounted) {
      setState(() => _ready = widget.store.loaded);
    }
  }

  @override
  void initState() {
    super.initState();
    _ready = widget.store.loaded;
    widget.store.addListener(_loadChanged);
  }

  @override
  void didUpdateWidget(covariant _AppearanceHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_loadChanged);
      widget.store.addListener(_loadChanged);
      _ready = widget.store.loaded;
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_loadChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final palette = CampusPalette.of(context);
    final Widget content;
    if (controller.welcomePending) {
      void toggleTheme(Offset origin) => ThemeRevealHost.toggle(
        context,
        currentDark: controller.isDark,
        apply: controller.setDark,
        globalOrigin: origin,
      );
      void openSignIn() => setState(() => _showSignIn = true);
      content = _showSignIn
          ? PopScope(
              // The sign-in form is a stage of onboarding, not a second
              // authentication route. System back returns to introduction
              // after the platform has dismissed the keyboard.
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop &&
                    MediaQuery.viewInsetsOf(context).bottom == 0 &&
                    _showSignIn) {
                  setState(() => _showSignIn = false);
                }
              },
              child: CampusSignInPage(
                onLocalExperience: () {
                  _enteredFromWelcome = true;
                  controller.completeWelcome();
                },
                onBack: () => setState(() => _showSignIn = false),
                // Do not capture a theme-reveal snapshot of a sensitive
                // login form, even though its values are only transient.
                onThemeToggle: (_) => controller.setDark(!controller.isDark),
              ),
            )
          : CampusWelcome(
              onComplete: openSignIn,
              onSkip: openSignIn,
              onThemeToggle: toggleTheme,
            );
    } else if (!controller.localExperienceActive && controller.offlineLogin) {
      content = OfflineLogin(onBrandDeparture: widget.onBrandDeparture);
    } else if (!controller.localExperienceActive) {
      content = CampusSignInPage(
        onLocalExperience: () {
          _enteredFromWelcome = true;
          controller.enterLocalExperience();
        },
        localActionLabel: '继续本机体验',
        localPreferenceError: controller.saveError == null
            ? null
            : '退出状态暂未保存，重启前请重试。',
        onRetryLocalPreference: controller.retrySave,
        onThemeToggle: (_) => controller.setDark(!controller.isDark),
      );
    } else {
      final enter =
          widget.skipEntrySplash &&
          controller.offlineLogin &&
          !MediaQuery.disableAnimationsOf(context);
      // No outgoing profile or login screenshot. The new session has one
      // live home tree whose controller state survives every theme change.
      final origin = widget.brandEntry;
      content = enter && origin != null
          ? BrandEntryHandoff(
              key: const Key('home-login-entrance'),
              origin: origin,
              duration: Duration(
                milliseconds: controller.motion == MotionStyle.quick
                    ? 150
                    : 220,
              ),
              foreground: palette.primaryText,
              child: _LoadedHome(store: widget.store),
            )
          : KeyedSubtree(
              key: const Key('home-login-entrance'),
              // A scrolled-away source has no meaningful handoff. Paint the
              // real destination immediately rather than moving a whole page.
              child: _LoadedHome(store: widget.store),
            );
    }

    if (widget.nativeLaunch) {
      // Keep the wrapper mounted across welcome completion. This avoids an
      // accidental second splash and gives first-run and returning users the
      // same native-to-Flutter first frame. Welcome can render without posts.
      return SplashReveal(
        key: const ValueKey('native-launch-cover'),
        ready:
            controller.welcomePending ||
            !controller.localExperienceActive ||
            _ready,
        nativeHandoff: true,
        onFinished: () {
          _launchFinished = true;
          widget.onNativeLaunchComplete();
        },
        child: content,
        background: palette.background,
        exposeCanvas: palette.hasBackdrop,
        foreground: palette.primaryText,
      );
    }

    return widget.skipEntrySplash ||
            controller.welcomePending ||
            !controller.localExperienceActive ||
            _enteredFromWelcome
        ? content
        : SplashReveal(
            child: content,
            background: palette.background,
            exposeCanvas: palette.hasBackdrop,
            foreground: palette.primaryText,
          );
  }
}

/// A persistent storage failure is a real surface, not a tap-blocking
/// overlay. Observe only its value; ordinary reactions/writes leave the
/// Navigator untouched. The Navigator stays in a stable child slot, so a
/// warning appearing or resolving cannot replace a route, draft or focus.
class _SaveErrorLayout extends StatefulWidget {
  const _SaveErrorLayout({
    required this.store,
    required this.ready,
    required this.onGeometryChanged,
    required this.child,
  });
  final ForumStore store;
  final ValueListenable<bool> ready;
  final VoidCallback onGeometryChanged;
  final Widget child;

  @override
  State<_SaveErrorLayout> createState() => _SaveErrorLayoutState();
}

class _SaveErrorLayoutState extends State<_SaveErrorLayout> {
  String? _error;
  String? _current() => widget.ready.value && widget.store.loadError == null
      ? widget.store.saveError
      : null;

  @override
  void initState() {
    super.initState();
    _error = _current();
    widget.store.addListener(_changed);
    widget.ready.addListener(_changed);
  }

  void _changed() {
    final next = _current();
    if (!mounted || next == _error) return;
    // A captured themed surface no longer has the same layout. Prefer
    // the actual new scene over a stale image across its toolbar.
    widget.onGeometryChanged();
    setState(() => _error = next);
  }

  @override
  void didUpdateWidget(covariant _SaveErrorLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_changed);
      widget.store.addListener(_changed);
    }
    if (oldWidget.ready != widget.ready) {
      oldWidget.ready.removeListener(_changed);
      widget.ready.addListener(_changed);
    }
    _error = _current();
  }

  @override
  void dispose() {
    widget.ready.removeListener(_changed);
    widget.store.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final media = MediaQuery.of(context);
    final occupied = error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Always reserve the same two child slots. When no error is present,
        // the first has zero height and the full screen is returned to App.
        if (error == null)
          const SizedBox.shrink()
        else
          ColoredBox(
            color: CampusPalette.of(context).background,
            child: SafeArea(
              bottom: false,
              child: Semantics(
                key: const ValueKey('save-error-region'),
                liveRegion: true,
                container: true,
                child: Material(
                  color: CampusPalette.of(context).field,
                  elevation: 0,
                  child: Padding(
                    // Keep the retry button's own 48dp target; remove
                    // redundant outer bands rather than the safe inset.
                    padding: const EdgeInsets.fromLTRB(
                      CampusSpacing.inset,
                      CampusSpacing.micro,
                      CampusSpacing.related,
                      CampusSpacing.micro,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          // Long messages/large accessibility text keep a
                          // readable, scrollable report rather than forcing
                          // the entire interactive navigation out of view.
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: (media.size.height * .27).clamp(
                                48.0,
                                176.0,
                              ),
                            ),
                            child: SingleChildScrollView(
                              primary: false,
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: CampusPalette.of(context).primaryText,
                                ),
                              ),
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('save-error-retry'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.square(
                              CampusSpacing.minTouch,
                            ),
                          ),
                          onPressed: () => widget.store.save(),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          key: const ValueKey('stable-app-navigator-slot'),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The real safe-area top belongs to the warning when present.
              // Preserve left/right/bottom and the live keyboard insets;
              // routes need the actual remaining viewport, not a fictitious
              // full phone underneath the warning.
              final contentMedia = occupied
                  ? media.copyWith(
                      size: constraints.biggest,
                      padding: media.padding.copyWith(top: 0),
                      viewPadding: media.viewPadding.copyWith(top: 0),
                      systemGestureInsets: media.systemGestureInsets.copyWith(
                        top: 0,
                      ),
                    )
                  : media;
              return MediaQuery(data: contentMedia, child: widget.child);
            },
          ),
        ),
      ],
    );
  }
}

class _LoadedHome extends StatefulWidget {
  const _LoadedHome({required this.store});
  final ForumStore store;
  @override
  State<_LoadedHome> createState() => _LoadedHomeState();
}

class _LoadedHomeState extends State<_LoadedHome> {
  ForumStore get store => widget.store;
  late (bool, String?, int) _gate;
  (bool, String?, int) _snapshot() =>
      (store.loaded, store.loadError, store.resetEpoch);

  @override
  void initState() {
    super.initState();
    _gate = _snapshot();
    store.addListener(_changed);
  }

  void _changed() {
    final next = _snapshot();
    if (_gate != next && mounted) setState(() => _gate = next);
  }

  @override
  void didUpdateWidget(covariant _LoadedHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != store) {
      oldWidget.store.removeListener(_changed);
      _gate = _snapshot();
      store.addListener(_changed);
    }
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!store.loaded)
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(semanticsLabel: '正在读取本机数据'),
        ),
      );
    if (store.loadError != null)
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(store.loadError!, textAlign: TextAlign.center),
                  FilledButton(
                    onPressed: store.load,
                    child: const Text('重新读取'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: const Text('清除原有本机数据？'),
                          content: const Text('只有无法恢复且确认不要原数据时才选择此项。删除后无法恢复。'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, false),
                              child: const Text('取消'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: const Text('清除'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) await store.resetLocal();
                    },
                    child: const Text('清除数据并重新开始'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    return HomeShell(key: ValueKey((store, store.resetEpoch)));
  }
}
