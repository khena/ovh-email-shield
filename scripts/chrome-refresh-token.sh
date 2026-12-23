#!/usr/bin/env bash
# Génère un refresh token OAuth pour l'API Chrome Web Store (client "Desktop app")
# et peut le déposer directement dans le secret GitHub CHROME_REFRESH_TOKEN.
# Le secret client et le token ne sont jamais affichés ni écrits sur disque.
#
# Usage (dans un vrai terminal, depuis le dépôt) : ./scripts/chrome-refresh-token.sh
# Prérequis : client OAuth de type "Desktop app", application OAuth en statut
# "In production" (en "Testing", le token expire au bout de 7 jours), gh connecté.
set -euo pipefail

REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)

PORT=8818
REDIRECT="http://localhost:${PORT}"
SCOPE="https://www.googleapis.com/auth/chromewebstore"

urlencode() { python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }

read -rp  "CLIENT_ID     : " CLIENT_ID
read -rsp "CLIENT_SECRET : " CLIENT_SECRET; echo

AUTH_URL="https://accounts.google.com/o/oauth2/v2/auth?client_id=$(urlencode "$CLIENT_ID")&redirect_uri=$(urlencode "$REDIRECT")&response_type=code&scope=$(urlencode "$SCOPE")&access_type=offline&prompt=consent"

cat <<EOF

1) Ouvrez cette adresse dans votre navigateur (connectez-vous avec le compte
   propriétaire de l'extension, acceptez l'avertissement « application non vérifiée ») :

$AUTH_URL

2) Google redirige ensuite vers ${REDIRECT}/?code=... : la page affichera
   « connexion refusée », c'est normal. Copiez l'adresse COMPLÈTE de la barre d'adresse.

EOF
read -rsp "Adresse complète de la page de redirection (masquée) : " REDIRECTED; echo

CODE=$(python3 -c '
import sys, urllib.parse
q = urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).query)
if "error" in q: sys.exit("Google a renvoyé une erreur : " + q["error"][0])
print(q["code"][0])' "$REDIRECTED")

RESPONSE=$(curl -s https://oauth2.googleapis.com/token \
  --data-urlencode "code=$CODE" \
  --data-urlencode "client_id=$CLIENT_ID" \
  --data-urlencode "client_secret=$CLIENT_SECRET" \
  --data-urlencode "redirect_uri=$REDIRECT" \
  --data-urlencode "grant_type=authorization_code")

REFRESH_TOKEN=$(python3 -c 'import sys,json;print(json.loads(sys.argv[1]).get("refresh_token",""))' "$RESPONSE")
if [[ -z "$REFRESH_TOKEN" ]]; then
  echo "❌ Pas de refresh token. Réponse de Google (sans secret) :"
  python3 -c 'import sys,json;d=json.loads(sys.argv[1]);print({k:v for k,v in d.items() if "token" not in k})' "$RESPONSE"
  exit 1
fi
echo "✅ Refresh token obtenu."

read -rp "Mettre à jour le secret CHROME_REFRESH_TOKEN de $REPO maintenant ? [o/N] " ok
if [[ "$ok" =~ ^[oOyY]$ ]]; then
  printf '%s' "$REFRESH_TOKEN" | gh secret set CHROME_REFRESH_TOKEN --repo "$REPO"
  echo "✅ Secret mis à jour."
  read -rp "Le CLIENT_ID/SECRET est-il différent de celui déjà enregistré dans GitHub ? [o/N] " diff
  if [[ "$diff" =~ ^[oOyY]$ ]]; then
    printf '%s' "$CLIENT_ID"     | gh secret set CHROME_CLIENT_ID     --repo "$REPO"
    printf '%s' "$CLIENT_SECRET" | gh secret set CHROME_CLIENT_SECRET --repo "$REPO"
    echo "✅ CHROME_CLIENT_ID et CHROME_CLIENT_SECRET mis à jour."
  fi
else
  echo "Token non enregistré (il n'est conservé nulle part)."
fi
