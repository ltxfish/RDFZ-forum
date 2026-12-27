#!/usr/bin/env bash
# Build canonical RDFZ Forum v0.3.3 arm64 release-mode APK with existing key.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
[[ -s "$ROOT/keys/debug.keystore" ]] || {
  echo "A matching developer signing key is required: keys/debug.keystore" >&2
  echo "Use the explicitly named workflow preview mode for throwaway APKs." >&2
  exit 1
}
cd "$ROOT/v0.3.3"
T="$(cd "$ROOT/.." && pwd)/tools"
if [ -d "$T/flutter" ]; then
  export PATH="$T/flutter/bin:$T/jdk/bin:$PATH" PUB_CACHE="$T/pub-cache"
  export JAVA_HOME="$T/jdk" ANDROID_HOME="$T/android-sdk" ANDROID_SDK_ROOT="$T/android-sdk"
  export GRADLE_USER_HOME="$T/gradle-home"
fi
flutter pub get --enforce-lockfile
flutter build apk --no-pub --release --target-platform android-arm64 "$@"
ls -la build/app/outputs/flutter-apk/
