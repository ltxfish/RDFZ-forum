#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/v0.3.12"
# The default here matches the distributed, side-by-side APK.
export ORG_GRADLE_PROJECT_parallelInstall="${ORG_GRADLE_PROJECT_parallelInstall:-true}"
flutter pub get --enforce-lockfile
flutter build apk --no-pub --release --target-platform android-arm64
apk="$PWD/build/app/outputs/flutter-apk/app-release.apk"
bt="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/build-tools/35.0.0"
if [[ -x "$bt/apksigner" && -x "$bt/aapt" ]]; then
  "$bt/apksigner" verify "$apk"
  permissions="$("$bt/aapt" dump permissions "$apk")"
  if grep -q 'android.permission.INTERNET' <<< "$permissions"; then
    echo "Unexpected INTERNET permission in offline release." >&2
    exit 1
  fi
fi
printf '%s\n' "$apk"
