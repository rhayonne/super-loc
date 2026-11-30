#!/bin/bash
# T7 (HTTP) + T9/T18 (JWT) contra o PostgREST do sandbox com PGRST_DB_PRE_REQUEST ativo.
# Cria usuario/sessao REAIS (commit) e os remove no fim. Segredo lido do .env sem eco (nunca `set -x`).
cd "$(dirname "$0")/../../.."
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
SECRET=$(grep -E '^AUTH_JWT_SECRET=' .env | cut -d= -f2-); ANON=$(grep -E '^AUTH_ANON_KEY=' .env | cut -d= -f2-)
PORT=$(grep -E '^PGRST_PORT=' .env | cut -d= -f2-); URL=http://127.0.0.1:${PORT:-54421}
P="docker exec -i $C psql -U postgres -d postgres -X -q -At -v ON_ERROR_STOP=1"
EMAIL="zz.http.$$@habitafrance.test"; fail=0
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
mint() { # mint '<payload json>' [secret]  -> JWT HS256
  local h p s; h=$(printf '{"alg":"HS256","typ":"JWT"}' | b64); p=$(printf '%s' "$1" | b64)
  s=$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -hmac "${2:-$SECRET}" -binary | b64); printf '%s.%s.%s' "$h" "$p" "$s"; }
code() { curl -s -o /tmp/pg_http_body.$$ -w '%{http_code}' -H "apikey: $ANON" -H "Authorization: Bearer $1" "$URL/Users_Client?select=id,email"; }
expect() { # expect "<descricao>" <codigo-esperado> <codigo-obtido>
  if [ "$2" = "$3" ]; then echo "  ok   $1 ($3)"; else echo "  FAIL $1: esperado $2, obtido $3"; fail=1; fi; }
cleanup() { $P -c "delete from app_auth.users where email = '$EMAIL'" >/dev/null 2>&1; rm -f /tmp/pg_http_body.$$; }
trap cleanup EXIT
H="\$argon2id\$v=19\$m=19456,t=2,p=1\$c2FsdHNhbHRzYWx0\$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g"
read UID_ SID < <($P -c "set role app_api; select u, app_auth.session_create(u,'password',900,sha256(convert_to(u::text,'UTF8')),'curl',null) from (select app_auth.create_user('$EMAIL','$H','{}') u) x" | tr '|' ' ')
now=$(date +%s); exp=$((now+900))
TOK=$(mint "{\"sub\":\"$UID_\",\"role\":\"authenticated\",\"session_id\":\"$SID\",\"aud\":\"authenticated\",\"iat\":$now,\"exp\":$exp,\"email\":\"$EMAIL\"}")
echo "T7 pre_request (PostgREST, HTTP):"
expect "sessao valida -> 200" 200 "$(code "$TOK")"
grep -q "$EMAIL" /tmp/pg_http_body.$$ && echo "  ok   usuario ve a propria linha" || { echo "  FAIL nao viu a propria linha"; fail=1; }
$P -c "set role app_api; select app_auth.revoke_sessions('$UID_', '$SID', 'local', 'logout')" >/dev/null
expect "apos logout (revogada) -> 401 NA HORA" 401 "$(code "$TOK")"
SID2=$($P -c "set role app_api; select app_auth.session_create('$UID_','password',900,sha256('b'::bytea),null,null)")
TOK2=$(mint "{\"sub\":\"$UID_\",\"role\":\"authenticated\",\"session_id\":\"$SID2\",\"aud\":\"authenticated\",\"iat\":$now,\"exp\":$exp}")
expect "sessao nova -> 200" 200 "$(code "$TOK2")"
$P -c "set role app_api; select app_auth.user_ban('$UID_', now() + interval '1 day')" >/dev/null
expect "banido -> 401 NA HORA (access token ainda dentro do exp)" 401 "$(code "$TOK2")"
$P -c "set role app_api; select app_auth.user_ban('$UID_', null)" >/dev/null
SID3=$($P -c "set role app_api; select app_auth.session_create('$UID_','password',900,sha256('c'::bytea),null,null)")
TOK3=$(mint "{\"sub\":\"$UID_\",\"role\":\"authenticated\",\"session_id\":\"$SID3\",\"aud\":\"authenticated\",\"iat\":$now,\"exp\":$exp}")
expect "apos desbanir, sessao nova -> 200" 200 "$(code "$TOK3")"
SID4=$($P -c "set role app_api; select app_auth.session_create('$UID_','confirmation',1800,sha256('d'::bytea),null,null)")
TOK4=$(mint "{\"sub\":\"$UID_\",\"role\":\"authenticated\",\"session_id\":\"$SID4\",\"aud\":\"authenticated\",\"iat\":$now,\"exp\":$exp}")
expect "E4c: sessao LIMITADA (confirmation) NAO acessa a API de dados -> 401" 401 "$(code "$TOK4")"
echo "T8 apagado:"
$P -c "set role app_api; select app_auth.user_delete('$UID_')" >/dev/null
expect "usuario apagado -> 401 NA HORA" 401 "$(code "$TOK3")"
echo "T9/T18 JWT forjado ou fora do contrato (nenhum pode dar 200):"
NOSIG=$(printf '{"alg":"none","typ":"JWT"}' | b64).$(printf '{"sub":"%s","role":"service_role","exp":%s}' "$UID_" "$exp" | b64).
expect "alg=none role=service_role" 401 "$(code "$NOSIG")"
BAD=$(mint "{\"role\":\"service_role\",\"exp\":$exp}" "segredo-errado-so-para-este-teste")
expect "assinatura errada role=service_role" 401 "$(code "$BAD")"
EXPD=$(mint "{\"sub\":\"$UID_\",\"role\":\"authenticated\",\"session_id\":\"$SID3\",\"exp\":$((now-10))}")
expect "expirado" 401 "$(code "$EXPD")"
for role in postgres app_api app_auth_owner; do
  # assinatura CORRETA com role privilegiado: PostgREST nao pode virar esse papel (authenticator sem SET)
  c=$(code "$(mint "{\"role\":\"$role\",\"exp\":$exp}")"); [ "$c" != 200 ] && echo "  ok   role=$role assinado corretamente NAO da acesso ($c)" || { echo "  FAIL role=$role aceito (200)"; fail=1; }
done
expect "anon key -> 200 (rota publica Themes_Reference)" 200 "$(curl -s -o /dev/null -w '%{http_code}' -H "apikey: $ANON" -H "Authorization: Bearer $ANON" "$URL/Themes_Reference?select=code&limit=1")"
[ $fail = 0 ] && echo "pg_http_pre_request : OK" || { echo "pg_http_pre_request : FAIL"; exit 1; }
