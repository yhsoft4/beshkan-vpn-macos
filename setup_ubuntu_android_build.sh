#!/usr/bin/env bash
set -Eeuo pipefail

# One-shot Android build setup for Ubuntu 22.04/24.04.
# Run from the extracted android-client directory as root:
#   sudo bash setup_ubuntu_android_build.sh

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_USER="${BUILD_USER:-apkbuild}"
BUILD_HOME="/home/${BUILD_USER}"
BUILD_DIR="${BUILD_HOME}/beshkan-android"
FLUTTER_VERSION="${FLUTTER_VERSION:-3.47.3}"
FLUTTER_HOME="/opt/flutter"
ANDROID_HOME="/opt/android-sdk"
JAVA_HOME="/usr/lib/jvm/java-17-openjdk-amd64"
ANDROID_CMDLINE_URL="https://dl.google.com/android/repository/commandlinetools-linux-15859902_latest.zip"
API_BASE="${BESHKAN_API_BASE_URL:-https://beshkan.projebesaz.com}"
KEYSTORE_DIR="/opt/beshkan-android-signing"
KEYSTORE_PATH="$KEYSTORE_DIR/release.keystore"
KEYSTORE_PASS_FILE="$KEYSTORE_DIR/release.keystore.password"

say() { printf '\n\033[1;36m[Beshkan Android Build] %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31m[ERROR] %s\033[0m\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "این اسکریپت را با دسترسی root اجرا کنید: sudo bash setup_ubuntu_android_build.sh"
[[ -f "$SOURCE_DIR/pubspec.yaml" && -f "$SOURCE_DIR/lib/main.dart" ]] || fail "در پوشهٔ فعلی پروژهٔ Flutter بشکن یافت نشد؛ ابتدا ZIP Android را کامل استخراج کنید."

AVAILABLE_GB="$(df -BG --output=avail /opt 2>/dev/null | tail -1 | tr -dc '0-9' || echo 0)"
if [[ "${AVAILABLE_GB:-0}" -lt 10 ]]; then
  printf '\033[1;33mهشدار: فضای آزاد /opt کمتر از 10GB است؛ نصب Android SDK ممکن است به فضای بیشتری نیاز داشته باشد.\033[0m\n'
fi

export DEBIAN_FRONTEND=noninteractive
say "نصب Java 17 و ابزارهای پایهٔ build"
apt-get update
apt-get install -y ca-certificates curl git unzip xz-utils zip libglu1-mesa openjdk-17-jdk

if [[ "${CREATE_BUILD_SWAP:-1}" == "1" ]] && ! swapon --noheadings --show=NAME 2>/dev/null | grep -q . && [[ ! -e /swapfile-apkbuild ]]; then
  AVAILABLE_GB="$(df -BG --output=avail / 2>/dev/null | tail -1 | tr -dc '0-9' || echo 0)"
  if [[ "${AVAILABLE_GB:-0}" -ge 5 ]]; then
    say "ساخت swap سه‌گیگ برای جلوگیری از تمام‌شدن حافظهٔ VPS هنگام Gradle build"
    fallocate -l 3G /swapfile-apkbuild || dd if=/dev/zero of=/swapfile-apkbuild bs=1M count=3072 status=progress
    chmod 600 /swapfile-apkbuild
    mkswap /swapfile-apkbuild >/dev/null
    swapon /swapfile-apkbuild
    grep -q '^/swapfile-apkbuild ' /etc/fstab || echo '/swapfile-apkbuild none swap sw 0 0' >> /etc/fstab
  else
    printf '\033[1;33mفضای کافی برای swap نیست؛ اگر Gradle با OOM متوقف شد، APK را روی کامپیوتر بسازید.\033[0m\n'
  fi
fi

if ! id -u "$BUILD_USER" >/dev/null 2>&1; then
  useradd --create-home --shell /bin/bash "$BUILD_USER"
fi

BUILD_HOME="$(getent passwd "$BUILD_USER" | cut -d: -f6)"
[[ -n "$BUILD_HOME" ]] || fail "home کاربر build پیدا نشد."

say "نصب Flutter SDK نسخهٔ $FLUTTER_VERSION"
if [[ ! -x "$FLUTTER_HOME/bin/flutter" ]]; then
  TEMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TEMP_DIR"' EXIT
  curl -fL --retry 3 \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    -o "$TEMP_DIR/flutter.tar.xz"
  mkdir -p /opt
  tar -xJf "$TEMP_DIR/flutter.tar.xz" -C /opt
  rm -rf "$TEMP_DIR"
  trap - EXIT
fi

say "نصب Android Command-line Tools"
if [[ ! -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]]; then
  TEMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TEMP_DIR"' EXIT
  curl -fL --retry 3 "$ANDROID_CMDLINE_URL" -o "$TEMP_DIR/android-cmdline-tools.zip"
  mkdir -p "$TEMP_DIR/extracted" "$ANDROID_HOME/cmdline-tools/latest"
  unzip -q "$TEMP_DIR/android-cmdline-tools.zip" -d "$TEMP_DIR/extracted"
  cp -a "$TEMP_DIR/extracted/cmdline-tools/." "$ANDROID_HOME/cmdline-tools/latest/"
  rm -rf "$TEMP_DIR"
  trap - EXIT
fi

mkdir -p "$ANDROID_HOME"
chown -R "$BUILD_USER:$BUILD_USER" "$FLUTTER_HOME" "$ANDROID_HOME" "$BUILD_HOME"

BUILD_PATH="$FLUTTER_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
run_build_user() {
  # Flutter inspects the current directory even for global config commands.
  # Never let the unprivileged build user inherit /root as its working directory.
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

say "پیکربندی Flutter، Java و Android SDK"
run_build_user "$FLUTTER_HOME/bin/flutter" config --no-analytics
run_build_user "$FLUTTER_HOME/bin/flutter" config --android-sdk "$ANDROID_HOME"
run_build_user "$FLUTTER_HOME/bin/flutter" config --jdk-dir "$JAVA_HOME"

say "پذیرفتن مجوزها و نصب Android SDK 36 / NDK 28.2"
run_build_user "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" --licenses
run_build_user "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" \
  --sdk_root="$ANDROID_HOME" \
  "platform-tools" \
  "platforms;android-36" \
  "build-tools;36.0.0" \
  "ndk;28.2.13676358" \
  "cmake;3.22.1"

say "آماده‌سازی سورس در $BUILD_DIR"
mkdir -p "$BUILD_DIR"
for item in pubspec.yaml analysis_options.yaml lib assets android-template prepare_android.sh README_FA.md; do
  [[ -e "$SOURCE_DIR/$item" ]] || fail "فایل پروژه پیدا نشد: $item"
  rm -rf "$BUILD_DIR/$item"
  cp -a "$SOURCE_DIR/$item" "$BUILD_DIR/$item"
done
chown -R "$BUILD_USER:$BUILD_USER" "$BUILD_DIR"

say "ساخت پوشهٔ استاندارد Android و دریافت Flutter packages"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && bash ./prepare_android.sh"

# Pin the exact NDK requested by Android plugins (Xray, android_id and device_info_plus).
APP_GRADLE_KTS="$BUILD_DIR/android/app/build.gradle.kts"
APP_GRADLE_GROOVY="$BUILD_DIR/android/app/build.gradle"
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
else
  fail "فایل build.gradle اندروید تولید نشد."
fi

say "ساخت یا استفادهٔ مجدد از کلید امضای رسمی برنامه (Release Keystore)"
# Flutter's `--release` build silently falls back to the shared, well-known
# debug keystore when no release signing is configured -- which is exactly
# why Play Protect flags a fresh install as "never seen this developer
# before". A real, persistent keystore gives the app a unique identity and
# is required for future updates to install over an existing copy at all.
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

# A 4 GB VPS cannot run a large Gradle daemon with parallel workers safely.
GRADLE_PROPERTIES="$BUILD_DIR/android/gradle.properties"
touch "$GRADLE_PROPERTIES"
if grep -q '^org.gradle.jvmargs=' "$GRADLE_PROPERTIES"; then
  sed -i 's|^org.gradle.jvmargs=.*|org.gradle.jvmargs=-Xmx1024M -XX:MaxMetaspaceSize=512M -XX:ReservedCodeCacheSize=48M -XX:+UseSerialGC -Dfile.encoding=UTF-8|' "$GRADLE_PROPERTIES"
else
  echo 'org.gradle.jvmargs=-Xmx1024M -XX:MaxMetaspaceSize=512M -XX:ReservedCodeCacheSize=48M -XX:+UseSerialGC -Dfile.encoding=UTF-8' >> "$GRADLE_PROPERTIES"
fi
for setting in 'org.gradle.workers.max=1' 'org.gradle.parallel=false' 'org.gradle.daemon=false' 'kotlin.compiler.execution.strategy=in-process' 'org.gradle.vfs.watch=false'; do
  key="${setting%%=*}"
  if grep -q "^${key}=" "$GRADLE_PROPERTIES"; then
    sed -i "s|^${key}=.*|${setting}|" "$GRADLE_PROPERTIES"
  else
    echo "$setting" >> "$GRADLE_PROPERTIES"
  fi
done

# Release lint worker exhausted metaspace on this 4 GB VPS. Skip only release lint;
# developers should run Flutter/Android lint on a larger development machine.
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
chown -R "$BUILD_USER:$BUILD_USER" "$BUILD_HOME/.gradle"
chown "$BUILD_USER:$BUILD_USER" "$GRADLE_PROPERTIES" "$APP_GRADLE_KTS" 2>/dev/null || chown "$BUILD_USER:$BUILD_USER" "$GRADLE_PROPERTIES" "$APP_GRADLE_GROOVY"

say "پاک‌سازی build ناقص قبلی و توقف Gradle daemon"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && '$FLUTTER_HOME/bin/flutter' clean && ./android/gradlew --stop || true"

say "کامپایل APK کم‌حافظه برای سرور 4GB (NDK 28.2، worker=1)"
run_build_user bash -lc "cd '$BUILD_DIR' && export PATH='$BUILD_PATH' JAVA_HOME='$JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_HOME' && '$FLUTTER_HOME/bin/flutter' build apk --release --no-pub --target-platform android-arm64 --dart-define=BESHKAN_API_BASE_URL='$API_BASE'"

APK_SOURCE="$BUILD_DIR/build/app/outputs/flutter-apk/app-release.apk"
[[ -s "$APK_SOURCE" ]] || fail "Build تمام شد ولی APK در مسیر مورد انتظار نیست: $APK_SOURCE"
APK_DEST="$SOURCE_DIR/Beshkan_VPN_Android_arm64.apk"
cp "$APK_SOURCE" "$APK_DEST"
chmod 644 "$APK_DEST"
chown root:root "$APK_DEST"

SERVER_DIR="/opt/beshkan-vpn"
if [[ -d "$SERVER_DIR" ]]; then
  mkdir -p "$SERVER_DIR/downloads"
  cp "$APK_DEST" "$SERVER_DIR/downloads/Beshkan_VPN_Android_arm64.apk"
  chown -R beshkan:beshkan "$SERVER_DIR/downloads" 2>/dev/null || true
  chmod 755 "$SERVER_DIR/downloads"
  chmod 644 "$SERVER_DIR/downloads/Beshkan_VPN_Android_arm64.apk"
fi

printf '\n\033[1;32mساخت APK موفق بود.\033[0m\n'
printf 'APK: %s\n' "$APK_DEST"
printf 'Build project: %s\n' "$BUILD_DIR"
printf 'API endpoint: %s\n' "$API_BASE"
printf '\nفایل APK را با WinSCP از مسیر بالا دانلود کنید.\n'
printf 'هشدار: این APK برای نصب آزمایشی با debug signing ساخته شده؛ برای انتشار فروشگاهی، release keystore اختصاصی بسازید و APK را مجدداً امضا کنید.\n'
