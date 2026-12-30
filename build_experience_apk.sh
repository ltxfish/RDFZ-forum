#!/usr/bin/env bash
# Optional, independent test package. Produces no replacement for installed r6fix/menu builds.
set -euo pipefail
cd "$(dirname "$0")/v0.3.12"
export ORG_GRADLE_PROJECT_parallelInstall=false
export ORG_GRADLE_PROJECT_experiencePreview=true
chmod +x android/gradlew
flutter pub get --enforce-lockfile
flutter build apk --no-pub --release --target-platform android-arm64
apk=build/app/outputs/flutter-apk/app-release.apk
tools="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/build-tools/35.0.0"
if [[ -x "$tools/apksigner" && -x "$tools/aapt" ]]; then
  "$tools/apksigner" verify "$apk"
  "$tools/aapt" dump badging "$apk" | grep -F "package: name='campus.rdfz.forum.offline.preview.ux27' versionCode='28'" >/dev/null
  permissions="$("$tools/aapt" dump permissions "$apk")"
  if grep -Fq android.permission.INTERNET <<< "$permissions"; then
    printf '%s\n' "Unexpected network permission in offline release." >&2; exit 1
  fi
else
  printf '%s\n' 'Cannot verify this build: set ANDROID_HOME or ANDROID_SDK_ROOT to the Android SDK with build-tools/35.0.0. Keep the APK local until verified.' >&2
  exit 2
fi
printf '%s\n' "$PWD/$apk"
