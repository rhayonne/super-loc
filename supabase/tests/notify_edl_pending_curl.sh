#!/usr/bin/env bash
# Test curl (ticket W3-8) : e-mails « à signer » (notify-edl) envoyés à un compte
# NON ACTIVÉ (needs_completion = true) + métadonnée `invited_by_name` posée par
# invite-locataire. Base LOCALE uniquement.
# Prérequis : `supabase start` (edge runtime + Mailpit :54324), comptes QA
# (scripts/qa/seed_test_users.py), EDL 4 (Camille propriétaire, bail signé par
# personne), DEV_TEST_EMAIL vide.
# Aucun secret n'est imprimé : la clé service_role est lue via
# `supabase status -o env` dans une variable, jamais affichée.
# Effets : crée DEUX comptes jetables (qa-jetable-w38@ / qa-jetable-w38b@), pointe
# temporairement EDL 4 dessus, puis (trap EXIT) restaure l'EDL 4 AVANT de
# supprimer les comptes (clé étrangère) et affiche le nombre de lignes restantes.
# Mailpit n'est PAS vidé.
set -u
cd "$(dirname "$0")/../.."
API=http://127.0.0.1:54321
MP=http://127.0.0.1:54324/api/v1
PSQL="docker exec -i supabase_db_habitafrance psql -U postgres -At -v ON_ERROR_STOP=1"
ENVOUT=$(supabase status -o env 2>/dev/null)
ANON=$(printf '%s\n' "$ENVOUT" | sed -n 's/^ANON_KEY="\?\([^"]*\)"\?$/\1/p')
SRV=$(printf '%s\n' "$ENVOUT" | sed -n 's/^SERVICE_ROLE_KEY="\?\([^"]*\)"\?$/\1/p')
unset ENVOUT
[ -n "$ANON" ] && [ -n "$SRV" ] || { echo "clés locales introuvables (supabase status)"; exit 2; }
fail=0
ok()  { echo "  ok   $1"; }
ko()  { echo "  FAIL $1"; fail=$((fail+1)); }
check() { if [ "$2" = "1" ]; then ok "$1"; else ko "$1"; fi; }
yes_if() { if eval "$1"; then echo 1; else echo 0; fi; }

E1=qa-jetable-w38@habitafrance.local   # créé via l'API admin (contrôle activé/non activé)
E2=qa-jetable-w38b@habitafrance.local  # créé via invite-locataire (par Camille)
ID1=""; ID2=""

