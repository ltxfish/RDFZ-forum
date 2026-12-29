# Reproducible performance and UX checks

All fixtures are generated or shipped demo content. No real student data, network service, device ID or credentials are required. Keep this opt-in suite outside ordinary widget tests to avoid changing production dependencies or UI.

## Host-only: repeat the same scenario
From the Flutter package directory, run each revision at least three times, one test process at a time, on the same host and Flutter version:

```sh
flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/workload_test.dart
flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/screens_test.dart
RDFZ_STRESS_LAYOUT=1 CJK_FONT_DIR=/path/to/font-pair flutter test --no-pub --concurrency=1 tool/quality/screens_test.dart
```

The workload loads 800 class posts and 800 replies via the normal local-read channel, selects the class feed, moves the real scrollable with a finger gesture (12 warm-up + 60 measured steps), then toggles one visible post's like through the actual store. It asserts the movement, class filter and updated row. The picture every twelfth fixture post is the packaged 1920×960 campus photo; the separate image tests measure decoding/resizing. The `RDFZ_WORKLOAD_JSON` line reports debug dirty-element builds and post-row builds, mounted rows including offstage pages, plus host wall times. Dirty-element counts include both initial builds and rebuilds, not distinct widgets. Construction counts are more stable than wall time.

The 16 ms supplied to `pump` advances **a virtual clock**. Host stopwatch measurements include Flutter test/VM scheduling, input, build and layout; they are NOT Android FPS, raster time, presentation time, 60/120 Hz compliance, or cold device launch time. Mount timing excludes engine process launch and storage I/O. Do not convert these numbers to FPS. Use distribution-of-runs and identical workloads; report neutral/regressed measures too.

The screen test navigates six actual pages (home, search, bookmarks, profile, post detail, composer), uses a fake keyboard inset while editing local sample text and returns from detail. The 320 dp/200% option asserts no overflow. For CJK screenshots set `CJK_FONT_DIR` containing available NotoSansSC-Regular.otf / NotoSansSC-Bold.otf, and `RDFZ_SCREEN_DIR` to an empty output directory. Rendering is the Flutter Linux test engine, not a phone screenshot or actual system keyboard. Never export real class posts for examples.

## Physical device protocol (not automatically performed)
Use the same Android phone, actual refresh rate, resolution, thermal state, fixture dataset, release-compatible codec and test sequence on both revisions. Preload demo posts from a local test fixture; do not benchmark personal data. Begin from a fresh process; use a consistent cold/warm image-cache policy. Test at the display's actual 60/90/120 Hz target; do not assume 120 Hz support. For each run:

```sh
flutter run --profile -d DEVICE -t tool/quality/device_profile.dart --dart-define=RDFZ_SCENARIO=class_feed_drag --dart-define=RDFZ_WARMUP_SECONDS=8 --dart-define=RDFZ_SAMPLE_SECONDS=20
```

Starting with the first engine frame, warm up for 8s, then perform the chosen scenario for 20s. Trials: class feed drag; mixed photos/short local videos; push/pop details and compose; cursor/IME, app background and resume. Repeat at least 5 aligned trials. Record returned `RDFZ_DEVICE_PROFILE` JSON: Flutter build/raster p50, p95, p99 and either-stage over-budget count. The pipeline-latency measure includes overlap; it is not “dropped frames.” No events appear when a screen is idle, so sample count is not refresh rate. For *displayed* frame pacing and native media, use Android Perfetto/FrameTimeline on a compatible physical device, check decoder/texture release, audibility and memory, and record method/device. A widget test or sampled Flutter movie cannot certify H.264/HEVC codec behavior, native texture presentation or real FPS.

Independent inline-video QA: `flutter test --no-pub test/video_visibility_independent_test.dart`. This mounts a real scroll view and routes over a synthetic player. It covers a single active muted-first lease; rapid scrolling without opening passing clips; releasing on route cover, app inactivity and offscreen; resuming; late initialization; explicit play when reduced motion is enabled; and an unauthorized video never mounting or reaching a player while a permitted control does. It does not decode a movie or test a native texture.

Optional: `RDFZ_BUILD_COMPOSITION=1 flutter test --no-pub tool/quality/workload_test.dart` reports scroll build counts by widget type, repeated element identity and nearest named chrome/tile/action ancestor. Use a separate run for this diagnosis; the instrumentation changes wall-clock timings. `flutter test --no-pub tool/quality/action_keyboard_test.dart` also compares real pixels before/after Tab focus and checks Enter, Space, touch and non-button count semantics at 320dp/200%.
