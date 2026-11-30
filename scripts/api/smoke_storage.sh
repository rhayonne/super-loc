#!/usr/bin/env bash
# E8a — smoke REAL dos arquivos: gateway (54431) -> api -> Garage (via endpoint S3 público 54433). Só curl.
#   sg docker -c "scripts/api/smoke_storage.sh"   (db + rest + api + gateway + mailpit + garage de pé; sandbox pode ter dados)
# Cria 1 usuário descartável (cadastro neutro -> link no Mailpit -> 1ª senha), 1 imóvel e 1 EDL; apaga tudo no fim.
# Imprime só status/códigos/tamanhos (nunca token, senha, chave ou URL assinada).
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
GW="http://127.0.0.1:${GATEWAY_PORT:-54431}"
S3P="${S3_PUBLIC_ENDPOINT:-http://127.0.0.1:54433}"
M="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
EMAIL="smoke-st-$(date +%s%N)@example.fr"; PW="Sup3rSecret!smokeSt1"
T=$(mktemp -d); chmod 700 "$T"; trap 'rm -rf "$T"' EXIT
H=(-H 'apikey: smoke' -H 'Content-Type: application/json')
fail=0; step() { printf '%-58s %s\n' "$1" "$2"; }
chk() { [ "$2" = "$3" ] && step "$1" "OK ($2)" || { step "$1" "FALHA (esperado $3, veio $2)"; fail=1; }; }
code() { curl -s -o "$T/body" -w '%{http_code}' "$@"; }
jq_() { python3 -c "import json,sys; d=json.load(open('$T/body')); print(d$1)" 2>/dev/null; }
psq() { docker exec -i habitafrance_pg_db psql -U postgres -d postgres -X -q -tA "$@"; }

# --- usuário descartável (cadastro neutro -> confirmação -> 1ª senha) ---
code "${H[@]}" -X POST "$GW/auth/v1/signup" -d "{\"email\":\"$EMAIL\",\"data\":{\"full_name\":\"Smoke Storage\",\"type_code\":\"proprietaire\"}}" >/dev/null
sleep 3
MID=$(curl -s "$M/search?query=to:$EMAIL" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
LINK=$(curl -s "$M/message/$MID" | python3 -c "import json,sys,re; t=json.load(sys.stdin)['Text']; m=re.search(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)',t); print(m.group(1)+' '+m.group(2)) if m else None")
code "${H[@]}" -X POST "$GW/auth/v1/redeem" -d "{\"token\":\"${LINK% *}\",\"kind\":\"${LINK#* }\"}" >/dev/null; LAT=$(jq_ "['access_token']")
chk "usuário de teste (password/set)" "$(code "${H[@]}" -H "Authorization: Bearer $LAT" -X POST "$GW/auth/v1/password/set" -d "{\"password\":\"$PW\"}")" 200
TOK=$(jq_ "['access_token']"); UID_=$(jq_ "['user']['id']"); A=(-H "Authorization: Bearer $TOK")

# --- arquivos de teste ---
python3 - "$T" <<'PY'
import sys,struct,zlib
t=sys.argv[1]
def png(w,h):
    raw=b''.join(b'\x00'+bytes([(x*7+y*3)%256 for x in range(w)]) for y in range(h))
    def ch(k,d): c=struct.pack('>I',len(d))+k+d; return c+struct.pack('>I',zlib.crc32(k+d)&0xffffffff)
    return b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,0,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b'')
open(t+'/foto.png','wb').write(png(120,90)); open(t+'/sig.png','wb').write(png(40,20))
open(t+'/fake.png','wb').write(b'<html><script>alert(1)</script></html>')
PY
SZ=$(stat -c %s "$T/foto.png")

