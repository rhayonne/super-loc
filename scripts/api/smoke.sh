#!/usr/bin/env bash
# Smoke com curl contra o contêiner `api` (porta do host API_PORT, padrão 54430) e o Mailpit (54425).
# Imprime só status HTTP e códigos de erro (nunca tokens/senhas). Remove os usuários que criou.
# Uso: sg docker -c "scripts/api/smoke.sh"   (sandbox + api + mailpit de pé)
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
B="http://127.0.0.1:${API_PORT:-54430}/auth/v1"
M="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
EMAIL="smoke-$(date +%s%N)@example.fr"; PW="Sup3rSecret!smoke1"; NEW="NovaSenhaSmoke#2"
H=(-H 'apikey: smoke' -H 'X-Supabase-Api-Version: 2024-01-01' -H 'Content-Type: application/json')
code() { curl -s -o /tmp/smoke.body -w '%{http_code}' "$@"; }
jq_() { python3 -c "import json,sys; d=json.load(open('/tmp/smoke.body')); print(d$1)" 2>/dev/null; }
step() { printf '%-46s %s\n' "$1" "$2"; }
fail=0; chk() { [ "$2" = "$3" ] && step "$1" "OK ($2)" || { step "$1" "FALHA (esperado $3, veio $2)"; fail=1; }; }

chk "GET /health" "$(code "$B/health")" 200
chk "POST /signup (neutro, sem sessao)" "$(code "${H[@]}" -X POST "$B/signup" -d "{\"email\":\"$EMAIL\",\"password\":\"SenhaDescartada#1\",\"data\":{\"full_name\":\"Smoke\",\"type_code\":\"super_admin\"}}")" 200
step "  access_token ausente" "$(jq_ ".get('access_token','AUSENTE')")"
chk "login com a senha do signup (nao existe)" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"SenhaDescartada#1\"}")" 400; step "  error_code" "$(jq_ "['error_code']")"
sleep 3
CMID=$(curl -s "$M/search?query=to:$EMAIL" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
CLINK=$(curl -s "$M/message/$CMID" | python3 -c "import json,sys,re; t=json.load(sys.stdin)['Text']; m=re.search(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)',t); print(m.group(1)+' '+m.group(2)) if m else None")
chk "POST /redeem (confirmacao -> sessao LIMITADA)" "$(code "${H[@]}" -X POST "$B/redeem" -d "{\"token\":\"${CLINK% *}\",\"kind\":\"${CLINK#* }\"}")" 200
step "  password_setup_required" "$(jq_ "['password_setup_required']")"
LAT=$(jq_ "['access_token']")
chk "limitada: GET /user (permitido)" "$(code "${H[@]}" -H "Authorization: Bearer $LAT" "$B/user")" 200
chk "limitada: PostgREST (deve ser 401)" "$(code -H "Authorization: Bearer $LAT" "http://127.0.0.1:${PGRST_PORT:-54421}/Users_Client?select=id")" 401
chk "limitada: /functions/v1 (deve ser 401)" "$(code "${H[@]}" -H "Authorization: Bearer $LAT" -X POST "http://127.0.0.1:${API_PORT:-54430}/functions/v1/log-connection" -d '{}')" 401
sleep 1.2
chk "login ainda sem senha" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}")" 400
chk "POST /password/set (1a senha, sessao limitada)" "$(code "${H[@]}" -H "Authorization: Bearer $LAT" -X POST "$B/password/set" -d "{\"password\":\"$PW\"}")" 200
AT=$(jq_ "['access_token']"); RT=$(jq_ "['refresh_token']")
chk "POST /password/set (2a vez, mesma sessao)" "$(code "${H[@]}" -H "Authorization: Bearer $LAT" -X POST "$B/password/set" -d "{\"password\":\"Outra#Senha99\"}")" 403
chk "GET /user" "$(code "${H[@]}" -H "Authorization: Bearer $AT" "$B/user")" 200
sleep 2.2   # 2 falhas seguidas do par IP+conta => espera de 2 s
chk "POST /token?grant_type=password" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}")" 200
sleep 1.2
chk "POST /token senha errada" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"errada-errada\"}")" 400; step "  error_code" "$(jq_ "['error_code']")"
sleep 1.2
chk "POST /token?grant_type=refresh_token" "$(code "${H[@]}" -X POST "$B/token?grant_type=refresh_token" -d "{\"refresh_token\":\"$RT\"}")" 200
AT2=$(jq_ "['access_token']")
chk "POST /logout (scope=global)" "$(code "${H[@]}" -H "Authorization: Bearer $AT2" -X POST "$B/logout")" 204
chk "GET /user depois do logout" "$(code "${H[@]}" -H "Authorization: Bearer $AT2" "$B/user")" 403; step "  error_code" "$(jq_ "['error_code']")"
chk "POST /recover (conta existe)" "$(code "${H[@]}" -X POST "$B/recover" -d "{\"email\":\"$EMAIL\"}")" 200
chk "POST /recover (conta NAO existe)" "$(code "${H[@]}" -X POST "$B/recover" -d "{\"email\":\"fantasma-$(date +%s%N)@example.fr\"}")" 200
sleep 2
MID=$(curl -s "$M/search?query=to:$EMAIL+subject:mot+de+passe" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
[ -n "$MID" ] && step "e-mail de recovery no Mailpit" "OK" || { step "e-mail de recovery no Mailpit" "FALHA"; fail=1; }
LINK=$(curl -s "$M/message/$MID" | python3 -c "import json,sys,re; t=json.load(sys.stdin)['Text']; m=re.search(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)',t); print(m.group(1)+' '+m.group(2)) if m else None")
OTT=${LINK% *}; KIND=${LINK#* }
step "assunto do e-mail" "$(curl -s "$M/message/$MID" | python3 -c "import json,sys; print(json.load(sys.stdin)['Subject'])")"
chk "POST /redeem (1o uso)" "$(code "${H[@]}" -X POST "$B/redeem" -d "{\"token\":\"$OTT\",\"kind\":\"$KIND\"}")" 200
RAT=$(jq_ "['access_token']")
chk "POST /redeem (2o uso)" "$(code "${H[@]}" -X POST "$B/redeem" -d "{\"token\":\"$OTT\",\"kind\":\"$KIND\"}")" 400; step "  error_code" "$(jq_ "['error_code']")"
chk "POST /password/change (sessao recovery)" "$(code "${H[@]}" -H "Authorization: Bearer $RAT" -X POST "$B/password/change" -d "{\"new_password\":\"$NEW\"}")" 200
sleep 1.2
chk "login com a senha antiga" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}")" 400
sleep 2.2   # 2a falha seguida do par IP+conta => espera de 2 s
chk "login com a senha nova" "$(code "${H[@]}" -X POST "$B/token?grant_type=password" -d "{\"email\":\"$EMAIL\",\"password\":\"$NEW\"}")" 200
NAT=$(jq_ "['access_token']")
chk "JWT valido no PostgREST (/Users_Client)" "$(code -H "Authorization: Bearer $NAT" "http://127.0.0.1:${PGRST_PORT:-54421}/Users_Client?select=id")" 200
docker exec habitafrance_pg_db psql -U postgres -d postgres -X -q -c "delete from app_auth.users where email like 'smoke-%@example.fr'" >/dev/null
[ $fail = 0 ] && echo "SMOKE OK" || { echo "SMOKE COM FALHAS"; exit 1; }
