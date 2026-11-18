#!/usr/bin/env bash
# Pousse les variables SMTP (et FORM_NEW_PROPRIETAIRE) vers le service Supabase
# du Coolify « Super Loc », puis redémarre le service.
#
# Source des valeurs : ~/.config/coolify/smtp.env (chmod 600, hors du repo).
# Aucune valeur n'est affichée : seuls le nom de la clé et le code HTTP sortent.
#
# Usage : scripts/set_coolify_smtp.sh [--no-restart]
set -euo pipefail

SERVICE_UUID="cdunt9h2uwm6xa4thutzlco5"
API="https://nov-aon.com/api/v1/services/${SERVICE_UUID}"
TOKEN_FILE="${HOME}/.config/coolify/token"
SMTP_FILE="${HOME}/.config/coolify/smtp.env"
KEYS=(SMTP_HOST SMTP_USER SMTP_PASS SMTP_FROM SMTP_ADMIN_EMAIL FORM_NEW_PROPRIETAIRE SMTP_PORT)
REQUIRED=(SMTP_HOST SMTP_USER SMTP_PASS)

[[ -r "$TOKEN_FILE" ]] || { echo "Token Coolify introuvable : $TOKEN_FILE" >&2; exit 1; }
[[ -r "$SMTP_FILE" ]]  || { echo "Fichier introuvable : $SMTP_FILE" >&2; exit 1; }
TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"

# Lecture clé=valeur sans `source` (aucune expansion shell des valeurs : un
# mot de passe contenant $ ou ` reste intact).
declare -A VAL=()
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
  key="${line%%=*}"; val="${line#*=}"
  key="$(echo "$key" | tr -d '[:space:]')"
  # Retire des guillemets englobants éventuels.
  if [[ "$val" =~ ^\"(.*)\"$ || "$val" =~ ^\'(.*)\'$ ]]; then val="${BASH_REMATCH[1]}"; fi
  VAL["$key"]="$val"
done < "$SMTP_FILE"

for k in "${REQUIRED[@]}"; do
  [[ -n "${VAL[$k]:-}" ]] || { echo "Valeur manquante dans $SMTP_FILE : $k" >&2; exit 1; }
done
# Valeurs dérivées raisonnables si laissées vides.
[[ -n "${VAL[SMTP_ADMIN_EMAIL]:-}" ]] || VAL[SMTP_ADMIN_EMAIL]="${VAL[SMTP_USER]}"
[[ -n "${VAL[SMTP_FROM]:-}" ]]        || VAL[SMTP_FROM]="HabitaFrance <${VAL[SMTP_USER]}>"
[[ -n "${VAL[SMTP_PORT]:-}" ]]        || VAL[SMTP_PORT]="587"

for k in "${KEYS[@]}"; do
  v="${VAL[$k]:-}"
  [[ -z "$v" ]] && { echo "$k : vide, ignorée"; continue; }
  body="$(python3 -c 'import json,sys; print(json.dumps({"key": sys.argv[1], "value": sys.argv[2], "is_preview": False}))' "$k" "$v")"
  code="$(curl -s -o /dev/null -w '%{http_code}' -X PATCH \
    -H "Authorization: Bearer ${TOKEN}" -H 'Content-Type: application/json' \
    --data-binary @- "${API}/envs" <<< "$body")"
  echo "$k -> HTTP $code"
done

if [[ "${1:-}" != "--no-restart" ]]; then
  code="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Authorization: Bearer ${TOKEN}" "${API}/restart")"
  echo "restart -> HTTP $code (le service met ~1-2 min à redevenir healthy)"
fi
