#!/usr/bin/env bash
set -Eeuo pipefail

# Resume an Android build after Flutter/Android SDK have already been installed
# by setup_ubuntu_android_build.sh. Unlike a from-scratch setup, this script must
# also refresh the Dart source (lib/, pubspec.yaml, assets/, the Android manifest
# template) from this extracted ZIP into the build project before compiling --
# otherwise Gradle silently rebuilds whatever code was copied there on the very
# first setup run, and any fix shipped in a newer ZIP never reaches the APK.
# Run as root from the extracted Android project directory.

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_USER="${BUILD_USER:-apkbuild}"
BUILD_HOME="$(getent passwd "$BUILD_USER" | cut -d: -f6 || true)"
[[ -n "$BUILD_HOME" ]] || BUILD_HOME="/home/${BUILD_USER}"
BUILD_DIR="${BUILD_DIR:-${BUILD_HOME}/beshkan-android}"
FLUTTER_HOME="${FLUTTER_HOME:-/opt/flutter}"
ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
NDK_VERSION="28.2.13676358"
API_BASE="${BESHKAN_API_BASE_URL:-https://beshkan.projebesaz.com}"
KEYSTORE_DIR="/opt/beshkan-android-signing"
KEYSTORE_PATH="$KEYSTORE_DIR/release.keystore"
KEYSTORE_PASS_FILE="$KEYSTORE_DIR/release.keystore.password"