pwd_of() { python3 -I - "$1" <<'PY'
import re,sys
t=open('scripts/qa/seed_test_users.py',encoding='utf-8').read()
m=re.search(r'\("'+re.escape(sys.argv[1])+r'",\s*"([^"]+)"',t)
print(m.group(1) if m else '')
PY
}
login() {
  local pw; pw=$(pwd_of "$1")
  curl -s "$API/auth/v1/token?grant_type=password" -H "apikey: $ANON" -H 'Content-Type: application/json' \
    -d "$(python3 -I -c 'import json,sys;print(json.dumps({"email":sys.argv[1],"password":sys.argv[2]}))' "$1" "$pw")" \
  | python3 -I -c 'import json,sys;print(json.load(sys.stdin).get("access_token",""))'
}
fn() { # fonction jwt body -> "status|json"
  local out code
  out=$(curl -s -w $'\n%{http_code}' "$API/functions/v1/$1" \
    -H "apikey: $ANON" -H "Authorization: Bearer $2" -H 'Content-Type: application/json' -d "$3")
  code=${out##*$'\n'}; echo "$code|${out%$'\n'*}"
}
admin() { # méthode chemin [corps]
  curl -s -X "$1" "$API/auth/v1/admin/$2" -H "apikey: $SRV" -H "Authorization: Bearer $SRV" \
    -H 'Content-Type: application/json' ${3:+-d "$3"}
}
jget() { python3 -I -c 'import json,sys;d=json.load(sys.stdin);print(d.get(sys.argv[1],""))' "$1"; }
mp_ids() { curl -s "$MP/messages?limit=200" | python3 -I -c 'import json,sys;print(" ".join(m["ID"] for m in json.load(sys.stdin)["messages"]))'; }
new_mail_for() {
  curl -s "$MP/messages?limit=200" | python3 -I -c '
import json,sys
before=set(sys.argv[1].split()); to=sys.argv[2].lower()
for m in json.load(sys.stdin)["messages"]:
    if m["ID"] in before: continue
    if any(a["Address"].lower()==to for a in m["To"]): print(m["ID"]); break' "$BEFORE" "$1"
}
mail_field() { curl -s "$MP/message/$1" | python3 -I -c 'import json,sys;print(json.load(sys.stdin).get(sys.argv[1],""))' "$2"; }
meta() { $PSQL -c "select coalesce(raw_user_meta_data->>'$2','') from auth.users where id='$1'"; }

# ── Sauvegarde / restauration (trap) ──────────────────────────────────────────
ORIG_LOC=$($PSQL -c "select locataire_id from etat_de_lieux where id=4")
ORIG_BAIL=$($PSQL -F '|' -c "select coalesce(bail_proprietaire_signature_url,''),coalesce(bail_proprietaire_signed_at::text,''),coalesce(bail_locataire_signature_url,''),coalesce(bail_locataire_signed_at::text,'') from etat_de_lieux where id=4")
N0=$($PSQL -c "select count(*) from \"Notifications\"")
cleanup() {
  local sp sat sl lat
  IFS='|' read -r sp sat sl lat <<<"$ORIG_BAIL"
  $PSQL -c "update etat_de_lieux set locataire_id='$ORIG_LOC', bail_proprietaire_signature_url=nullif(\$q\$$sp\$q\$,''), bail_proprietaire_signed_at=nullif('$sat','')::timestamptz, bail_locataire_signature_url=nullif(\$q\$$sl\$q\$,''), bail_locataire_signed_at=nullif('$lat','')::timestamptz where id=4" >/dev/null
  [ -n "$ID1" ] && admin DELETE "users/$ID1" >/dev/null
  [ -n "$ID2" ] && admin DELETE "users/$ID2" >/dev/null
  echo "== nettoyage : lignes restantes pour les comptes jetables"
  echo "   auth.users            : $($PSQL -c "select count(*) from auth.users where email like 'qa-jetable-w38%'")"
  echo "   Users_Client          : $($PSQL -c "select count(*) from \"Users_Client\" where email like 'qa-jetable-w38%'")"
  echo "   etat_de_lieux (loc.)  : $($PSQL -c "select count(*) from etat_de_lieux e join auth.users u on u.id=e.locataire_id where u.email like 'qa-jetable-w38%'")  (EDL 4 locataire restauré : $($PSQL -c "select (locataire_id='$ORIG_LOC') from etat_de_lieux where id=4"))"
  echo "   preneurs              : $($PSQL -c "select count(*) from etat_de_lieux_preneurs p where p.nom ilike 'Jetable W38%'")"
  echo "   Notifications créées  : $(( $($PSQL -c "select count(*) from \"Notifications\"") - N0 )) (avant/après)"
}
trap cleanup EXIT

CAM=$(login camille.dubois.qa@habitafrance.local)
[ -n "$CAM" ] || { echo "login QA impossible"; exit 2; }
$PSQL -c "select count(*) from auth.users where email like 'qa-jetable-w38%'" | grep -qx 0 || { echo "comptes jetables déjà présents : abandon"; exit 2; }

