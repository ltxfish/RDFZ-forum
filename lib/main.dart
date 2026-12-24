// 人大附中论坛 — main library.
// Reconstructed from the release APK (see RECOVERY_NOTES.md).
//
// Evidence: the AOT snapshot puts _ComposerState, _GroupEditorState,
// _HomePage2State and _SearchScreenState in ONE Dart library (same private-name
// key @487110459), while their source URIs are different files. That only
// happens with `part` files, so main.dart is rebuilt as the library and
// forum.dart / compose.dart / groups.dart / homepage_mobile.dart as its parts.
// (Which file is the library root is inferred.)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'brand.dart';
import 'components/AppBar/appbar.dart';
import 'components/AppBar/tabbar.dart';
import 'components/HomePage/Tweet/tweet.dart';
import 'models/tweet.dart';

part 'forum.dart';
part 'compose.dart';
part 'groups.dart';
part 'components/HomePage/MobileComponents/homepage_mobile.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ForumApp());
}

/// Root widget. Name `ForumApp` is exact (from snapshot).
class ForumApp extends StatelessWidget {
  const ForumApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Launcher/splash are pure black with a white mark (exact, from the APK
    // resources), so the app theme is rebuilt as a black, X-like dark theme.
    const accent = Color(0xFF1D9BF0);
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
    ).copyWith(surface: Colors.black, primary: accent);
    return MaterialApp(
      title: '人大附中论坛',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: Colors.black,
        dividerColor: const Color(0xFF2F3336),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.black,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      theme: ThemeData(useMaterial3: true, colorScheme: scheme),
      home: Launch(child: const HomePageMobile()),
    );
  }
}
