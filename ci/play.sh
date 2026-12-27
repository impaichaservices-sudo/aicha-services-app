#!/usr/bin/env bash
# Version Play Store (fichier .aab) : Flutter récent (Android 16 / API 36),
# sans mise à jour intégrée ni autorisations refusées par Google
# (photos et vidéos : le sélecteur de photos d'Android suffit, pas d'accès à toute la galerie).
# Appelé par ci/build.sh ; un échec ici n'empêche PAS la version normale.
set -eo pipefail
BUILD="$1"
ROOT="$(pwd)"
WORK=/tmp/play-build

echo "-- Flutter récent (canal stable)"
if [ -n "${FLUTTER_VERSION:-}" ] && flutter --version 2>/dev/null | grep -q "Flutter $FLUTTER_VERSION "; then
  echo "Flutter $FLUTTER_VERSION déjà installé : réutilisé."
else
J=$(curl -fsSL https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json)
ARCHIVE=$(printf '%s' "$J" | python3 -c "
import json,sys
d=json.load(sys.stdin); h=d['current_release']['stable']
print([r['archive'] for r in d['releases'] if r['hash']==h][0])")
echo "Archive : $ARCHIVE"
rm -rf /tmp/fl && mkdir -p /tmp/fl
curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/$ARCHIVE" | tar -xJ -C /tmp/fl
git config --global --add safe.directory '*'
export PATH="/tmp/fl/flutter/bin:$PATH"
fi
flutter --version

echo "-- Projet Play Store"
rm -rf "$WORK" && mkdir -p "$WORK"
cp -r lib assets packages pubspec.yaml "$WORK/"
cd "$WORK"
flutter create --platforms=android --org ml.aichaservices --project-name aicha_services . >/dev/null
rm -f test/widget_test.dart

# Flutter récent : quelques noms ont changé depuis Flutter 3.24
sed -i 's/cardTheme: CardTheme(/cardTheme: CardThemeData(/' lib/theme.dart
# Modules trop anciens pour le nouveau Flutter : on prend leur dernière version
# On force la version 1.x (la 0.12 ne compile plus avec le nouveau Flutter).
sed -i -E 's/^(\s*flutter_webrtc:).*/\1 ">=1.0.0 <2.0.0"/' pubspec.yaml
printf '\ndependency_overrides:\n  flutter_webrtc: ">=1.0.0 <2.0.0"\n' >> pubspec.yaml
grep -n "flutter_webrtc" pubspec.yaml

M=android/app/src/main/AndroidManifest.xml
sed -i 's#<manifest xmlns:android="http://schemas.android.com/apk/res/android"#<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools"#' "$M"
sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" tools:node="remove"/>\n    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" tools:node="remove"/>\n    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" tools:node="remove"/>\n    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES" tools:node="remove"/>\n    <uses-permission android:name="android.permission.READ_MEDIA_VIDEO" tools:node="remove"/>\n    <uses-permission android:name="android.permission.READ_MEDIA_AUDIO" tools:node="remove"/>\n    <application#' "$M"
sed -i 's/android:label="aicha_services"/android:label="Aicha Services"/' "$M"

echo "-- Clé d'envoi Play Store"
PASS="${PLAY_UPLOAD_KEYSTORE%%:*}"
printf '%s' "${PLAY_UPLOAD_KEYSTORE#*:}" | tr -d ' \r\n' | base64 -d > android/app/upload.keystore
keytool -list -keystore android/app/upload.keystore -storepass "$PASS" | grep -i sha
# Tous les modules compilés avec Android 16 (API 36), exigé par les bibliothèques récentes
if [ -f android/build.gradle.kts ]; then
  { cat <<'KTS'
subprojects {
    afterEvaluate {
        extensions.findByName("android")?.withGroovyBuilder { "compileSdkVersion"(36) }
    }
}
KTS
  cat android/build.gradle.kts; } > /tmp/root.kts && mv /tmp/root.kts android/build.gradle.kts
fi
if [ -f android/app/build.gradle.kts ]; then
  cat >> android/app/build.gradle.kts <<GRADLE

android {
    signingConfigs {
        create("upload") {
            storeFile = file("upload.keystore")
            storePassword = "$PASS"
            keyAlias = "upload"
            keyPassword = "$PASS"
        }
    }
    buildTypes {
        getByName("release") { signingConfig = signingConfigs.getByName("upload") }
    }
}
GRADLE
  grep -n "targetSdk\|compileSdk\|minSdk" android/app/build.gradle.kts || true
else
  cat >> android/app/build.gradle <<GRADLE

android {
    signingConfigs {
        upload {
            storeFile file('upload.keystore')
            storePassword '$PASS'
            keyAlias 'upload'
            keyPassword '$PASS'
        }
    }
    buildTypes { release { signingConfig signingConfigs.upload } }
}
GRADLE
fi

# La vérification « lint » d'Android plante sur un module (image_picker) avec
# les outils récents : on la désactive pour la version finale (elle ne
# change rien à l'application elle-même).
if [ -f android/app/build.gradle.kts ]; then
  printf '\nandroid {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n}\n' >> android/app/build.gradle.kts
else
  printf '\nandroid {\n    lintOptions {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n}\n' >> android/app/build.gradle
fi

echo "-- Dépendances"
flutter pub get
dart run flutter_launcher_icons

echo "-- Compilation .aab"
DEFINES=(--dart-define=BUILD_NUMBER=$BUILD --dart-define=PLAY_STORE=true)
for v in FIREBASE_API_KEY FIREBASE_APP_ID FIREBASE_SENDER_ID FIREBASE_PROJECT_ID FIREBASE_STORAGE_BUCKET; do
  if [ -n "${!v:-}" ]; then DEFINES+=("--dart-define=$v=${!v}"); fi
done
if ! flutter build appbundle --release --build-number=$BUILD --obfuscate --split-debug-info=build/symbols "${DEFINES[@]}" 2>&1 | tee play.log; then
  grep -E "(Error|error):|^e: |What went wrong" -A2 play.log | grep -v "^--$" | grep -v "^Note:" \
    | head -25 | while IFS= read -r l; do echo "::error::PLAY $l"; done || true
  exit 1
fi
cp build/app/outputs/bundle/release/app-release.aab "$ROOT/aicha-services-play.aab"
ls -la "$ROOT/aicha-services-play.aab"
