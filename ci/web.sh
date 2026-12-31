#!/usr/bin/env bash
# Site de l'application (GitHub Pages) :
#   /            page d'accueil : commander en ligne, télécharger pour Android
#   /app/        boutique en ligne (version ordinateur, installable depuis Chrome)
#   /confidentialite.html, /suppression-compte.html
# Appelé par ci/build.sh ; un échec ici n'empêche PAS la publication de l'APK.
set -eo pipefail
BUILD="$1"
REPO="${GITHUB_REPOSITORY:?}"
NAME="${REPO#*/}"
# Domaine de la boutique (vide = adresse GitHub)
DOMAIN="aichaservices.com"
if [ -n "$DOMAIN" ]; then BASE="/"; else BASE="/$NAME/"; fi

echo "-- Fichiers web"
if [ ! -d web ]; then
  flutter create --platforms=web --org ml.aichaservices --project-name aicha_services . >/dev/null
  rm -f test/widget_test.dart
fi
dart run flutter_launcher_icons -f ci/icons-web.yaml || echo "(icônes web : valeurs par défaut)"
sed -i 's#<title>.*</title>#<title>Aïcha Services Market</title>#' web/index.html
sed -i 's#content="A new Flutter project."#content="Commandez en ligne chez Aïcha Services Market : impression, personnalisation, formation."#' web/index.html
sed -i 's#"apple-mobile-web-app-title" content="[^"]*"#"apple-mobile-web-app-title" content="Aïcha Services"#' web/index.html
python3 - <<'PY'
import json
p='web/manifest.json'; m=json.load(open(p))
m.update({"name":"Aïcha Services Market","short_name":"Aïcha Services",
  "description":"Boutique en ligne Aïcha Services Market",
  "background_color":"#FFFFFF","theme_color":"#1E8B09","start_url":".","display":"standalone"})
json.dump(m,open(p,'w'),ensure_ascii=False,indent=2)
PY
# Aperçu WhatsApp / Google + écran de chargement (avant, page blanche
# pendant le téléchargement d'environ 10 Mo).
python3 ci/web_index.py web/index.html "${DOMAIN:-}"

echo "-- Compilation web"
DEFINES=(--dart-define=BUILD_NUMBER=$BUILD)
for v in FIREBASE_WEB_API_KEY FIREBASE_WEB_APP_ID FIREBASE_SENDER_ID FIREBASE_PROJECT_ID FIREBASE_STORAGE_BUCKET; do
  if [ -n "${!v:-}" ]; then DEFINES+=("--dart-define=$v=${!v}"); fi
done
# Moteur d'affichage « auto » : léger sur téléphone (pas de téléchargement
# du moteur graphique de 5 à 7 Mo), complet sur ordinateur. Si cette version
# de Flutter ne connaît plus l'option, on compile sans.
RENDERER=(--web-renderer auto)
if ! flutter build web -h 2>/dev/null | grep -q -- "--web-renderer"; then RENDERER=(); fi
if ! flutter build web --release --base-href "$BASE" "${RENDERER[@]}" "${DEFINES[@]}" 2>&1 | tee web.log; then
  grep -E "Error:|error:|^lib/.*:[0-9]+:[0-9]+" -A1 web.log | grep -v "^--$" \
    | head -25 | while IFS= read -r l; do echo "::error::WEB $l"; done || true
  exit 1
fi

echo "-- Assemblage du site"
SITE=/tmp/site
rm -rf "$SITE" && mkdir -p "$SITE"
# L'application (catalogue) s'ouvre directement à l'adresse du site ;
# la page de téléchargement devient /telecharger.html
cp -r docs/. "$SITE/"
cp -r build/web/. "$SITE/"
cp assets/icon.png "$SITE/icon.png"
# Page de sondage : clé publique Firebase (non secrète, protégée par les règles).
SURVEY_KEY="${FIREBASE_WEB_API_KEY:-${FIREBASE_API_KEY:-AIzaSyBfFY0wJmsbrmkH9XHv-TXQiQ58t3HBias}}"
if [ -f "$SITE/sondage.html" ]; then sed -i "s|__FIREBASE_KEY__|$SURVEY_KEY|" "$SITE/sondage.html"; fi
# Anciens liens /app/ -> accueil
mkdir -p "$SITE/app"
printf '<!DOCTYPE html><meta charset="utf-8"><meta http-equiv="refresh" content="0; url=/"><link rel="canonical" href="/"><a href="/">Aïcha Services</a>\n' > "$SITE/app/index.html"
# Application Android téléchargeable directement depuis le site
# Version légère (37 Mo, téléphones 64 bits, la grande majorité) ; la version
# universelle (63 Mo) reste téléchargeable depuis GitHub pour les vieux téléphones.
if [ -f aicha-services-arm64.apk ]; then
  cp aicha-services-arm64.apk "$SITE/aicha-services.apk"
elif [ -f aicha-services.apk ]; then
  cp aicha-services.apk "$SITE/aicha-services.apk"
fi
touch "$SITE/.nojekyll"
if [ -n "$DOMAIN" ]; then echo "$DOMAIN" > "$SITE/CNAME"; fi

echo "-- Publication sur la branche gh-pages"
cd "$SITE"
git init -q -b gh-pages
git config user.name "aicha-build"
git config user.email "aicha-build@users.noreply.github.com"
git add -A
git commit -qm "Site v$BUILD"
git push -q -f "https://x-access-token:${GH_TOKEN}@github.com/${REPO}.git" gh-pages
if [ -n "$DOMAIN" ]; then echo "Site publié : https://$DOMAIN/"; else echo "Site publié : https://${REPO%%/*}.github.io/$NAME/"; fi
