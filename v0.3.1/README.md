# 人大附中论坛 0.3.0（X 风格重建）

Flutter app, package `tweaxy` (based on MIT TweaXy/cross-platform), applicationId `campus.rdfz.forum`, version 0.3.0+4. Local-only data (channel `campus.local`).

Build: `flutter build apk --release --target-platform android-arm64`.
Signing: `android/app/build.gradle.kts` expects `../keys/debug.keystore` (Android debug key, public passwords "android"; not included in this zip) — same key as the 0.2.0 rebuild so 0.3.0 installs over it.
Tests: `flutter test` (store/format tests; golden harness needs `CJK_FONT_DIR` with NotoSansSC fonts).
