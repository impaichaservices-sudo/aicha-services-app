#!/usr/bin/env bash
# Compilation de l'application AÏCHA SERVICES (appelé par GitHub Actions).
# Ce script fait partie du code : pour changer la compilation, il suffit
# d'envoyer un nouveau zip (plus besoin de toucher au dossier .github).
#
# Variables reçues : RUN_NUMBER, ANDROID_KEYSTORE, GH_TOKEN,
# FIREBASE_* (facultatives : l'application a des valeurs par défaut).
set -euo pipefail

echo "== 0. Flutter récent (même version pour le téléphone, le site et le Play Store)"
# Android 16 (API 36) : exigé par Google Play pour toute nouvelle version.
export FLUTTER_VERSION="${AICHA_FLUTTER:-3.50.4}"
if ! flutter --version 2>/dev/null | grep -q "Flutter $FLUTTER_VERSION "; then
  J=$(curl -fsSL https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json)
  ARCHIVE=$(printf '%s' "$J" | FV="$FLUTTER_VERSION" python3 -c "
import json,os,sys
d=json.load(sys.stdin); v=os.environ['FV']
print([r['archive'] for r in d['releases'] if r['version']==v and r['channel']=='stable'][0])")
  echo "Archive : $ARCHIVE"
  rm -rf /tmp/fl && mkdir -p /tmp/fl
  curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/$ARCHIVE" | tar -xJ -C /tmp/fl
  git config --global --add safe.directory '*'
  export PATH="/tmp/fl/flutter/bin:$PATH"
fi
flutter config --no-analytics >/dev/null 2>&1 || true
flutter --version

echo "== 1. Fichiers Android"
if [ ! -d android ]; then
  flutter create --platforms=android --org ml.aichaservices --project-name aicha_services .
  rm -f test/widget_test.dart
fi
# Anciens fichiers inutiles (ne sont pas compilés, mais on nettoie)
rm -f lib/services/storage_service.dart

# Modules (plugins) compilés avec le SDK 36, comme l'application.
if [ -f android/build.gradle.kts ] && ! grep -q 'compileSdkVersion"(36)' android/build.gradle.kts; then
  { cat <<'KTS'
subprojects {
    afterEvaluate {
        extensions.findByName("android")?.withGroovyBuilder { "compileSdkVersion"(36) }
    }
}
KTS
  cat android/build.gradle.kts; } > /tmp/root.kts && mv /tmp/root.kts android/build.gradle.kts
fi

MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MANIFEST"
fi
sed -i 's/android:label="aicha_services"/android:label="Aicha Services"/' "$MANIFEST"
for f in android/app/build.gradle android/app/build.gradle.kts; do
  if [ -f "$f" ]; then
    sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 23/; s/minSdkVersion flutter.minSdkVersion/minSdkVersion 23/' "$f"
  fi
done

echo "== 2. Signature fixe (mises à jour sans désinstaller)"
if [ -z "${ANDROID_KEYSTORE:-}" ]; then
  echo "::error::Le secret ANDROID_KEYSTORE est manquant."
  exit 1
fi
printf '%s' "$ANDROID_KEYSTORE" | tr -d ' \r\n' | base64 -d > android/app/aicha.keystore
keytool -list -keystore android/app/aicha.keystore -storepass android | grep -i "SHA" \
  || { echo "::error::Le secret ANDROID_KEYSTORE est abîmé."; exit 1; }
if [ -f android/app/build.gradle ]; then
  cat >> android/app/build.gradle <<'GRADLE'

android {
    signingConfigs {
        aicha {
            storeFile file('aicha.keystore')
            storePassword 'android'
            keyAlias 'androiddebugkey'
            keyPassword 'android'
        }
    }
    buildTypes {
        release { signingConfig signingConfigs.aicha }
    }
}
GRADLE
else
  cat >> android/app/build.gradle.kts <<'GRADLE'

android {
    signingConfigs {
        create("aicha") {
            storeFile = file("aicha.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
    buildTypes {
        getByName("release") { signingConfig = signingConfigs.getByName("aicha") }
    }
}
GRADLE
fi

# Types de processeur inclus (variable AICHA_ABIS) : on retire les
# fichiers des émulateurs (x86), inutiles sur les téléphones.
# Lu dans le fichier android/aicha_abis.txt (réécrit avant chaque compilation) :
# une variable d'environnement n'arrive pas toujours jusqu'à Gradle, qui garde
# son processus d'une compilation à l'autre. Les bibliothèques des autres
# processeurs sont en plus exclues du paquet (appels vidéo : 4 à 7 Mo chacune).
if [ -f android/app/build.gradle ]; then
  cat >> android/app/build.gradle <<'GRADLE'

android {
    def abiFile = rootProject.file('aicha_abis.txt')
    def abis = abiFile.exists() ? abiFile.text.trim().split(',') as List : []
    if (abis) {
        defaultConfig { ndk { abiFilters.clear(); abiFilters.addAll(abis) } }
        packagingOptions {
            ['armeabi-v7a', 'arm64-v8a', 'x86', 'x86_64'].findAll { !abis.contains(it) }.each {
                exclude "lib/${it}/**"
            }
        }
    }
}
GRADLE
else
  cat >> android/app/build.gradle.kts <<'GRADLE'

android {
    val abiFile = rootProject.file("aicha_abis.txt")
    val abis = if (abiFile.exists()) abiFile.readText().trim().split(",").filter { it.isNotBlank() } else emptyList()
    if (abis.isNotEmpty()) {
        defaultConfig { ndk { abiFilters.clear(); abiFilters.addAll(abis) } }
        packaging {
            jniLibs {
                listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64").filter { it !in abis }.forEach {
                    excludes += "lib/$it/**"
                }
            }
        }
    }
}
GRADLE
fi

# La vérification « lint » d'Android plante sur un module (image_picker) avec
# les outils récents : désactivée pour la version finale (sans effet sur l'appli).
if [ -f android/app/build.gradle.kts ]; then
  printf '\nandroid {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n}\n' >> android/app/build.gradle.kts
else
  printf '\nandroid {\n    lintOptions {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n}\n' >> android/app/build.gradle
fi

# Bibliothèques internes compressées dans l'APK (outils récents : non
# compressées par défaut, l'APK passait de 37 à 62 Mo).
if [ -f android/app/build.gradle.kts ]; then
  printf '\nandroid {\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }\n}\n' >> android/app/build.gradle.kts
else
  printf '\nandroid {\n    packagingOptions {\n        jniLibs {\n            useLegacyPackaging true\n        }\n    }\n}\n' >> android/app/build.gradle
fi

echo "== 3. Numéro interne de version"
# Toujours plus grand que tout ce qui a déjà été installé (sinon Android
# refuse la mise à jour). Base 2200 : les versions du 20/11 matin avaient
# un numéro interne de 2125/2126.
LAST=$(gh release view --json tagName -q .tagName 2>/dev/null | tr -dc '0-9' || true)
LAST=${LAST:-0}
BUILD=$(( RUN_NUMBER + 2200 ))
if [ "$BUILD" -le "$LAST" ]; then BUILD=$(( LAST + 1 )); fi
echo "Numéro interne : $BUILD (dernière publiée : $LAST)"

echo "== 4. Dépendances et icône"
flutter pub get
dart run flutter_launcher_icons

# « [site] » dans le message du dernier envoi : seulement le site et les
# règles, sans nouvelle version de l'application (pas de mise à jour inutile
# proposée aux clients).
if git log -1 --format=%B | grep -q "\[site\]"; then
  echo "== Site seulement : aucune nouvelle version de l'application"
  BUILD=$LAST
  gh release download "v$LAST" -p aicha-services-arm64.apk -p aicha-services.apk --clobber || true
  echo "== 8. Site et boutique en ligne"
  if ( bash ci/web.sh "$BUILD" ); then echo "Site à jour."; else echo "::warning::Le site n'a pas pu être mis à jour."; fi
  echo "== 9. Règles Firebase et worker Cloudflare"
  bash ci/deploy.sh || echo "::warning::Mise en ligne automatique incomplète (voir l'étape 9)."
  exit 0
fi

echo "== 5. Vérification du code (informatif)"
# Les vraies erreurs apparaissent dans le résumé (« Annotations »).
flutter analyze --no-fatal-infos --no-fatal-warnings lib 2>&1 | tee analyze.log || true
grep -E "^\s*error " analyze.log | head -20 | while IFS= read -r l; do
  echo "::error::ANALYSE $l"
done || true

echo "== 6. Compilation"
# Pas de --split-per-abi : il ajoute 1000/2000 au numéro interne et rendait
# les versions incompatibles entre elles. Ici, toutes ont le MÊME numéro.
DEFINES=(--dart-define=BUILD_NUMBER=$BUILD)
for v in FIREBASE_API_KEY FIREBASE_APP_ID FIREBASE_SENDER_ID FIREBASE_PROJECT_ID FIREBASE_STORAGE_BUCKET; do
  if [ -n "${!v:-}" ]; then DEFINES+=("--dart-define=$v=${!v}"); fi
done
OUT=build/app/outputs/flutter-apk
make_apk() { # $1 = plateformes, $2 = nom du fichier, $3 = types de processeur
  local ok=0
  export AICHA_ABIS="$3"
  echo "$3" > android/aicha_abis.txt
  for i in 1 2; do
    if flutter build apk --release --target-platform "$1" \
         --build-number=$BUILD --obfuscate --split-debug-info=build/symbols "${DEFINES[@]}" 2>&1 | tee build.log; then ok=1; break; fi
    # Afficher les erreurs dans le résumé (« Annotations »)
    grep -E "(Error|error):|^e: |What went wrong" -A2 build.log | grep -v "^Note:" | grep -v "^--$" \
      | head -25 | while IFS= read -r l; do echo "::error::$l"; done || true
    echo "Nouvel essai dans 30 s…"; sleep 30
  done
  [ $ok = 1 ] || exit 1
  cp "$OUT/app-release.apk" "$2"
}
# Version légère (téléphones récents, 64 bits) : mise à jour intégrée
make_apk android-arm64 aicha-services-arm64.apk arm64-v8a
# Version universelle (tous les téléphones) : lien à partager
make_apk android-arm,android-arm64 aicha-services.apk armeabi-v7a,arm64-v8a
rm -f android/aicha_abis.txt

echo "== 6c. Version Play Store (.aab) — facultative"
if [ -n "${PLAY_UPLOAD_KEYSTORE:-}" ]; then
  if ( bash ci/play.sh "$BUILD" ); then
    echo "Version Play Store prête."
  else
    echo "::warning::La version Play Store n'a pas pu être construite (la version normale est publiée quand même)."
  fi
else
  echo "Version Play Store : secret PLAY_UPLOAD_KEYSTORE absent, étape ignorée."
fi

BRANCH="${GITHUB_REF_NAME:-main}"
if [ "$BRANCH" != "main" ]; then
  echo "== 7. VERSION D'ESSAI (branche $BRANCH) : pas envoyée aux clients"
  FILES=(aicha-services.apk aicha-services-arm64.apk)
  if [ -f aicha-services-play.aab ]; then FILES+=(aicha-services-play.aab); fi
  gh release create "essai-v$BUILD" "${FILES[@]}" --prerelease \
    --target "$(git rev-parse HEAD)" \
    --title "ESSAI $BUILD ($BRANCH) — ne pas distribuer" \
    --notes "Version d'essai construite avec Flutter $FLUTTER_VERSION. À installer sur un seul téléphone pour vérifier avant publication."
  echo "Essai publié : essai-v$BUILD (le site et les règles ne sont pas touchés)"
  exit 0
fi

echo "== 7. Publication pour les clients"
ls -la aicha-services*.apk
if [ -f NOUVEAUTES.txt ]; then cp NOUVEAUTES.txt notes.txt; else echo "Mise à jour de l'application Aïcha Services" > notes.txt; fi
FILES=(aicha-services.apk aicha-services-arm64.apk)
if [ -f aicha-services-play.aab ]; then FILES+=(aicha-services-play.aab); fi
gh release create "v$BUILD" "${FILES[@]}" \
  --title "Mise à jour $BUILD" --notes-file notes.txt --latest
echo "Publié : v$BUILD"

echo "== 8. Site et boutique en ligne (ordinateur) — facultatif"
if ( bash ci/web.sh "$BUILD" ); then
  echo "Site à jour."
else
  echo "::warning::La boutique en ligne n'a pas pu être mise à jour (l'application Android est publiée quand même)."
fi

echo "== 9. Règles Firebase et worker Cloudflare (automatique si les secrets existent)"
bash ci/deploy.sh || echo "::warning::Mise en ligne automatique incomplète (voir l'étape 9)."
