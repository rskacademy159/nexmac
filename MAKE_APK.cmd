@echo off
setlocal EnableDelayedExpansion
title NexMAC - APK Builder (WSNex)
cd /d "%~dp0"
echo ==================================================
echo   NexMAC v1.0  -  one-click APK builder (WSNex)
echo ==================================================

rem ---- keep every cache / download on L: (C: is almost full) ----
set "DEV=L:\DevCache"
set "AND=L:\Android"
set "PUB_CACHE=%DEV%\pub"
set "GRADLE_USER_HOME=%DEV%\gradle"
set "TEMP=%DEV%\temp"
set "TMP=%DEV%\temp"
for %%D in ("%DEV%" "%AND%" "%PUB_CACHE%" "%GRADLE_USER_HOME%" "%TEMP%") do if not exist "%%~D" mkdir "%%~D"

where flutter >nul 2>&1 || (echo [X] Flutter not found in PATH. & pause & exit /b 1)

rem ---- Java 17 (needed by Gradle) ----
set "JOK="
if defined JAVA_HOME if exist "%JAVA_HOME%\bin\java.exe" set "JOK=1"
if not defined JOK if exist "%AND%\jdk17\bin\java.exe" (set "JAVA_HOME=%AND%\jdk17" & set "JOK=1")
if not defined JOK (
  echo [*] Downloading Java 17 to %AND%\jdk17 ...
  powershell -NoProfile -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri 'https://api.adoptium.net/v3/binary/latest/17/ga/windows/x64/jdk/hotspot/normal/eclipse' -OutFile '%DEV%\jdk17.zip'; Expand-Archive -Force '%DEV%\jdk17.zip' '%AND%\jdktmp'; Get-ChildItem '%AND%\jdktmp' | Select-Object -First 1 | Move-Item -Destination '%AND%\jdk17'; Remove-Item -Recurse -Force '%AND%\jdktmp','%DEV%\jdk17.zip'"
  if not exist "%AND%\jdk17\bin\java.exe" (echo [X] Java download failed. & pause & exit /b 1)
  set "JAVA_HOME=%AND%\jdk17"
)
set "PATH=%JAVA_HOME%\bin;%PATH%"
call flutter config --jdk-dir "%JAVA_HOME%" >nul 2>&1

rem ---- Android SDK ----
set "SDK="
if defined ANDROID_HOME if exist "%ANDROID_HOME%\platform-tools" set "SDK=%ANDROID_HOME%"
if not defined SDK if defined ANDROID_SDK_ROOT if exist "%ANDROID_SDK_ROOT%\platform-tools" set "SDK=%ANDROID_SDK_ROOT%"
if not defined SDK if exist "%AND%\sdk\platform-tools" set "SDK=%AND%\sdk"
if not defined SDK if exist "%LOCALAPPDATA%\Android\Sdk\platform-tools" set "SDK=%LOCALAPPDATA%\Android\Sdk"
if not defined SDK (
  set "SDK=%AND%\sdk"
  echo [*] Downloading Android SDK tools to !SDK! ...
  powershell -NoProfile -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip' -OutFile '%DEV%\clt.zip'; Expand-Archive -Force '%DEV%\clt.zip' '%AND%\clttmp'; New-Item -ItemType Directory -Force '%AND%\sdk\cmdline-tools' | Out-Null; Move-Item '%AND%\clttmp\cmdline-tools' '%AND%\sdk\cmdline-tools\latest'; Remove-Item -Recurse -Force '%AND%\clttmp','%DEV%\clt.zip'"
  if not exist "%AND%\sdk\cmdline-tools\latest\bin\sdkmanager.bat" (echo [X] SDK download failed. & pause & exit /b 1)
  (for /l %%i in (1,1,30) do @echo y) | call "%AND%\sdk\cmdline-tools\latest\bin\sdkmanager.bat" --sdk_root="%AND%\sdk" --licenses >nul
  call "%AND%\sdk\cmdline-tools\latest\bin\sdkmanager.bat" --sdk_root="%AND%\sdk" "platform-tools" "platforms;android-35" "build-tools;35.0.0"
)
set "ANDROID_HOME=%SDK%"
set "ANDROID_SDK_ROOT=%SDK%"
call flutter config --android-sdk "%SDK%" >nul 2>&1
echo [OK] SDK: %SDK%
echo [OK] Java: %JAVA_HOME%

rem ---- generate Android project files (only the missing ones) ----
if not exist "android\app\build.gradle" if not exist "android\app\build.gradle.kts" (
  echo [*] Generating Android project files ...
  call flutter create --org com.wsnex --project-name nexmac --platforms android . >nul
  if exist test rmdir /s /q test
)
set "GF=android\app\build.gradle.kts"
if not exist "%GF%" set "GF=android\app\build.gradle"

rem ---- minSdk 21 so it also installs on older phones (Android 5+) ----
if not exist "%GF%.orig" copy /y "%GF%" "%GF%.orig" >nul
powershell -NoProfile -Command "(Get-Content '%GF%.orig') -replace 'flutter\.minSdkVersion','21' | Set-Content '%GF%'"

call flutter pub get || (echo [X] pub get failed & pause & exit /b 1)
echo [*] Building universal APK (works on all phones) ...
call flutter build apk --release --config-only >nul 2>&1
pushd android
call gradlew.bat assembleRelease --init-script ..\nolint.gradle
popd
if errorlevel 1 (
  echo [!] Build with minSdk 21 failed - retrying with Flutter default minSdk ...
  copy /y "%GF%.orig" "%GF%" >nul
  pushd android & call gradlew.bat assembleRelease --init-script ..\nolint.gradle & popd
  if not exist "build\app\outputs\flutter-apk\app-release.apk" (echo [X] Build failed. Send me the red error lines. & pause & exit /b 1)
)
copy /y "build\app\outputs\flutter-apk\app-release.apk" "%~dp0NexMAC-v1.0.apk" >nul
echo.
echo ==================================================
echo   DONE:  %~dp0NexMAC-v1.0.apk
echo ==================================================
explorer /select,"%~dp0NexMAC-v1.0.apk"
pause
