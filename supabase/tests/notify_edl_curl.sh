#!/usr/bin/env bash
# Test curl de l'edge function notify-edl (ticket W3-3) — base LOCALE uniquement.
# Prérequis : `supabase start` (edge runtime + Mailpit sur :54324), comptes QA
# (scripts/qa/seed_test_users.py), EDL 4 (Camille propriétaire / Lucas locataire,
# chambre 1 « Chambre Jardin », bail signé des 2 côtés) et DEV_TEST_EMAIL vide.
# Aucun secret n'est imprimé : le mot de passe des comptes QA est lu dans le script
# de seed, la clé anon via `supabase status -o env`.
# Effets : e-mails dans Mailpit ; le nom de la chambre 1 et les colonnes bail_* de
# l'EDL 4 sont modifiés PUIS RESTAURÉS (trap EXIT). Aucune notification créée par
# la restauration (les échéances existent déjà : inserted = 0).
set -u
cd "$(dirname "$0")/../.."
API=http://127.0.0.1:54321
MP=http://127.0.0.1:54324/api/v1
PSQL="docker exec -i supabase_db_habitafrance psql -U postgres -At -v ON_ERROR_STOP=1"
ANON=$(supabase status -o env 2>/dev/null | sed -n 's/^ANON_KEY="\?\([^"]*\)"\?$/\1/p')
[ -n "$ANON" ] || { echo "clé anon introuvable (supabase status)"; exit 2; }
fail=0
ok()  { echo "  ok   $1"; }
ko()  { echo "  FAIL $1"; fail=$((fail+1)); }
check() { if [ "$2" = "1" ]; then ok "$1"; else ko "$1"; fi; }
yes_if() { if eval "$1"; then echo 1; else echo 0; fi; }