echo "== création des comptes jetables"
R=$(admin POST users "$(python3 -I -c 'import json,sys;print(json.dumps({"email":sys.argv[1],"password":"Jetable-W38-pass!","email_confirm":True,"user_metadata":{"full_name":"Jetable W38","type_code":"locataire","needs_completion":True}}))' "$E1")")
ID1=$(printf '%s' "$R" | jget id)
check "compte admin-API créé (non activé)" "$(yes_if '[ -n "$ID1" ]')"
BEFORE=$(mp_ids)
R=$(fn invite-locataire "$CAM" "$(python3 -I -c 'import json,sys;print(json.dumps({"fullName":"Jetable W38b","email":sys.argv[1],"immeubleNom":"Résidence Test W38","chambreNom":"Chambre W38","dateEntree":"2026-12-01","redirectTo":"http://localhost:44785/"}))' "$E2")")
ID2=$(printf '%s' "${R#*|}" | jget userId)
check "invite-locataire : 200 + emailSent=true" "$(yes_if '[[ "$R" == 200\|*"\"emailSent\":true"* && -n "$ID2" ]]')"
M=$(new_mail_for "$E2")
if [ -n "$M" ]; then
  H=$(mail_field "$M" HTML)
  check "e-mail d'invitation nomme le logement + chambre + date d'entrée" "$(yes_if '[[ "$H" == *"Résidence Test W38"* && "$H" == *"Chambre W38"* && "$H" == *"1er décembre 2026"* ]]')"
else ko "e-mail d'invitation absent de Mailpit"; fi
CAMNAME=$($PSQL -c "select full_name from \"Users_Client\" where email='camille.dubois.qa@habitafrance.local'")
check "metadata invited_by_name = nom de l'appelant (serveur)" "$(yes_if '[ "$(meta "$ID2" invited_by_name)" = "$CAMNAME" ]')"
check "metadata invited_by_role = proprietaire" "$(yes_if '[ "$(meta "$ID2" invited_by_role)" = proprietaire ]')"

echo "== resend : user_metadata fusionné (invited_by_name conservé)"
R=$(fn invite-locataire "$CAM" "$(python3 -I -c 'import json,sys;print(json.dumps({"resend":True,"userId":sys.argv[1],"email":"x@x.x","redirectTo":"http://localhost:44785/"}))' "$ID2")")
check "resend 200 + emailSent ($R)" "$(yes_if '[[ "$R" == 200\|*"\"emailSent\":true"* ]]')"
check "invited_by_name conservé après resend" "$(yes_if '[ "$(meta "$ID2" invited_by_name)" = "$CAMNAME" ]')"
check "needs_completion toujours true" "$(yes_if '[ "$(meta "$ID2" needs_completion)" = true ]')"

echo "== a_signer -> compte NON ACTIVÉ (w38b, invité, jeton recovery actif)"
TOK0=$($PSQL -c "select md5(coalesce(recovery_token,'')||coalesce(recovery_sent_at::text,'')) from auth.users where id='$ID2'")
$PSQL -c "update etat_de_lieux set locataire_id='$ID2' where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(fn notify-edl "$CAM" '{"edlId":4,"event":"a_signer"}')
check "200 + sent=true ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
M=$(new_mail_for "$E2")
if [ -n "$M" ]; then
  H=$(mail_field "$M" HTML); S=$(mail_field "$M" Subject)
  check "objet inchangé : $S" "$(yes_if '[[ "$S" == "État des lieux à signer"* ]]')"
  check "texte « activez-le d'abord, puis connectez-vous pour signer »" "$(yes_if '[[ "$H" == *"activez-le d"*"abord, puis connectez-vous pour signer"* ]]')"
  check "AUCUN lien/bouton (pas de href, pas de token)" "$(yes_if '[[ "$H" != *"href="* && "$H" != *"token="* && "$H" != *"/auth/v1/verify"* ]]')"
  check "pas de consigne « Connectez-vous… rubrique État des lieux »" "$(yes_if '[[ "$H" != *"rubrique"* ]]')"
else ko "e-mail a_signer pour w38b absent"; fi
TOK1=$($PSQL -c "select md5(coalesce(recovery_token,'')||coalesce(recovery_sent_at::text,'')) from auth.users where id='$ID2'")
check "jeton recovery de l'invitation NON régénéré (lien d'invitation intact)" "$(yes_if '[ "$TOK0" = "$TOK1" ]')"

