#!/usr/bin/env bash
# Mise en ligne automatique des « codes » :
#   - règles Firestore  (secret GitHub FIREBASE_SERVICE_ACCOUNT)
#   - worker Cloudflare (secrets CLOUDFLARE_API_TOKEN et CLOUDFLARE_ACCOUNT_ID)
# Chaque partie est facultative : sans le secret, elle est ignorée.
set -o pipefail
STATUS=0

if [ -n "${FIREBASE_SERVICE_ACCOUNT:-}" ]; then
  echo "-- Règles Firestore"
  SA=$(mktemp /tmp/sa-XXXXXX.json)
  printf '%s' "$FIREBASE_SERVICE_ACCOUNT" > "$SA"
  PID=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['project_id'])" "$SA" 2>/dev/null)
  if [ -z "$PID" ]; then
    echo "::warning::Secret FIREBASE_SERVICE_ACCOUNT illisible : collez tout le contenu du fichier .json de la clé."
    STATUS=1
  elif GOOGLE_APPLICATION_CREDENTIALS="$SA" npx --yes firebase-tools@13 deploy \
        --only firestore:rules --project "$PID" --non-interactive --force 2>&1 | tail -15; then
    echo "Règles Firestore publiées."
    # Index des listes « les plus récentes » (sans --force : on ne supprime
    # jamais un index créé à la main dans la console).
    if GOOGLE_APPLICATION_CREDENTIALS="$SA" npx --yes firebase-tools@13 deploy \
          --only firestore:indexes --project "$PID" --non-interactive 2>&1 | tail -15; then
      echo "Index Firestore publiés (leur création peut prendre quelques minutes)."
    else
      echo "::warning::Index Firestore non publiés : l'application affiche alors les listes complètes, comme avant."
    fi
  else
    echo "::warning::Les règles Firestore n'ont pas pu être publiées automatiquement (collez-les à la main cette fois)."
    STATUS=1
  fi
  rm -f "$SA"
else
  echo "Règles Firestore : secret FIREBASE_SERVICE_ACCOUNT absent, étape ignorée."
fi

if [ -n "${CLOUDFLARE_API_TOKEN:-}" ] && [ -n "${CLOUDFLARE_ACCOUNT_ID:-}" ]; then
  echo "-- Worker Cloudflare"
  if (cd cloudflare && npx --yes wrangler@3 deploy 2>&1 | tail -15); then
    echo "Worker Cloudflare publié."
  else
    echo "::warning::Le worker Cloudflare n'a pas pu être publié automatiquement."
    STATUS=1
  fi
else
  echo "Worker Cloudflare : secrets CLOUDFLARE_API_TOKEN / CLOUDFLARE_ACCOUNT_ID absents, étape ignorée."
fi
exit $STATUS
