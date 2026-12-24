// 人大附中论坛 0.3.0 — app shell.
// SplashReveal (镂空开屏) -> HomeShell (XHomeScaffold + 4 tabs in IndexedStack).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/x_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge: the feed draws under the status bar (blurred strip) and
  // under the translucent bottom nav, as in X.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light, // Android
    statusBarBrightness: Brightness.dark, // iOS
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));
  await SystemChrome.setPreferredOrientations(
      const [DeviceOrientation.portraitUp]);

  // Show TweaXy's MIT notice in 设置和隐私 → 开源许可.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        <String>['TweaXy/cross-platform'], await rootBundle.loadString('LICENSE'));
  });

  // Use the shared singleton so parts that reach ForumStore.instance directly
  // see the same data as widgets reading ForumScope.
  final store = ForumStore.instance;
  // Load persisted data (MethodChannel 'campus.local' read). Do not block the
  // first frame: the splash covers the feed while it loads.
  unawaited(store.load());

  runApp(ForumApp(store: store));
}

class ForumApp extends StatelessWidget {
  const ForumApp({super.key, required this.store});

  final ForumStore store;

  @override
  Widget build(BuildContext context) {
    return ForumScope(
      store: store,
      child: MaterialApp(
        title: '人大附中论坛',
        debugShowCheckedModeBanner: false,
        theme: buildXTheme(),
        darkTheme: buildXTheme(),
        themeMode: ThemeMode.dark,
        onGenerateRoute: AppRoutes.onGenerateRoute,
        // SplashReveal paints the black layer with the 人 mark + ring and cuts
        // it away to reveal HomeShell underneath, then removes itself.
        home: const SplashReveal(child: HomeShell()),
      ),
    );
  }
}
