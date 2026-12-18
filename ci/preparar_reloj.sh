#!/usr/bin/env bash
# Prepara la app del reloj (Wear OS) para compilar. Se ejecuta dentro de reloj/.
set -euo pipefail
flutter create . --platforms android --org com.futbolfantasy --project-name pachanga_reloj
rm -rf test
# Plugins con SDK antigua: compilar todos contra la 36 (como en la app del móvil)
f=android/build.gradle.kts
{
  echo 'subprojects {'
  echo '    afterEvaluate {'
  echo '        val androidExt = extensions.findByName("android")'
  echo '        if (androidExt is com.android.build.gradle.LibraryExtension) {'
  echo '            androidExt.compileSdk = 36'
  echo '        }'
  echo '    }'
  echo '}'
  cat "$f"
} > /tmp/root_reloj.gradle.kts && mv /tmp/root_reloj.gradle.kts "$f"
# Wear OS 3 (Galaxy Watch 4) = API 30. Mismo identificador que la app del móvil: en Google Play irán en la misma ficha.
g=android/app/build.gradle.kts
sed -i -E 's/minSdk(Version)? *=? *flutter\.minSdkVersion/minSdk = 30/' "$g"
sed -i -E 's/applicationId = "[^"]*"/applicationId = "com.futbolfantasy.futbol_fantasy"/' "$g"
grep -n -E "minSdk|applicationId" "$g"
m=android/app/src/main/AndroidManifest.xml
sed -i 's|<application|<uses-feature android:name="android.hardware.type.watch"/>\n    <uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.WAKE_LOCK"/>\n    <uses-permission android:name="android.permission.VIBRATE"/>\n    <application|' "$m"
sed -i 's|</application>|    <meta-data android:name="com.google.android.wearable.standalone" android:value="true"/>\n    </application>|' "$m"
sed -i 's|android:label="[^"]*"|android:label="Pachanga"|' "$m"
d=android/app/src/main/kotlin/com/futbolfantasy/pachanga_reloj
mkdir -p "$d"
find android/app/src/main -name 'MainActivity.*' -delete
cp android_extra/MainActivity.kt "$d/"
mkdir -p assets && cp ../app/assets/icono/icono.png assets/icono.png
flutter pub get
dart run flutter_launcher_icons
cat "$m"
