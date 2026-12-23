# پروژهٔ Android بشکن وی‌پی‌ان

- **API پیش‌فرض:** `https://beshkan.projebesaz.com`
- **لوگو و آیکون:** `assets/beshkan-app-icon.png`
- **هستهٔ اتصال:** Xray از طریق پکیج `flutter_v2ray_client` و مجوز واقعی Android VPN Service
- **ورود:** حسابی که مدیر در پنل بشکن ساخته است؛ شناسهٔ Android ID برای device binding ارسال می‌شود.

## اگر APK را روی Ubuntu VPS می‌سازید

اگر `prepare_android.sh` گفت `Flutter SDK پیدا نشد`، این فقط یعنی Flutter هنوز نصب نیست. خروجی طولانی `apt` که کتابخانه‌ها و OpenJDK را نصب می‌کند خطا نیست؛ پس از برگشتن prompt ادامه دهید. **`prepare_android.sh` فقط پوشهٔ Android پروژه را آماده می‌کند؛ Flutter و Android SDK را نصب نمی‌کند.**

1. ZIP را کاملاً extract کنید؛ فایل `setup_ubuntu_android_build.sh` باید کنار `pubspec.yaml` باشد.
2. وارد همان پوشهٔ استخراج‌شده (مثل `/root/apk`) شوید؛ لازم نیست دنبال پوشهٔ `android-client` بگردید.
3. از همان پوشه، به عنوان root/sudo اجرا کنید:

```bash
cd /root/apk
sudo bash setup_ubuntu_android_build.sh
```

در ZIP، پوشهٔ `android-client` ریشهٔ فایل‌های Flutter است؛ پس از رفتن داخل آن باید `pubspec.yaml`, `lib/` و `assets/` را ببینید. نصاب Flutter 3.47.3، Android command-line tools، Android SDK 36، Java 17 و NDK را در `/opt` می‌گذارد، یک کاربر build غیر-root می‌سازد و APK را تولید می‌کند. **برای `flutter` از `sudo` استفاده نکنید**؛ نصاب دستورهای Flutter را با کاربر `apkbuild` اجرا می‌کند. هنگام `sdkmanager --licenses`، متن مجوزها را بررسی و موارد مورد قبول را با `y` تأیید کنید.

خروجی اسکریپت:

```text
/پوشهٔ پروژه/android-client/Beshkan_VPN_Android_arm64.apk
```

### اگر Gradle daemon متوقف شد یا خطای `Metaspace` دیدید

در VPS شما پکیج‌های Android از NDK `28.2.13676358` می‌خواهند و lintِ release هم در حافظهٔ محدود می‌تواند OOM شود. مجوزها، Flutter و Android SDK که نصب شده‌اند باقی می‌مانند؛ همه‌چیز را دوباره نصب نکنید. ZIP به‌روز را extract کنید و فقط ادامهٔ build را اجرا کنید:

```bash
cd /root/apk
sudo bash retry_ubuntu_build.sh
```

این اسکریپت از NDK صحیح 28.2 استفاده می‌کند، build ناقص را clean می‌کند، lintهای release را فقط برای این VPS غیرفعال می‌کند و Gradle را تک‌پردازه اجرا می‌کند. برای release تجاری، lint را بعداً روی یک build machine قوی‌تر اجرا کنید. اگر روی `sdkmanager --licenses` مکث کرد، موارد را بخوانید و برای پذیرفتن `y` بزنید.

برای ساخت دستی پس از نصب SDK:

```bash
cd /home/apkbuild/beshkan-android
bash ./prepare_android.sh
flutter build apk --release --target-platform android-arm64 \
  --dart-define=BESHKAN_API_BASE_URL=https://beshkan.projebesaz.com
```

فایل معمول Flutter در این مسیر است:

```text
build/app/outputs/flutter-apk/app-release.apk
```

### دربارهٔ سرور 4GB

نصب Flutter/Android SDK/build tools فضای دیسک زیادی می‌گیرد (بهتر است حداقل 10–15GB فضای آزاد داشته باشید) و build ممکن است RAM زیادی بخواهد. هنگام build ممکن است داشبورد روی VPS موقتاً کند شود. برای build پایدارتر، ساخت APK روی کامپیوتر توسعه‌دهنده و انتقال APK به VPS معمولاً بهتر است؛ اگر روی VPS می‌سازید، RAM/swap و فضای آزاد را پیشاپیش بررسی کنید.

## اگر روی Windows یا کامپیوتر توسعه می‌سازید

- Flutter SDK، Android Studio، Android SDK و JDK 17 را نصب کنید.
- در Windows فایل `prepare_android.bat` را اجرا کنید.
- در Linux/macOS:
  ```bash
  chmod +x prepare_android.sh
  ./prepare_android.sh
  ```
- سپس `flutter build apk --release --target-platform android-arm64` را اجرا کنید.

## استفاده از اپ

1. از پنل وب حساب کاربر بسازید.
2. به پنل واقعی 3x-ui وصل شوید و اینباند/سرور معتبر اضافه کنید.
3. در اپ نام کاربری و رمز حساب را وارد کنید.
4. یک سرور انتخاب کنید، دکمهٔ اتصال را بزنید و مجوز Android VPN را تأیید کنید.

اگر فهرست سرورها خالی است، در backend هنوز نود فعال و کانفیگ واقعی برای کاربر تعریف نشده است. نام یا پینگ نمایشی به‌تنهایی به معنی فعال بودن VPS نیست.

## تغییر API

پیش‌فرض پروژه همان دامنهٔ شماست. برای تغییر موقت بدون دست‌زدن به سورس:

```bash
flutter build apk --release --target-platform android-arm64 \
  --dart-define=BESHKAN_API_BASE_URL=https://api.example.com
```

API باید از اینترنت گوشی با HTTPS قابل دسترسی باشد. API secret سرور داخل اپ تعبیه نمی‌شود. رمز حساب ذخیره نمی‌شود؛ توکن با Android secure storage ذخیره می‌شود.

## انتشار رسمی

اسکریپت VPS یک APK برای نصب و آزمایش با **debug signing** می‌سازد. برای انتشار Google Play یا توزیع تجاری، release keystore اختصاصی بسازید، اطلاعات امضا را محرمانه نگه دارید، APK را با آن امضا و روی دستگاه‌های واقعی آزمایش کنید. سیاست privacy و شرایط توزیع هستهٔ Xray/پکیج ثالث را نیز بررسی کنید.