echo "== bail_a_signer (Camille a signé, locataire non) -> compte NON ACTIVÉ"
$PSQL -c "update etat_de_lieux set bail_proprietaire_signature_url='sig-cam', bail_proprietaire_signed_at=now()-interval '1 hour', bail_locataire_signature_url=null, bail_locataire_signed_at=null where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(fn notify-edl "$CAM" '{"edlId":4,"event":"bail_a_signer"}')
check "200 + sent=true ($R)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* ]]')"
M=$(new_mail_for "$E2")
if [ -n "$M" ]; then
  H=$(mail_field "$M" HTML); S=$(mail_field "$M" Subject)
  check "objet « Bail à signer » : $S" "$(yes_if '[[ "$S" == "Bail à signer"* ]]')"
  check "texte d'activation présent, aucun lien" "$(yes_if '[[ "$H" == *"pour signer"* && "$H" == *"activez-le"* && "$H" != *"href="* && "$H" != *"token="* ]]')"
else ko "e-mail bail_a_signer pour w38b absent"; fi
check "phrase « si le lien a expiré, demandez à <bailleur> de vous la renvoyer »" "$(yes_if '[[ "$H" == *"a expiré, demandez à Camille Dubois de vous la renvoyer"* ]]')"
echo "== bail_signe -> compte NON ACTIVÉ : PAS de texte « pour signer »"
$PSQL -c "update etat_de_lieux set bail_locataire_signature_url='sig-luc', bail_locataire_signed_at=now() where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(fn notify-edl "$CAM" '{"edlId":4,"event":"bail_signe"}')
M=$(new_mail_for "$E2"); H=$([ -n "$M" ] && mail_field "$M" HTML)
check "bail_signe : envoyé, sans consigne d'activation (« pour signer » absent)" "$(yes_if '[[ "$R" == 200\|*"\"sent\":true"* && -n "$H" && "$H" != *"activez-le"* ]]')"
$PSQL -c "update etat_de_lieux set bail_locataire_signature_url=null, bail_locataire_signed_at=null where id=4" >/dev/null
TOK2=$($PSQL -c "select md5(coalesce(recovery_token,'')||coalesce(recovery_sent_at::text,'')) from auth.users where id='$ID2'")
check "jeton recovery toujours intact" "$(yes_if '[ "$TOK0" = "$TOK2" ]')"

echo "== contrôle : compte créé via l'API admin, puis ACTIVÉ -> texte normal"
$PSQL -c "update etat_de_lieux set locataire_id='$ID1', bail_proprietaire_signature_url=null, bail_proprietaire_signed_at=null where id=4" >/dev/null
BEFORE=$(mp_ids)
R=$(fn notify-edl "$CAM" '{"edlId":4,"event":"a_signer"}')
M=$(new_mail_for "$E1"); H=$([ -n "$M" ] && mail_field "$M" HTML)
check "w38 non activé (admin API) : texte d'activation, sans lien" "$(yes_if '[[ "$H" == *"activez-le"* && "$H" != *"href="* ]]')"
admin PUT "users/$ID1" '{"user_metadata":{"needs_completion":false}}' >/dev/null
BEFORE=$(mp_ids)
R=$(fn notify-edl "$CAM" '{"edlId":4,"event":"a_signer"}')
M=$(new_mail_for "$E1"); H=$([ -n "$M" ] && mail_field "$M" HTML)
check "w38 activé : texte normal (« rubrique », bouton), sans consigne d'activation" "$(yes_if '[[ "$H" == *"rubrique"* && "$H" == *"href=\"http://localhost:44785/\""* && "$H" != *"activez-le"* ]]')"

echo; [ $fail -eq 0 ] && echo "PASS : tous les contrôles W3-8" || echo "ECHEC : $fail contrôle(s)"
exit $fail
