@echo off
setlocal EnableExtensions
cd /d "%~dp0"
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter SDK not found. Install Flutter and add flutter to PATH first.
  pause
  exit /b 1
)

if not exist android\gradlew.bat (
  set "BACKUP=%TEMP%\beshkan-vpn-flutter-backup"
  if exist "%BACKUP%" rmdir /s /q "%BACKUP%"
  mkdir "%BACKUP%"
  copy /y pubspec.yaml "%BACKUP%\pubspec.yaml" >nul
  xcopy lib "%BACKUP%\lib" /E /I /Q /Y >nul
  xcopy assets "%BACKUP%\assets" /E /I /Q /Y >nul

  call flutter create --platforms=android --org com.beshkan --project-name beshkan_vpn_client .
  if errorlevel 1 (
    echo flutter create failed. Your original Dart files are backed up in %BACKUP%.
    exit /b 1
  )

  copy /y "%BACKUP%\pubspec.yaml" pubspec.yaml >nul
  if exist lib rmdir /s /q lib
  if exist assets rmdir /s /q assets
  xcopy "%BACKUP%\lib" lib /E /I /Q /Y >nul
  xcopy "%BACKUP%\assets" assets /E /I /Q /Y >nul
  rmdir /s /q "%BACKUP%"
)

for %%D in (mdpi hdpi xhdpi xxhdpi xxxhdpi) do (
  if not exist "android\app\src\main\res\mipmap-%%D" mkdir "android\app\src\main\res\mipmap-%%D"
  copy /y assets\beshkan-app-icon.png "android\app\src\main\res\mipmap-%%D\ic_launcher.png" >nul
)
if not exist android\app\src\main\res\drawable-nodpi mkdir android\app\src\main\res\drawable-nodpi
copy /y assets\beshkan-app-icon.png android\app\src\main\res\drawable-nodpi\beshkan_launcher.png >nul
copy /y android-template\AndroidManifest.xml android\app\src\main\AndroidManifest.xml >nul

call flutter pub get
if errorlevel 1 exit /b 1

echo.
echo Android project is prepared.
echo API default: https://beshkan.projebesaz.com
echo Build APK: flutter build apk --release --target-platform android-arm64
endlocal
pause
