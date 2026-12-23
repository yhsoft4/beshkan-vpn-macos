# راهنمای بیلد نسخه macOS (پروژه بشکن)

این نسخه از پروژه برای بیلد شدن روی **GitHub Actions (macos-latest)** آماده شده است.

## تغییراتی که اعمال شده
1. **`lib/services/device_helper.dart`**: پشتیبانی از `Platform.isMacOS` برای دریافت شناسه و مدل دستگاه مک (به‌جای فراخوانی مستقیم `android_id`).
2. **`lib/screens/bypass_apps_screen.dart`**: مهار شدن فراخوانی `InstalledApps` در macOS تا خطای پلتفرم ندهد.
3. **`lib/services/vpn_service.dart`**: مهار شدن فراخوانی اولیه `flutter_v2ray_client` در macOS (برای اتصال واقعی VPN روی مک باید هسته Xray / NetworkExtension اضافه شود).
4. **`.github/workflows/build-macos.yml`**: فایل آماده GitHub Actions که به‌صورت خودکار در صورت نبود پوشه `macos/` آن را می‌سازد، وابستگی‌ها را نصب می‌کند، بیلد می‌گیرد و فایل `.app` را به‌صورت زیپ در **Artifacts** آپلود می‌کند.

## مراحل اجرا در GitHub
1. فایل‌های داخل این زیپ را در یک مخزن (Repository) جدید در GitHub آپلود/Push کنید.
2. به تب **Actions** در مخزن بروید.
3. روی **Build macOS (Beshkan)** کلیک کنید و دکمه **Run workflow** را بزنید (یا روی شاخه `main` / `macos-port` پوش کنید).
4. پس از اتمام بیلد (تیک سبز)، از بخش **Artifacts** فایل `beshkan-macos-release.zip` را دانلود کنید.