pwd_of() { python3 -I - "$1" <<'PY'
import re,sys
t=open('scripts/qa/seed_test_users.py',encoding='utf-8').read()
m=re.search(r'\("'+re.escape(sys.argv[1])+r'",\s*"([^"]+)"',t)
print(m.group(1) if m else '')
PY
}
login() { # email -> jwt
  local pw; pw=$(pwd_of "$1")
  curl -s "$API/auth/v1/token?grant_type=password" -H "apikey: $ANON" -H 'Content-Type: application/json' \
    -d "$(python3 -I -c 'import json,sys;print(json.dumps({"email":sys.argv[1],"password":sys.argv[2]}))' "$1" "$pw")" \
  | python3 -I -c 'import json,sys;print(json.load(sys.stdin).get("access_token",""))'
}
call() { # jwt body -> "status|json"
  local out code
  out=$(curl -s -w $'\n%{http_code}' "$API/functions/v1/notify-edl" \
    -H "apikey: $ANON" -H "Authorization: Bearer $1" -H 'Content-Type: application/json' -d "$2")
  code=${out##*$'\n'}; echo "$code|${out%$'\n'*}"
}
mp_ids() { curl -s "$MP/messages?limit=200" | python3 -I -c 'import json,sys;print(" ".join(m["ID"] for m in json.load(sys.stdin)["messages"]))'; }
# Id du premier e-mail apparu depuis $BEFORE pour le destinataire $1
new_mail_for() {
  curl -s "$MP/messages?limit=200" | python3 -I -c '
import json,sys
before=set(sys.argv[1].split()); to=sys.argv[2].lower()
for m in json.load(sys.stdin)["messages"]:
    if m["ID"] in before: continue
    if any(a["Address"].lower()==to for a in m["To"]): print(m["ID"]); break' "$BEFORE" "$1"
}
mail_field() { curl -s "$MP/message/$1" | python3 -I -c 'import json,sys;print(json.load(sys.stdin).get(sys.argv[1],""))' "$2"; }

# ── Sauvegarde / restauration (trap) ──────────────────────────────────────────
ORIG_ROOM=$($PSQL -c "select room_name from \"Chambres\" where id=1")
ORIG_BAIL=$($PSQL -F '|' -c "select coalesce(bail_proprietaire_signature_url,''),coalesce(bail_proprietaire_signed_at::text,''),coalesce(bail_locataire_signature_url,''),coalesce(bail_locataire_signed_at::text,'') from etat_de_lieux where id=4")
restore() {
  local sp sat sl lat
  IFS='|' read -r sp sat sl lat <<<"$ORIG_BAIL"
  $PSQL -c "update \"Chambres\" set room_name=\$q\$${ORIG_ROOM}\$q\$ where id=1" >/dev/null
  $PSQL -c "update etat_de_lieux set bail_proprietaire_signature_url=nullif(\$q\$$sp\$q\$,''), bail_proprietaire_signed_at=nullif('$sat','')::timestamptz, bail_locataire_signature_url=nullif(\$q\$$sl\$q\$,''), bail_locataire_signed_at=nullif('$lat','')::timestamptz where id=4" >/dev/null
}
trap restore EXIT
N0=$($PSQL -c "select count(*) from \"Notifications\"")

CAM=$(login camille.dubois.qa@habitafrance.local)
LUC=$(login lucas.martin.qa@habitafrance.local)
SOF=$(login sofia.bernard.qa@habitafrance.local)
[ -n "$CAM" ] && [ -n "$LUC" ] && [ -n "$SOF" ] || { echo "login QA impossible"; exit 2; }

echo "== a_signer (Camille -> Lucas), nom de chambre piégé pour vérifier l'échappement"
$PSQL -c "update \"Chambres\" set room_name='Chambre <script>alert(1)</script> & \"Jardin\"' where id=1" >/dev/null
BEFORE=$(mp_ids)
R=$(call "$CAM" '{"edlId":4,"event":"a_signer"}')
check "HTTP 200 + sent=true ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
ID=$(new_mail_for lucas.martin.qa@habitafrance.local)
if [ -n "$ID" ]; then
  H=$(mail_field "$ID" HTML); S=$(mail_field "$ID" Subject)
  check "objet explicite : $S" "$(yes_if '[[ "$S" == "État des lieux à signer — Résidence Les Tilleuls · "* ]]')"
  check "prénom « Bonjour Lucas »" "$(yes_if '[[ "$H" == *"Bonjour Lucas,"* ]]')"
  check "bailleur nommé (Camille Dubois)" "$(yes_if '[[ "$H" == *"Camille Dubois"* ]]')"
  check "lien vers l'app (href=http://localhost:44785/)" "$(yes_if '[[ "$H" == *"href=\"http://localhost:44785/\""* ]]')"
  check "date d'entrée 01/12/2026" "$(yes_if '[[ "$H" == *"01/12/2026"* ]]')"
  check "HTML échappé (pas de <script> brut)" "$(yes_if '[[ "$H" != *"<script>"* && "$H" == *"&lt;script&gt;"* ]]')"
  NB=$(curl -s "$MP/message/$ID" | python3 -I -c 'import json,sys;d=json.load(sys.stdin);print(len(d["To"])+len(d["Cc"]))')
  check "un seul destinataire (pas de Cc/colocataire)" "$(yes_if '[ "$NB" = 1 ]')"
else ko "e-mail a_signer pour Lucas absent de Mailpit"; fi
$PSQL -c "update \"Chambres\" set room_name=\$q\$${ORIG_ROOM}\$q\$ where id=1" >/dev/null

echo "== bail_a_signer : Camille a signé, Lucas non"
$PSQL -c "update etat_de_lieux set bail_proprietaire_signature_url='sig-cam', bail_proprietaire_signed_at=now()-interval '1 hour', bail_locataire_signature_url=null, bail_locataire_signed_at=null where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(call "$CAM" '{"edlId":4,"event":"bail_a_signer"}')
check "Camille -> Lucas envoyé ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
ID=$(new_mail_for lucas.martin.qa@habitafrance.local)
if [ -n "$ID" ]; then
  H=$(mail_field "$ID" HTML); S=$(mail_field "$ID" Subject)
  check "objet « Bail à signer — … » : $S" "$(yes_if '[[ "$S" == "Bail à signer — Résidence Les Tilleuls · "* ]]')"
  check "prénom + lien + bailleur + chambre" "$(yes_if '[[ "$H" == *"Bonjour Lucas,"* && "$H" == *"href=\"http://localhost:44785/\""* && "$H" == *"Camille Dubois"* && "$H" == *"Chambre Jardin"* ]]')"
