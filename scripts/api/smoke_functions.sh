#!/usr/bin/env bash
# Smoke das rotas /functions/v1 (E4) contra o contêiner `api` + Mailpit + sandbox Postgres. Só status e chaves
# (nunca tokens/senhas). Cria 2 usuários de teste e os remove ao final.
# Uso: sg docker -c "scripts/api/smoke_functions.sh"
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
A="http://127.0.0.1:${API_PORT:-54430}"
M="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
H=(-H 'apikey: smoke' -H 'Content-Type: application/json')
P="Sup3rSecret!smoke1"
code() { curl -s -o /tmp/smokef.body -w '%{http_code}' "$@"; }
js() { python3 -c "import json; d=json.load(open('/tmp/smokef.body')); print(d$1)" 2>/dev/null; }
step() { printf '%-50s %s\n' "$1" "$2"; }
fail=0; chk() { [ "$2" = "$3" ] && step "$1" "OK ($2)" || { step "$1" "FALHA (esperado $3, veio $2)"; fail=1; }; }
psqlc() { docker exec -i habitafrance_pg_db psql -U postgres -d postgres -X -q -At -c "$1"; }

novo_usuario() {   # $1 = prefixo ; imprime "email token"
  local e="$1-$(date +%s%N)@example.fr"
  curl -s -o /dev/null "${H[@]}" -X POST "$A/auth/v1/signup" -d "{\"email\":\"$e\"}"
  sleep 1.5
  local id=$(curl -s "$M/search?query=to:$e" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
  local l=$(curl -s "$M/message/$id" | python3 -c "import json,sys,re; t=json.load(sys.stdin)['Text']; m=re.search(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)',t); print(m.group(1)+' '+m.group(2)) if m else None")
  # E4c: o link abre a sessão LIMITADA; a 1ª senha (POST /password/set) devolve a sessão normal
  local lim=$(curl -s "${H[@]}" -X POST "$A/auth/v1/redeem" -d "{\"token\":\"${l% *}\",\"kind\":\"${l#* }\"}" | python3 -c "import json,sys; print(json.load(sys.stdin)['access_token'])")
  curl -s "${H[@]}" -H "Authorization: Bearer $lim" -X POST "$A/auth/v1/password/set" -d "{\"password\":\"$P\"}" | python3 -c "import json,sys; print(json.load(sys.stdin)['access_token'])" > /tmp/smokef.tok
  echo "$e $(cat /tmp/smokef.tok)"
}

chk "sem JWT -> 401" "$(code "${H[@]}" -X POST "$A/functions/v1/log-connection" -d '{}')" 401
step "  Content-Type" "$(curl -s -o /dev/null -w '%{content_type}' "${H[@]}" -X POST "$A/functions/v1/log-connection" -d '{}')"
step "  chave error" "$(js ".get('error','AUSENTE')")"

read -r PE PT < <(novo_usuario smokefn-prop)
psqlc "update public.\"Users_Client\" set type_user_id=(select id from public.\"User_Types_Reference\" where code='proprietaire'), active=true where email='$PE'" >/dev/null
chk "log-connection" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/log-connection" -d '{"timezone":"Europe/Paris"}')" 200
step "  ok" "$(js "['ok']")"

LE="smokefn-loc-$(date +%s%N)@example.fr"
chk "invite-locataire (create)" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/invite-locataire" -d "{\"fullName\":\"Loc Smoke\",\"email\":\"$LE\",\"redirectTo\":\"http://localhost:44785/\"}")" 200
step "  chaves" "emailSent=$(js "['emailSent']") userId=$( [ -n "$(js "['userId']")" ] && echo presente) ott_na_resposta=$(grep -c 'ott=' /tmp/smokef.body)"
LID=$(js "['userId']")
sleep 1.5
LK=$(curl -s "$M/search?query=to:$LE" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
[ -n "$LK" ] && step "e-mail de convite no Mailpit" "OK" || { step "e-mail de convite no Mailpit" "FALHA"; fail=1; }
chk "invite-locataire (resend, e-mail do corpo ignorado)" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/invite-locataire" -d "{\"resend\":true,\"userId\":\"$LID\",\"email\":\"atacante@evil.fr\"}")" 200
chk "invite-locataire (test, nao super_admin)" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/invite-locataire" -d '{"test":true,"email":"x@example.fr"}')" 403
chk "invite-locataire (del)" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/invite-locataire" -d "{\"del\":true,\"userId\":\"$LID\"}")" 200
chk "manage-user-auth como proprietaire" "$(code "${H[@]}" -H "Authorization: Bearer $PT" -X POST "$A/functions/v1/manage-user-auth" -d "{\"targetUserId\":\"$LID\",\"action\":\"ban\"}")" 403
chk "notify-proprietaire (publica, e-mail desconhecido)" "$(code "${H[@]}" -X POST "$A/functions/v1/notify-proprietaire" -d '{"email":"ninguem@example.fr"}')" 200
step "  reason" "$(js "['reason']")"

read -r DE DT < <(novo_usuario smokefn-del)
chk "delete-account" "$(code "${H[@]}" -H "Authorization: Bearer $DT" -X POST "$A/functions/v1/delete-account")" 200
chk "JWT da conta apagada -> 401" "$(code "${H[@]}" -H "Authorization: Bearer $DT" -X POST "$A/functions/v1/log-connection" -d '{}')" 401

psqlc "update public.\"Users_Client\" set invited_by_proprietaire_id=null where email like 'smokefn-%@example.fr'" >/dev/null
psqlc "delete from public.connection_logs where user_email like 'smokefn-%@example.fr'" >/dev/null
psqlc "select app_auth.user_delete(id) from app_auth.users where email like 'smokefn-%@example.fr'" >/dev/null
[ $fail = 0 ] && echo "SMOKE FUNCTIONS OK" || { echo "SMOKE FUNCTIONS COM FALHAS"; exit 1; }
