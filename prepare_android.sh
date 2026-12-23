#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

command -v flutter >/dev/null 2>&1 || {
  echo "Flutter SDK پیدا نشد. این اسکریپت فقط پروژه را آماده می‌کند و Flutter را نصب نمی‌کند." >&2
  echo "روی Ubuntu در همین پوشه اجرا کنید: sudo bash setup_ubuntu_android_build.sh" >&2
  echo "اگر دستور را دستی اجرا می‌کنید، از ./prepare_android.sh استفاده کنید." >&2
  exit 1
}

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

# Flutter create generates the platform folders; preserve the custom application files.
cp pubspec.yaml "$TMP_DIR/pubspec.yaml"
cp -a lib "$TMP_DIR/lib"
cp -a assets "$TMP_DIR/assets"

if [[ ! -x android/gradlew ]]; then
  flutter create --platforms=android --org com.beshkan --project-name beshkan_vpn_client .
fi

cp "$TMP_DIR/pubspec.yaml" pubspec.yaml
rm -rf lib assets
cp -a "$TMP_DIR/lib" lib
cp -a "$TMP_DIR/assets" assets

mkdir -p android/app/src/main/res/drawable-nodpi
for density in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  mkdir -p "android/app/src/main/res/mipmap-${density}"
  cp assets/beshkan-app-icon.png "android/app/src/main/res/mipmap-${density}/ic_launcher.png"
  # Status bar / notification icons must be a flat white-on-transparent
  # silhouette (Android requirement since Lollipop) -- reusing the colorful
  # launcher icon here is exactly what renders as a blank white square on
  # MIUI and other strict OEM skins. This is a separate, pre-generated asset.
  mkdir -p "android/app/src/main/res/drawable-${density}"
  cp "assets/notification-icon/ic_stat_notify-${density}.png" "android/app/src/main/res/drawable-${density}/ic_stat_notify.png"
done
cp assets/beshkan-app-icon.png android/app/src/main/res/drawable-nodpi/beshkan_launcher.png

# The notification icon is only ever referenced dynamically at runtime via
# Resources.getIdentifier(), never from a manifest/XML/code reference AAPT2
# can see statically -- release builds' resource shrinker treats that as
# "unused" and strips it, which silently breaks the app's own VPN
# notification (Android then falls back to its own generic one). This keep
# rule is the standard, documented fix for exactly this situation.
mkdir -p android/app/src/main/res/raw
cat > android/app/src/main/res/raw/keep.xml << 'KEEPXML'
<?xml version="1.0" encoding="utf-8"?>
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_stat_notify" />
KEEPXML

cp android-template/AndroidManifest.xml android/app/src/main/AndroidManifest.xml

# Quick Settings tile support: a custom MainActivity (bridges the tile's
# launch intent to Dart via a method channel) and the TileService itself.
# flutter create only generates the default MainActivity.kt on the very
# first run, so these must be (re)placed into the generated package
# directory on every run to stay in sync with android-template/.
KOTLIN_PKG_DIR="android/app/src/main/kotlin/com/beshkan/beshkan_vpn_client"
mkdir -p "$KOTLIN_PKG_DIR"
cp android-template/MainActivity.kt "$KOTLIN_PKG_DIR/MainActivity.kt"
cp android-template/BeshkanQuickTileService.kt "$KOTLIN_PKG_DIR/BeshkanQuickTileService.kt"
# Shared connection state (tile + widget) and the home-screen widget with its layout / drawables / provider info.
cp android-template/BeshkanVpnState.kt "$KOTLIN_PKG_DIR/BeshkanVpnState.kt"
cp android-template/BeshkanWidgetProvider.kt "$KOTLIN_PKG_DIR/BeshkanWidgetProvider.kt"
cp -a android-template/res/. android/app/src/main/res/

flutter pub get

echo
echo "آماده شد. برای ساخت APK گوشی‌های جدید (arm64) اجرا کنید:"
echo "  flutter build apk --release --target-platform android-arm64"
echo "مسیر خروجی: build/app/outputs/flutter-apk/app-release.apk"
echo "API پیش‌فرض: https://beshkan.projebesaz.com"
