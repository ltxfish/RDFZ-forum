# Interaction smoothness regression protocol

**No refresh-rate guarantee follows from widget tests.** `silky_stress_test.dart` uses actual app widgets, synthetic pointer events, the test engine's virtual clock and a fake local video driver. Host stopwatch samples include input dispatch plus debug `pump`, not hardware vsync, Flutter build/raster duration or screen presentation. The nominal frame intervals (16.667/11.111/8.333 ms at 60/90/120 Hz) just define replay cadence and a *diagnostic* comparison threshold for host step time. Never translate this into FPS or dropped frames. A high-contention host can skew wall timings; compare independently repeated trials and build counts and inspect regression scenarios rather than claiming isolated percentages as device performance.

## Deterministic replay

Run each revision in independent clean checkouts on the same machine/Flutter SDK, serially, and keep the exact protocol source. Use Flutter 3.32.8/Dart 3.8.1 and locked dependency versions. If loading actual Chinese font files, provide the same NotoSansSC-Regular.otf and NotoSansSC-Bold.otf through `CJK_FONT_DIR` in baseline and candidate (the run output records whether loaded). The fixture is 800 synthetic posts + 800 synthetic replies; 396×880 dp at DPR2 with status/navigation insets; a sample campus photo and mock video paths are distributed in the class feed. Another class is hidden. Same card order follows a fixed fixture clock. No real student data, movie or external URL is used.

```sh
# Repeat 3 times as separate processes for both revisions:
CJK_FONT_DIR=/path/to/qa/fonts flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/silky_stress_test.dart
# Or just one replay cadence, e.g. 120 synthetic Hz:
RDFZ_REPLAY_HZ=120 CJK_FONT_DIR=/path/to/qa/fonts flutter test --no-pub --concurrency=1 tool/quality/silky_stress_test.dart
flutter test --no-pub tool/quality/silky_reaction_locality_test.dart
# Candidate only: enforce unchanged mounted cards retain identity and do not rebuild.
RDFZ_REQUIRE_TILE_LOCALITY=1 flutter test --no-pub tool/quality/silky_reaction_locality_test.dart
```

Each replay exercises the same physical gesture distance and target velocity across nominal refresh rates; touch slop and pointer sampling quantization slightly vary effective distance across rates, so only compare baseline/candidate **within** each rate. Work includes two-second long drag and finger reversal/release, 8 rapid likes and 6 rapid bookmarks with each model change asserted, six actual bottom navigation taps, three detail pushes interrupted by pop, an actual short edge-swipe cancel + long edge-swipe commit, compose inset and route lifecycle, photo Hero entry + short/long drag, and active video foreground/background/cover/resume. Output `RDFZ_SILKY_STRESS` contains measured p50/p95/p99 host microsecond-derived step duration, number over *nominal* budget, total builds and repeated Element identity (not Flutter's unreliable debug builtOnce flag), visible PostTile builds and repeated PostTile builds. A synthetic controller positive control must actively play; no more than one open/playing driver, all disposed with no violations.

`RDFZ_REACTION_LOCALITY` specifically prints card IDs (only generated fixture IDs), target build counts and neighboring widget identity/rebuild changes. The strict gate is for the optimized candidate, not the baseline. It requires model *and* displayed card state to change, hence cannot pass by swallowing input.

## Physical device (not part of debug replay)

Use a disposable test device, never overwrite a user's production install. Run actual Flutter profile mode on a device with verified 60/90/120 Hz support. Target `tool/quality/silky_device_profile.dart` builds in-memory synthetic storage only; it doesn't read or write the installed forum's records. A dedicated test clip may be explicitly supplied at an app-private `/forum_media/video-...mp4` path via `RDFZ_LOCAL_QA_VIDEO` (file must exist and pass the production path guard); otherwise no actual video is loaded. Avoid personal images/videos.

```sh
flutter run --profile -d DEVICE -t tool/quality/silky_device_profile.dart \
  --dart-define=RDFZ_SCENARIO=class_drag \
  --dart-define=RDFZ_WARMUP_SECONDS=8 --dart-define=RDFZ_SAMPLE_SECONDS=20
```

Starting with the first engine frame, warm up 8 seconds; replay exactly the designated scenario for 20s. Repeat independent experiments with the same refresh settings, device model, thermal/power mode, renderer and cache state. Record `RDFZ_SILKY_DEVICE` output, samples, platform, reported display Hz, build/raster p50/p95/p99 and over-budget stage counts for all three intervals. A measured Flutter stage budget overrun isn't necessarily a missed screen-present interval. Frame timing batches are filtered by engine timestamp; idle gaps do not imply low FPS. For true displayed FPS/jank, collect Android Perfetto/FrameTimeline (~20s) alongside the same interactions and observe actual codec playback, release and memory. Do not claim real frame timings until executed on such a runtime.