else ko "e-mail bail_a_signer pour Lucas absent"; fi
R=$(call "$LUC" '{"edlId":4,"event":"bail_a_signer"}')
check "Lucas (n'a pas signé) -> ignoré ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":false"* && "$R" == *skipped* ]]')"
R=$(call "$CAM" '{"edlId":4,"event":"bail_signe"}')
check "bail_signe refusé tant que les 2 n'ont pas signé ($R)" "$(yes_if '[[ "$R" == *skipped* ]]')"

echo "== bail_signe : les deux ont signé -> e-mail à l'AUTRE partie, dans les deux sens"
$PSQL -c "update etat_de_lieux set bail_locataire_signature_url='sig-luc', bail_locataire_signed_at=now() where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(call "$LUC" '{"edlId":4,"event":"bail_signe"}')
check "Lucas -> Camille envoyé ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
ID=$(new_mail_for camille.dubois.qa@habitafrance.local)
if [ -n "$ID" ]; then
  H=$(mail_field "$ID" HTML); S=$(mail_field "$ID" Subject)
  check "objet « Bail signé — … » : $S" "$(yes_if '[[ "$S" == "Bail signé — Résidence Les Tilleuls · "* ]]')"
  check "prénom Camille + Locataire Lucas Martin + lien" "$(yes_if '[[ "$H" == *"Bonjour Camille,"* && "$H" == *"Lucas Martin"* && "$H" == *"href=\"http://localhost:44785/\""* ]]')"
  check "échéances annoncées seulement si elles existent" "$(yes_if '[[ "$H" == *"disponibles dans la rubrique"* ]]')"
else ko "e-mail bail_signe pour Camille absent"; fi
BEFORE=$(mp_ids)
R=$(call "$CAM" '{"edlId":4,"event":"bail_signe"}')
check "Camille (1re signataire) -> Lucas aussi prévenu ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
check "e-mail reçu par Lucas, prénom + bailleur" "$(yes_if '[ -n "$(new_mail_for lucas.martin.qa@habitafrance.local)" ]')"

echo "== accès / authentification"
R=$(call "$SOF" '{"edlId":4,"event":"a_signer"}')
check "Sofia (sans accès à l'EDL 4) -> 403 ($R)" "$(yes_if '[[ "$R" == 403\|* ]]')"
R=$(call "$SOF" '{"edlId":4,"event":"bail_signe"}')
check "Sofia bail_signe -> 403 ($R)" "$(yes_if '[[ "$R" == 403\|* ]]')"
R=$(call "$LUC" '{"edlId":4,"event":"a_signer"}')
check "Lucas (locataire) a_signer -> 403 ($R)" "$(yes_if '[[ "$R" == 403\|* ]]')"
R=$(call "bidon" '{"edlId":4,"event":"a_signer"}')
check "JWT invalide -> 401 ($R)" "$(yes_if '[[ "$R" == 401\|* ]]')"
BEFORE=$(mp_ids)
R=$(call "$CAM" '{"edlId":4,"event":"a_signer","mailTo":"pirate@example.com"}')
check "mailTo arbitraire ignoré : 200 + rien pour pirate@ ($R)" "$(yes_if '[[ "$R" == 200\|* && -z "$(new_mail_for pirate@example.com)" ]]')"

N1=$($PSQL -c "select count(*) from \"Notifications\"")
check "aucune notification créée par ces appels ($N0 -> $N1)" "$(yes_if '[ "$N0" = "$N1" ]')"
echo; [ $fail -eq 0 ] && echo "PASS : tous les contrôles notify-edl" || echo "ECHEC : $fail contrôle(s)"
exit $fail