# ===== 1. FOTO PÚBLICA: upload-url -> PUT direto (endpoint S3 público) -> commit -> leitura anônima pelo gateway =====
chk "foto: POST upload-url" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d "{\"folder\":\"chambres\",\"content_type\":\"image/png\",\"size\":$SZ}")" 200
URL=$(jq_ "['url']"); TICKET=$(jq_ "['ticket']"); FP=$(jq_ "['path']")
case "$URL" in "$S3P"/incoming/*) step "  URL assinada aponta ao endpoint público (staging)" "OK";; *) step "  URL assinada aponta ao endpoint público" "FALHA"; fail=1;; esac
chk "foto: PUT direto ao S3 público (cabeçalhos assinados)" "$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: image/png' -H 'Cache-Control: no-store' --data-binary @"$T/foto.png" "$URL")" 200
chk "foto: leitura anônima ANTES do commit (nome final)" "$(code "$GW/storage/v1/object/public/photos/$FP")" 404
chk "foto: POST commit" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/commit" -d "{\"ticket\":\"$TICKET\"}")" 200
PUBP=$(jq_ "['public_path']")
chk "foto: GET público (sem token) pelo gateway" "$(curl -s -D "$T/h" -o "$T/dl" -w '%{http_code}' "$GW$PUBP")" 200
cmp -s "$T/foto.png" "$T/dl" && step "  bytes idênticos aos enviados" "OK" || { step "  bytes idênticos" "FALHA"; fail=1; }
step "  Cache-Control" "$(grep -i '^cache-control' "$T/h" | tr -d '\r')"
step "  Content-Type" "$(grep -i '^content-type' "$T/h" | tr -d '\r')"
n=$(grep -ic '^access-control-allow-origin' "$T/h"); [ "$n" = 1 ] && step "  Access-Control-Allow-Origin (1 só, sem duplicar)" "OK" || { step "  ACAO duplicado/ausente" "FALHA ($n)"; fail=1; }
chk "foto: HEAD público" "$(curl -s -I -o /dev/null -w '%{http_code}' "$GW$PUBP")" 200
chk "foto: POST no caminho público (só GET/HEAD)" "$(code -X POST "$GW$PUBP")" 403
c=$(code --path-as-is "$GW/storage/v1/object/public/photos/../documents/x"); case "$c" in 4??) step "foto: caminho com .. não escapa do bucket" "OK ($c)";; *) step "foto: caminho com .." "FALHA ($c)"; fail=1;; esac
chk "foto: bucket documents NUNCA é público" "$(code "$GW/storage/v1/object/public/documents/signatures/$UID_/x.png")" 401

# ===== 2. CONTEÚDO DISFARÇADO: html com Content-Type image/png =====
SZF=$(stat -c %s "$T/fake.png")
code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d "{\"folder\":\"chambres\",\"content_type\":\"image/png\",\"size\":$SZF}" >/dev/null
U2=$(jq_ "['url']"); T2=$(jq_ "['ticket']"); P2=$(jq_ "['path']")
chk "html: PUT (o S3 só confere a assinatura)" "$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: image/png' -H 'Cache-Control: no-store' --data-binary @"$T/fake.png" "$U2")" 200
chk "html: commit RECUSADO (assinatura binária)" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/commit" -d "{\"ticket\":\"$T2\"}")" 422
chk "html: nunca vira público" "$(code "$GW/storage/v1/object/public/photos/$P2")" 404
chk "PUT com corpo maior que o assinado" "$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: image/png' -H 'Cache-Control: no-store' --data-binary @"$T/foto.png" "$U2")" 403

# ===== 3. ASSINATURA: sem cache, só o dono, sem URL reutilizável =====
SZS=$(stat -c %s "$T/sig.png")
code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d "{\"folder\":\"signatures\",\"content_type\":\"image/png\",\"size\":$SZS}" >/dev/null
U3=$(jq_ "['url']"); T3=$(jq_ "['ticket']"); SP=$(jq_ "['path']")
curl -s -o /dev/null -X PUT -H 'Content-Type: image/png' -H 'Cache-Control: no-store' --data-binary @"$T/sig.png" "$U3"
chk "assinatura: commit" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/commit" -d "{\"ticket\":\"$T3\"}")" 200
chk "assinatura: GET com token" "$(curl -s -D "$T/h" -o "$T/dl" -w '%{http_code}' "${A[@]}" "$GW/storage/v1/object/documents/$SP")" 200
step "  Cache-Control da resposta" "$(grep -i '^cache-control' "$T/h" | tr -d '\r')"
cmp -s "$T/sig.png" "$T/dl" && step "  bytes idênticos" "OK" || { step "  bytes idênticos" "FALHA"; fail=1; }
chk "assinatura: GET sem token" "$(code "$GW/storage/v1/object/documents/$SP")" 401
chk "assinatura: URL assinada reutilizável recusada" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/sign/documents/$SP" -d '{"expires_in":60}')" 400

# ===== 4. EDL: URL assinada curta (download direto do Garage) e expiração =====
IMM=$(psq -c "insert into public.\"Immeubles\" (owner_id, type_id, name, address) values ('$UID_', 1, 'Smoke', '1 rue X') returning id")
EDL=$(psq -c "insert into public.etat_de_lieux (proprietaire_id, immeuble_id, type_bail, type_edl, date_etat_lieux, situation, partie) values ('$UID_', $IMM, 'individuel', 'entree', date '2026-12-01', 'en_cours', 'privative') returning id")
code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d "{\"folder\":\"etat_de_lieux/$EDL/murs\",\"content_type\":\"image/png\",\"size\":$SZ}" >/dev/null
U4=$(jq_ "['url']"); T4=$(jq_ "['ticket']"); EP=$(jq_ "['path']")
curl -s -o /dev/null -X PUT -H 'Content-Type: image/png' -H 'Cache-Control: no-store' --data-binary @"$T/foto.png" "$U4"
chk "edl: commit" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/commit" -d "{\"ticket\":\"$T4\"}")" 200
chk "edl: POST sign (60 s)" "$(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/sign/documents/$EP" -d '{"expires_in":60}')" 200
SURL=$(jq_ "['signed_url']"); step "  expires_in" "$(jq_ "['expires_in']")"
chk "edl: GET na URL assinada (sem token, direto no S3)" "$(curl -s -o "$T/dl" -w '%{http_code}' "$SURL")" 200
cmp -s "$T/foto.png" "$T/dl" && step "  bytes idênticos" "OK" || { step "  bytes idênticos" "FALHA"; fail=1; }
chk "edl: URL assinada com o caminho adulterado" "$(curl -s -o /dev/null -w '%{http_code}' "${SURL/$UID_/00000000-0000-0000-0000-000000000000}")" 403
chk "edl: preflight CORS do navegador no PUT (origem do app)" "$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS -H 'Origin: http://localhost:44785' -H 'Access-Control-Request-Method: PUT' -H 'Access-Control-Request-Headers: content-type,cache-control' "$U4")" 200
chk "edl: preflight de origem alheia" "$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS -H 'Origin: http://evil.example' -H 'Access-Control-Request-Method: PUT' "$U4")" 403
step "aguardando a expiração da URL assinada (62 s)" ""; sleep 62
chk "edl: GET na URL assinada EXPIRADA" "$(curl -s -o /dev/null -w '%{http_code}' "$SURL")" 400

# ===== 5. REMOÇÃO =====
chk "remoção: foto + assinatura + arquivo de EDL" "$(code "${H[@]}" "${A[@]}" -X DELETE "$GW/storage/v1/object/photos" -d "{\"prefixes\":[\"$FP\"]}")" 200
chk "  foto some do caminho público" "$(code "$GW$PUBP")" 404
chk "remoção documents" "$(code "${H[@]}" "${A[@]}" -X DELETE "$GW/storage/v1/object/documents" -d "{\"prefixes\":[\"$SP\",\"$EP\"]}")" 200
chk "  assinatura removida (404 para o dono)" "$(code "${A[@]}" "$GW/storage/v1/object/documents/$SP")" 404

# --- limpeza ---
psq -c "delete from public.etat_de_lieux where id=$EDL; delete from public.\"Immeubles\" where id=$IMM; delete from public.\"Notifications\" where recipient_id='$UID_' or proprietaire_id='$UID_'; update public.\"Users_Client\" set invited_by_proprietaire_id=null where id='$UID_'; select app_auth.user_delete('$UID_')" >/dev/null
[ $fail = 0 ] && echo "SMOKE ARQUIVOS OK" || { echo "SMOKE ARQUIVOS COM FALHAS"; exit 1; }
