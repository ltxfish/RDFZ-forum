# Cinematic interaction and state QA (independent)

Source baseline: `0a5907b89dbcd18bebe969ec070a9cbb5024d34e`. Work in isolation and do not publish. Measure the same fixtures, fonts, logical dimensions and test cadence on both revisions. Widget tests and PNG captures are actual Flutter test-engine rendering, **not Android GPU/display FPS**. Reference recordings are user-provided and their video encoding rates cannot establish the app's native rendering frame rate.

## Welcome (original campus geometry, not third-party assets)
- Real first run opens welcome exactly once, continue/skip not blocked by decorative animation, completes to the real HomeShell. Confirm persisted completion on new app instance. Re-entry cannot accidentally destroy preferences, drafts or permissions.
- CTA/header/dot region positions and hit targets remain stable while the hero shape/illustration changes. Short horizontal drag reverses/cancels cleanly; a full swipe commits one page, and immediate reversal or next/skip works from the current visual state. Capture 0/25/50/75/100% actual images and compare geometric changes, not just final callbacks.
- Reduced-motion mode preserves all actions, focus, text and destination; suppress nonessential morph/reveal and long animation. Controls fit 320dp/200% font with status/navigation/keyboard insets and sensible scroll if needed.

## Theme and navigation
- Dark/light pages actually change their surface, text, dividers, control/icon roles and system-bar appearance; verify six real app pages, populated/empty/error and class/public states, no dark-only panels in the light design. Use the same content/CTA coordinates and readable contrast (regular text >=4.5:1; meaningful icons >=3:1). Inspect screenshots, not only ThemeData brightness.
- Reveal origin tied to the tapped control; actual raster mid-reveal shows new theme around the origin before distant areas (or old theme contracts toward the same origin). Keep CTA/route identity and geometry stable; rapid reversal from in-flight progress should not flash/remove the root or lose text/selection, scroll, interaction counters. No obsolete screenshot layer left or duplicate hit areas after completion. Theme preference persists; initial read/failure behavior explicit.
- Android native predictive back: verify pinned Flutter and Activity/manifest integration and supported platform route builder. Widget tests can validate synthetic route animation, cancellation and state, **not native OS edge-affordance or Android predictive gesture correctness**. If an actual compatible Android device is available, test both system edges, short cancel, long commit, rapid reverse, focused keyboard, pop guard/discard, and status/navigation bars. Do not draw a fake system arrow or intercept system-edge zones; OS version-specific visuals may vary. Fallback older Android button/gesture and reduced-motion remain functional.

## Original campus mark refresh
The six-agent consensus selected a fixed header, a single local original 人 mark cue, bounded contour deformation tied to actual pull distance, and real pending/completion semantics. Verify actual small pull/reversal/cancel without invoking refresh, long release invokes once, another drag during pending does not duplicate it, visible status changes when the real callback completes (no fabricated delay), failure retry and disposal. Reduced motion disables decorative pulse/articulation but retains action and state. Count repeated existing list Element builds separately from legitimate new row mounts caused by reverse scrolling. Do not claim a recreation of any protected third-party animation.

## Content and privacy
- Actual class feed, approved school feed, unauthorized cross-class fixture, same-class comments, compose rules/selection and local-only states must remain valid. UI does not hide a necessary audience/access warning behind color or a tiny label. `本班` immediate/local, `申请全校` retention + scope + AI/manual review boundary and unconnected local service must remain clear. School view doesn't expose private class comments or unavailable sharing. 48dp tappable area separate from glyph pixels; semantic actions and hidden counts available even if compact.
- Actual long-list pointer replay and reversing scroll, repeated like/bookmark, modal/route interruption and image Hero dismiss/cancel use identical preexisting synthetic 800-post+800-reply fixture at 60/90/120Hz virtual cadence. Keep host input+pump timings, build counts and repeated Element identities separate from physical frame timing. New startup/pref handling occurs before measurement. Preserve all runs and any regressions, not only favourable samples.
- Actual photo endpoints (same tag, source aspect, coordinate continuity), view/cancel/push-pop, private attachment guards. Active fake video lease stays single, still muted/pause/resume policy, released offscreen or background; if theme is only a visual change active player identity is retained, with no duplicate creation, unmuting or hidden playback. Native codec/display claims require native test device.

## Device gate
Use `tool/quality/SILKY-PROTOCOL.md` and the profile-only synthetic fixture entry from the base. Profile an actual compatible Android test device with measured refresh target and Flutter engine build/raster p50/p95/p99 plus Android Perfetto FrameTimeline for presented jank. Desktop/software raster (if any) not Android. No personal storage reads/writes or actual student content. Report absent hardware/SDK/toolchain honestly.


## Reproduce
Use the verified Flutter 3.32.8 / Dart 3.8.1 package lock and SDK. Set `CJK_FONT_DIR` to NotoSansSC-Regular.otf and NotoSansSC-Bold.otf and `FLUTTER_ROOT` to the Flutter SDK. Optional `RDFZ_ADVANCED_QA_DIR` writes actual image captures; MaterialIcons-Regular.otf must be installed in the SDK for screenshots.
```sh
flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/advanced_welcome_test.dart tool/quality/advanced_theme_pages_test.dart tool/quality/advanced_back_refresh_test.dart tool/quality/advanced_video_theme_test.dart
flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/silky_stress_test.dart
flutter test --no-pub --concurrency=1 --reporter=expanded tool/quality/workload_test.dart tool/quality/silky_reaction_locality_test.dart tool/quality/screens_test.dart
```
Legacy and compact apps use the same fixture and input replay, selecting the real class control through the compatible QA helper; legacy class selection was performed before timing. There is no Android display, native pointer source, codec or GPU presentation measurement in these results.
