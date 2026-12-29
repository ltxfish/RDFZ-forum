> 以下内容为原版技术档案。离线测试版的实际使用和构建方式请查看 README.md。

# 0.3.3 advanced interaction preview (historical candidate)

The current 0.3.3+8 verification, signing and feature boundaries are in the repository-root README.

This isolated preview extends the previously verified 0.3.3 silky source
(`0a5907b89dbcd18bebe969ec070a9cbb5024d34e`). It is not a release, a backend,
an official school service, or an Android hardware performance claim.

## Joint design decisions

The group compared the supplied reference recordings with the real
Telegram and X interfaces and their official design guidance. The first
reference was an onboarding carousel, not a news feed. Its useful principles
are fixed control geometry, direct finger-retargeted shape motion, neutral
backgrounds and a single action color. The second reference showed rapid
navigation and a system edge-back affordance. The app deliberately does
not draw a duplicate operating-system arrow.

* **Content:** compact home header; explicit class and school tabs, all four
  previously available additional channels in an accessible menu; one
  central compose action. Normal posts have concise author/body/actions,
  without forced titles or repeated policy footnotes. The full actions are
  still available where authorized. Empty generated profile and group
  surfaces no longer duplicate the campus illustration or use a decorative
  multicolor gradient. Actual media retains its original color and aspect.
* **First use:** no more than three optional pages, original RDFZ mark
  changes into original communication/submission silhouettes by actual
  pager offset. Both skip and enter are available. No cloud, moderation or
  affiliation capability is inferred from an illustration.
* **Appearance:** light and dark are real app themes with context-resolved
  color roles across routes, not recolored screenshots. Appearance choice
  and completion of onboarding are stored separately from the forum data.
  A theme toggle uses a bounded, short-lived capture of the outgoing
  surface to reveal the one live theme from the actual control. It isn't
  a second Navigator, retained screenshot or network upload.
* **Pull-to-refresh:** six independent reviews compared an isolated
  indicator with a full-header logo flight, and chose a small, localized
  two-contour deformation of the existing RDFZ mark. The header mark
  stays fixed. Genuine pull distance, threshold, reversal, cancellation,
  pending work and actual completion drive the mark. No artificial
  minimum waiting period, fake review success, indefinite animation or
  copied X logo. In the final revision, the feed moves inside its fixed
  paint clip to create an actual pocket instead of placing the mark over
  the first author or post. The header stays fixed, native leading
  stretch is suppressed only here, and the media visibility coordinator
  observes the same paint translation even when the scroll offset does
  not change. Native scroll hit targets, class permissions and the
  single decoder boundary remain authoritative.
* **Navigation:** the existing route retains its content, form state and
  reduced-motion support. The pinned Flutter 3.32 framework's predictive
  back events are bridged without adding an app-side OEM edge arrow; the
  OS owns the system edge when present. Ordinary buttons and non-system
  input continue to work. Android 13+ OS/device behavior must still be
  checked on real hardware.
* **Media:** the genuine image source and its aspect/crop are shared across
  feed, detail and viewer. Fullscreen video remains a real local
  video_player path with bounded resources. The team explicitly declined a
  speculative decoder-retention optimization: only one lease, actual
  visibility/authorization and background release remain enforced.

Public design references (principles only; no copied branding):
- https://telegram.org/blog/crafting-android-design-and-more?setln=en
- https://help.x.com/en/using-x/x-timeline
- https://help.x.com/en/using-x/x-for-android-faqs
- https://developer.apple.com/design/human-interface-guidelines/dark-mode
- https://developer.apple.com/design/human-interface-guidelines/motion
- https://developer.android.com/design/ui/mobile/guides/patterns/predictive-back
- https://docs.flutter.dev/release/breaking-changes/android-predictive-back

## Data boundaries

The preview is an unofficial local student-community prototype. The
current app cannot actually send a school submission to an AI review
service or publish it to other students. The selected audience and
local-only outcome remain explicit at the point of submission; full rules
are available without repeating every explanation on every screen. An
approved public body never exposes another class's discussion, counts,
or reply controls. User posts, media and irreversible data-clear
confirmation remain separate from appearance preferences.

## Verify locally

Use Flutter 3.32.8 (Dart 3.8.1) and the checked-in lockfiles. From this
directory, resolve exact dependencies and run:

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub --concurrency=1 $(find test -maxdepth 1 -name '*_test.dart' ! -name '*golden*' | sort)
```

The historical screenshot/golden harness is for earlier designs and
is not treated as a golden of this preview. The current independent
quality harness uses actual app controls, matched synthetic fixtures,
real gesture time samples, permission assertions, and separate test
driver verification of video lifetime. A configured Android device is
still needed for real native video decoding, OS gesture/IME behavior,
accessibility services, install and frame timing. Do not infer hardware
FPS from a Flutter widget shell, encoded preview clip, or host wall
timing. Keep the verified package/signing policy and do not publish a
preview artifact as an official upgrade.

The independent tool/quality/ADVANCED-PROTOCOL.md describes the optional
matched workload and exact gesture/geometry checks. The tested product
revision is 3c87ccfe55c5995baf7dfe74a7401a9c326a16df; subsequent changes
to the archive contain only the independent QA harness and documentation.
