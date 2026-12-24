#!/usr/bin/env bash
# Build the rebuilt RDFZ Forum release APK (arm64).
# Uses the toolchain under ../tools if present, else whatever is on PATH.
set -euo pipefail
cd "$(dirname "$0")"
T="$(cd .. && pwd)/tools"
if [ -d "$T/flutter" ]; then
  export PATH="$T/flutter/bin:$T/jdk/bin:$PATH" PUB_CACHE="$T/pub-cache"
  export JAVA_HOME="$T/jdk" ANDROID_HOME="$T/android-sdk" ANDROID_SDK_ROOT="$T/android-sdk"
  export GRADLE_USER_HOME="$T/gradle-home"
fi
flutter pub get
flutter build apk --release --target-platform android-arm64 "$@"
ls -la build/app/outputs/flutter-apk/
