import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/settings/campus_service_status_page.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/boundary_ink.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';

import 'campus_backend.dart';

typedef CampusAuthenticatedBuilder =
    Widget Function(BuildContext context, CampusSessionController session);

/// Production entry owns the real authentication boundary. It deliberately
/// does not construct ForumStore, seed accounts, legacy snapshots, or any
/// local/demo message queue. Appearance is the only cross-account preference.
class CampusOnlineApp extends StatefulWidget {
  const CampusOnlineApp({
    super.key,
    required this.appearance,
    required this.session,
    required this.authenticatedBuilder,
    this.servicePageBuilder,
    this.nativeLaunch = false,
    this.usageHealth,
  });

  final AppearanceController appearance;
  final CampusSessionController session;
  final CampusAuthenticatedBuilder authenticatedBuilder;
  final WidgetBuilder? servicePageBuilder;
  final bool nativeLaunch;
  final UsageHealthController? usageHealth;

  @override
  State<CampusOnlineApp> createState() => _CampusOnlineAppState();
}

class _CampusOnlineAppState extends State<CampusOnlineApp>
    with WidgetsBindingObserver {
  late int _epoch;
  late bool _dark;
  late bool _showWelcome;
  CampusAccent? _accent;
  Color? _custom;
  late CampusReadingSize _reading;
  CampusAppearanceMode? _mode;
  late ThemeData _light, _night;
  GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();
  final _theme = GlobalKey<ThemeRevealHostState>();
  LocalReceiptNavigatorObserver _receipts = LocalReceiptNavigatorObserver();
  late _CampusOnlineNavigationObserver _navigation =
      _CampusOnlineNavigationObserver(
        () => _theme.currentState?.finishForInteraction(),
      );
  bool _nativeFinished = false;
  UsageHealthController? _usage;

  @override
  void initState() {
    super.initState();
    final appearance = widget.appearance;
    _epoch = widget.session.epoch;
    _dark = appearance.isDark;
    _mode = appearance.mode;
    _reading = appearance.readingSize;
    _showWelcome = appearance.welcomePending && widget.session.session == null;
    _nativeFinished = !widget.nativeLaunch;
    _usage =
        widget.usageHealth ??
        (widget.nativeLaunch
            ? UsageHealthController(
                persistence: const NativeUsageHealthPersistence(),
              )
            : null);
    WidgetsBinding.instance.addObserver(this);
    appearance.addListener(_appearanceChanged);
    widget.session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (!mounted) return;
    if (_epoch != widget.session.epoch) {
      // No outgoing transition containing another account's content. Replace
      // the complete Navigator including detail/media/editor/HUD scopes.
      _theme.currentState?.finishForInteraction();
      _epoch = widget.session.epoch;
      _navigator = GlobalKey<NavigatorState>();
      _receipts = LocalReceiptNavigatorObserver();
      _navigation = _CampusOnlineNavigationObserver(
        () => _theme.currentState?.finishForInteraction(),
      );
      _showWelcome = false;
      _nativeFinished = true;
    }
    setState(() {});
  }

  void _appearanceChanged() {
    if (!mounted) return;
    final a = widget.appearance;
    if (_mode != a.mode) {
      _mode = a.mode;
      _dark = a.isDark;
    }
    if (_accent != a.accent ||
        _custom != a.customAccent ||
        _reading != a.readingSize) {
      _reading = a.readingSize;
      _theme.currentState?.finishForAppearancePreferenceChange();
    }
    setState(() {});
  }

  @override
  void didChangePlatformBrightness() {
    final a = widget.appearance;
    if (!mounted || a.mode != CampusAppearanceMode.system) return;
    final desired = a.isDark;
    void apply(bool dark) {
      if (!mounted || a.mode != CampusAppearanceMode.system || a.isDark != dark)
        return;
      setState(() => _dark = dark);
    }

    final host = _theme.currentState;
    if (host == null || !_nativeFinished) {
      apply(desired);
    } else {
      unawaited(
        host.requestAmbientTheme(
          toDark: desired,
          currentDark: _dark,
          apply: apply,
        ),
      );
    }
  }

  void _prepareThemes() {
    final a = widget.appearance;
    if (_accent == a.accent && _custom == a.customAccent) return;
    _accent = a.accent;
    _custom = a.customAccent;
    _light = buildXTheme(
      brightness: Brightness.light,
      accent: a.accent,
      customAccent: a.customAccent,
    );
    _night = buildXTheme(accent: a.accent, customAccent: a.customAccent);
  }

  void _finishWelcome() {
    if (!_showWelcome) return;
    widget.appearance.completeWelcome();
    setState(() => _showWelcome = false);
  }

  void _openService(BuildContext context) {
    Navigator.of(context).push(
      ForumMaterialPageRoute<void>(
        builder:
            widget.servicePageBuilder ?? (_) => const CampusServiceStatusPage(),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.appearance.removeListener(_appearanceChanged);
    widget.session.removeListener(_sessionChanged);
    if (widget.usageHealth == null) _usage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _prepareThemes();
    final a = widget.appearance;
    final app = CampusBackendScope(
      controller: widget.session,
      child: AppearanceScope(
        controller: a,
        child: MaterialApp(
          title: '人大附中论坛',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigator,
          navigatorObservers: [_receipts, _navigation],
          scrollBehavior: const CampusScrollBehavior(),
          theme: _light,
          darkTheme: _night,
          themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                textScaler: a.readingSize.applyTo(mq.textScaler),
              ),
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: CampusPalette.of(context).systemOverlay,
                child: ThemeRevealHost(
                  key: _theme,
                  child: _usage == null
                      ? (child ?? const SizedBox.shrink())
                      : UsageHealthReminderHost(
                          controller: _usage!,
                          onGeometryChanged: () =>
                              _theme.currentState?.finishForInteraction(),
                          child: child ?? const SizedBox.shrink(),
                        ),
                ),
              ),
            );
          },
          home: Builder(
            builder: (context) {
              final p = CampusPalette.of(context);
              final Widget child;
              if (widget.session.session != null) {
                child = widget.authenticatedBuilder(context, widget.session);
              } else if (_showWelcome) {
                child = CampusWelcome(
                  production: true,
                  onComplete: _finishWelcome,
                  onSkip: _finishWelcome,
                  onThemeToggle: (origin) => ThemeRevealHost.toggle(
                    context,
                    currentDark: a.isDark,
                    apply: a.setDark,
                    globalOrigin: origin,
                  ),
                );
              } else {
                child = CampusSignInPage(
                  key: ValueKey('online-sign-in-$_epoch'),
                  // This button is not built when remote is supplied.
                  onLocalExperience: () {},
                  remote: widget.session,
                  onThemeToggle: (_) => a.setDark(!a.isDark),
                  onServiceSettings: () => _openService(context),
                );
              }
              // Only the initial native hand-off. Identity changes must not
              // replay old private content in a splash snapshot.
              return widget.nativeLaunch && !_nativeFinished
                  ? SplashReveal(
                      ready: true,
                      nativeHandoff: true,
                      background: p.background,
                      foreground: p.primaryText,
                      onFinished: () {
                        if (mounted) _nativeFinished = true;
                      },
                      child: child,
                    )
                  : child;
            },
          ),
        ),
      ),
    );
    final usage = _usage;
    return usage == null
        ? app
        : UsageHealthScope(
            controller: usage,
            child: UsageHealthLifecycle(controller: usage, child: app),
          );
  }
}

class _CampusOnlineNavigationObserver extends NavigatorObserver {
  _CampusOnlineNavigationObserver(this.interrupt);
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
