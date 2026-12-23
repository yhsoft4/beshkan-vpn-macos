#!/usr/bin/env bash
# Local (Windows / Git Bash) test build of the Android app in a SHORT path (Windows path-length limits break native builds in long folders).
# The result is signed with Flutter's DEBUG key: good for checking that the project compiles and runs, NOT for giving to users
# (users get the APK built on the Ubuntu server with the official signing key, otherwise they could not update over it).
set -Eeuo pipefail
export PATH="${FLUTTER_BIN:-/c/Users/SimorghPC/flutter-sdk/flutter/bin}:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true CI=true
export JAVA_HOME="C:\\Program Files\\Microsoft\\jdk-17.0.20.101-hotspot"
export ANDROID_HOME="C:\\Users\\SimorghPC\\android-sdk" ANDROID_SDK_ROOT="C:\\Users\\SimorghPC\\android-sdk"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DST="${BESHKAN_TEST_BUILD_DIR:-/c/bk/apk}"
rm -rf "$DST"
mkdir -p "$DST"
for item in pubspec.yaml analysis_options.yaml lib assets android-template prepare_android.sh; do cp -a "$SRC/$item" "$DST/$item"; done
cd "$DST"
echo "== prepare"
bash ./prepare_android.sh
echo "== patch gradle (NDK 28.2.13676358, minSdk 23, same as the Ubuntu build)"
python - <<'PY'
from pathlib import Path
for name in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    p = Path(name)
    if not p.exists():
        continue
    s = p.read_text()
    s = s.replace('ndkVersion = flutter.ndkVersion', 'ndkVersion = "28.2.13676358"')
    s = s.replace('ndkVersion = "27.0.12077973"', 'ndkVersion = "28.2.13676358"')
    s = s.replace('minSdk = flutter.minSdkVersion', 'minSdk = maxOf(23, flutter.minSdkVersion)')
    s = s.replace('ndkVersion flutter.ndkVersion', 'ndkVersion "28.2.13676358"')
    s = s.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 23')
    p.write_text(s)
    print("patched", name)
PY
echo "== build"
flutter build apk --release --no-pub --target-platform android-arm64 --dart-define=BESHKAN_API_BASE_URL=https://beshkan.projebesaz.com
echo "== done"
ls -la build/app/outputs/flutter-apk/