say() { printf '\n[Beshkan Android] %s\n' "$*"; }
fail() { printf '\n[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "اجرا با root لازم است: sudo bash retry_ubuntu_build.sh"
[[ -x "$FLUTTER_HOME/bin/flutter" ]] || fail "Flutter در $FLUTTER_HOME پیدا نشد؛ ابتدا setup_ubuntu_android_build.sh را اجرا کنید."
[[ -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]] || fail "Android SDK command-line tools پیدا نشد؛ ابتدا setup_ubuntu_android_build.sh را اجرا کنید."
[[ -d "$BUILD_DIR/android" ]] || fail "پروژهٔ آمادهٔ Android پیدا نشد: $BUILD_DIR؛ ابتدا setup_ubuntu_android_build.sh را اجرا کنید."

# If Flutter was ever run as root (a manual `flutter ...`, an upgrade), some files in $FLUTTER_HOME become root-owned and
# the build user can no longer replace them: Flutter's own `mv` then stops and asks "replace '.../engine.stamp',
# overriding mode 0644?" and the build hangs on that question. Give everything back to the build user first.
say "اصلاح مالکیت فایل‌های Flutter برای کاربر ساخت ($BUILD_USER)"
chown -R "$BUILD_USER:$BUILD_USER" "$FLUTTER_HOME"

BUILD_PATH="$FLUTTER_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
run_build_user() {
  runuser -u "$BUILD_USER" -- env \
    HOME="$BUILD_HOME" \
    GRADLE_USER_HOME="$BUILD_HOME/.gradle" \
    JAVA_HOME="$JAVA_HOME" \
    FLUTTER_ROOT="$FLUTTER_HOME" \
    ANDROID_HOME="$ANDROID_HOME" \
    ANDROID_SDK_ROOT="$ANDROID_HOME" \
    PATH="$BUILD_PATH" \
    bash -c 'cd "$HOME" || exit 1; exec "$@"' _ "$@"
}

say "همگام‌سازی سورس تازهٔ این ZIP در پروژهٔ ساخت: $BUILD_DIR"
for item in pubspec.yaml analysis_options.yaml lib assets android-template prepare_android.sh; do
  [[ -e "$SOURCE_DIR/$item" ]] || fail "فایل پروژه پیدا نشد: $item"
  rm -rf "$BUILD_DIR/$item"
  cp -a "$SOURCE_DIR/$item" "$BUILD_DIR/$item"
done
chown -R "$BUILD_USER:$BUILD_USER" "$BUILD_DIR"

say "بازسازی پوشهٔ Android موجود با سورس تازه (manifest، آیکون، pubspec) بدون flutter create دوباره"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && bash ./prepare_android.sh"

APP_GRADLE_KTS="$BUILD_DIR/android/app/build.gradle.kts"
APP_GRADLE_GROOVY="$BUILD_DIR/android/app/build.gradle"

say "قفل NDK روی نسخهٔ لازم پکیج‌ها: 28.2.13676358"
if [[ -f "$APP_GRADLE_KTS" ]]; then
  python3 - "$APP_GRADLE_KTS" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace('ndkVersion = flutter.ndkVersion', 'ndkVersion = "28.2.13676358"')
s = s.replace('ndkVersion = "27.0.12077973"', 'ndkVersion = "28.2.13676358"')
s = s.replace('minSdk = flutter.minSdkVersion', 'minSdk = maxOf(23, flutter.minSdkVersion)')
p.write_text(s)
PY
  APP_GRADLE="$APP_GRADLE_KTS"
elif [[ -f "$APP_GRADLE_GROOVY" ]]; then
  python3 - "$APP_GRADLE_GROOVY" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace('ndkVersion flutter.ndkVersion', 'ndkVersion "28.2.13676358"')
s = s.replace('ndkVersion "27.0.12077973"', 'ndkVersion "28.2.13676358"')
s = s.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 23')
p.write_text(s)
PY
  APP_GRADLE="$APP_GRADLE_GROOVY"
else
  fail "android/app/build.gradle(.kts) پیدا نشد."
fi

say "ساخت یا استفادهٔ مجدد از کلید امضای رسمی برنامه (Release Keystore)"
mkdir -p "$KEYSTORE_DIR"
if [[ ! -f "$KEYSTORE_PATH" ]]; then
  RELEASE_KEY_PASSWORD="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24 || true)"
  "$JAVA_HOME/bin/keytool" -genkeypair -v \
    -keystore "$KEYSTORE_PATH" \
    -alias beshkan \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass "$RELEASE_KEY_PASSWORD" -keypass "$RELEASE_KEY_PASSWORD" \
    -dname "CN=Beshkan VPN, OU=Beshkan, O=Beshkan, L=Tehran, ST=Tehran, C=IR" \
    >/dev/null
  printf '%s' "$RELEASE_KEY_PASSWORD" > "$KEYSTORE_PASS_FILE"
  printf '\n\033[1;33mهشدار مهم: کلید امضای رسمی اپ ساخته شد. این دو فایل را از سرور بک‌آپ بگیرید؛ بدون آن‌ها نسخهٔ بعدی اپ را نمی‌توان به‌عنوان آپدیت منتشر کرد (فقط نصب مجدد کامل):\033[0m\n  %s\n  %s\n' "$KEYSTORE_PATH" "$KEYSTORE_PASS_FILE"
else
  RELEASE_KEY_PASSWORD="$(cat "$KEYSTORE_PASS_FILE")"
fi
chmod 600 "$KEYSTORE_PATH" "$KEYSTORE_PASS_FILE"
chown "$BUILD_USER:$BUILD_USER" "$KEYSTORE_DIR" "$KEYSTORE_PATH" "$KEYSTORE_PASS_FILE"

cat > "$BUILD_DIR/android/key.properties" <<PROPS
storePassword=$RELEASE_KEY_PASSWORD
keyPassword=$RELEASE_KEY_PASSWORD
keyAlias=beshkan
storeFile=$KEYSTORE_PATH
PROPS
chown "$BUILD_USER:$BUILD_USER" "$BUILD_DIR/android/key.properties"
chmod 600 "$BUILD_DIR/android/key.properties"

if [[ -f "$APP_GRADLE_KTS" ]]; then
  # Re-run safe: strips any previously appended copy of this block (old or
  # new form) before re-appending the current one, so a broken block from an
  # earlier version of this script gets replaced, not duplicated.
  python3 - "$APP_GRADLE_KTS" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
marker = "val beshkanReleaseSigning"
idx = s.find(marker)
if idx != -1:
    s = s[:idx].rstrip() + "\n"
s += '''

// java.util.Properties / java.io.FileInputStream do not resolve in this
// project's Gradle Kotlin DSL script (Unresolved reference), so this reads
// key.properties with plain Kotlin stdlib instead.
val beshkanReleaseSigningFile = rootProject.file("key.properties")
val beshkanReleaseSigningProps = mutableMapOf<String, String>()
if (beshkanReleaseSigningFile.exists()) {
    beshkanReleaseSigningFile.forEachLine { line ->
        val eq = line.indexOf('=')
        if (eq > 0) {
            beshkanReleaseSigningProps[line.substring(0, eq).trim()] = line.substring(eq + 1).trim()
        }
    }
}

android {
    signingConfigs {
        create("release") {
            beshkanReleaseSigningProps["storeFile"]?.let { storeFile = file(it) }
            beshkanReleaseSigningProps["storePassword"]?.let { storePassword = it }
            beshkanReleaseSigningProps["keyAlias"]?.let { keyAlias = it }
            beshkanReleaseSigningProps["keyPassword"]?.let { keyPassword = it }
        }
    }
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
'''
p.write_text(s)
PY
else
  printf '\033[1;33mهشدار: build.gradle.kts پیدا نشد؛ امضای release به‌صورت خودکار تنظیم نشد.\033[0m\n'
fi

say "اطمینان از نصب NDK 28.2.13676358 و ابزارهای Android"
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
run_build_user "$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-36" "build-tools;36.0.0" "ndk;${NDK_VERSION}" "cmake;3.22.1"

PROPERTIES="$BUILD_DIR/android/gradle.properties"
touch "$PROPERTIES"
if grep -q '^org.gradle.jvmargs=' "$PROPERTIES"; then
  sed -i 's|^org.gradle.jvmargs=.*|org.gradle.jvmargs=-Xmx1024M -XX:MaxMetaspaceSize=512M -XX:ReservedCodeCacheSize=48M -XX:+UseSerialGC -Dfile.encoding=UTF-8|' "$PROPERTIES"
else
  echo 'org.gradle.jvmargs=-Xmx1024M -XX:MaxMetaspaceSize=512M -XX:ReservedCodeCacheSize=48M -XX:+UseSerialGC -Dfile.encoding=UTF-8' >> "$PROPERTIES"
fi
for setting in 'org.gradle.workers.max=1' 'org.gradle.parallel=false' 'org.gradle.daemon=false' 'kotlin.compiler.execution.strategy=in-process' 'org.gradle.vfs.watch=false'; do
  key="${setting%%=*}"
  if grep -q "^${key}=" "$PROPERTIES"; then
    sed -i "s|^${key}=.*|${setting}|" "$PROPERTIES"
  else
    echo "$setting" >> "$PROPERTIES"
  fi
done

# Release lint workers exhausted metaspace on this 4GB VPS. Skip only lint tasks
# whose variant is release; run lint separately on a development workstation.
INIT_DIR="$BUILD_HOME/.gradle/init.d"
mkdir -p "$INIT_DIR"
cat > "$INIT_DIR/beshkan-release-lint.gradle" <<'GRADLE'
gradle.beforeProject { project ->
    project.tasks.configureEach { task ->
        def taskName = task.name.toLowerCase()
        if (taskName.contains('lint') && taskName.contains('release')) {
            task.enabled = false
        }
    }
}
GRADLE
chown -R "$BUILD_USER:$BUILD_USER" "$BUILD_HOME/.gradle" "$BUILD_DIR"

say "پاک‌سازی build قبلی و توقف Gradle daemonهای باقی‌مانده"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && '$FLUTTER_HOME/bin/flutter' clean && ./android/gradlew --stop || true"

say "اجرای Flutter build کم‌حافظه؛ lint release برای جلوگیری از OOM موقتاً رد می‌شود"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && '$FLUTTER_HOME/bin/flutter' pub get && '$FLUTTER_HOME/bin/flutter' build apk --release --no-pub --target-platform android-arm64 --dart-define=BESHKAN_API_BASE_URL='$API_BASE'"

APK_SOURCE="$BUILD_DIR/build/app/outputs/flutter-apk/app-release.apk"
[[ -s "$APK_SOURCE" ]] || fail "APK پیدا نشد: $APK_SOURCE"
APK_DEST="$SOURCE_DIR/Beshkan_VPN_Android_arm64.apk"
cp "$APK_SOURCE" "$APK_DEST"
chmod 644 "$APK_DEST"

# /root is not readable by the web app user, so publish a copy next to the
# server app: it serves it at /api/v1/download/apk (always the latest build).
SERVER_DIR="/opt/beshkan-vpn"
if [[ -d "$SERVER_DIR" ]]; then
  mkdir -p "$SERVER_DIR/downloads"
  cp "$APK_DEST" "$SERVER_DIR/downloads/Beshkan_VPN_Android_arm64.apk"
  chown -R beshkan:beshkan "$SERVER_DIR/downloads" 2>/dev/null || true
  chmod 755 "$SERVER_DIR/downloads"
  chmod 644 "$SERVER_DIR/downloads/Beshkan_VPN_Android_arm64.apk"
  printf '\nنسخهٔ قابل دانلود منتشر شد: https://beshkan.projebesaz.com/api/v1/download/apk\n'
fi
printf '\nساخت APK موفق بود: %s\n' "$APK_DEST"
printf 'این نسخه از سورس تازهٔ همین ZIP ساخته شد (نه نسخهٔ قدیمی build قبلی).\n'
