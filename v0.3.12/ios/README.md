# RDFZ offline preview — iOS target
This iOS project is based on the official Flutter 3.32.8 Swift Runner template. Deployment target iOS 14.0 and iPadOS 14.0; bundle ID `campus.rdfz.forum.offline.ios`. Android project and Dart dependency lock are unchanged. No development team, provisioning profile, entitlement, distribution certificate, or Apple credentials are embedded.

The Runner hosts the existing Flutter UI and registers the same local channels. Local data and selected media live only in the application sandbox's Application Support/ForumLocal root (excluded from backup). The original forum icon and launch art derive from the existing Android vector resources. No remote-service entitlement, analytics, camera, network exception or broad photo-library permission is added. Existing media selection uses system pickers; a user chooses any export destination.

To validate on an authorized Mac with Xcode and the official Flutter 3.32.8 SDK:

1. In the app root, run `flutter pub get --enforce-lockfile` (add `--offline` only when the exact cache is already present).
2. Run `flutter build ios --simulator --debug --no-pub` for a compatible simulator. It creates the standard generated Flutter/Xcode config and plugin registrant.
3. After choosing a simulator UDID from the actual `xcrun simctl list devices available` output, run the native RunnerTests locally in the app root:

   ```sh
   SIM_UDID="<available simulator UDID>"
   xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner \
     -configuration Debug -destination "platform=iOS Simulator,id=$SIM_UDID" test
   ```

4. Run `flutter build ios --release --no-codesign --no-pub` to validate an unsigned device bundle. This is not a signed installable IPA.
5. For a real-device installation, select the appropriate Apple development team and compatible provisioning profile in Xcode. No signing identity is assumed.
6. Exercise the real startup/local save, media picker/preview/export, lifecycle, account separation and all existing routes on iPhone and iPad. Test actual IME and AVFoundation suspend/resume. Validate privacy-manifest requirements from Xcode's own archive diagnostics.

The Linux Flutter host can verify shared Dart behavior and static iOS project configuration, but cannot execute UIKit, Swift/Xcode builds, a simulator, native Xcode tests, signatures, Apple review or device installation. This target remains **source-level adaptation pending Mac/device verification** until those checks are actually run.
