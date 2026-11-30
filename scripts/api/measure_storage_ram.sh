#!/usr/bin/env bash
# E8a — RAM do `api` e do Garage sob carga de ARQUIVOS: 1 PDF de ~9,5 MiB no cofre, depois 8 clientes × 6 downloads em
# fluxo (o api repassa os bytes do Garage; nunca os carrega inteiros) e 8 clientes × 20 pedidos de URL de upload.
#   sg docker -c "scripts/api/measure_storage_ram.sh"   (mesmos pré-requisitos do smoke_storage.sh)
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
GW="http://127.0.0.1:${GATEWAY_PORT:-54431}"; M="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
EMAIL="ram-st-$(date +%s%N)@example.fr"; PW="Sup3rSecret!ramSt1"
T=$(mktemp -d); chmod 700 "$T"; trap 'rm -rf "$T"' EXIT
H=(-H 'apikey: x' -H 'Content-Type: application/json')
code() { curl -s -o "$T/body" -w '%{http_code}' "$@"; }
jq_() { python3 -c "import json,sys; d=json.load(open('$T/body')); print(d$1)" 2>/dev/null; }
mem() { docker stats --no-stream --format '{{.MemUsage}}' "$1" | cut -d/ -f1; }
code "${H[@]}" -X POST "$GW/auth/v1/signup" -d "{\"email\":\"$EMAIL\",\"data\":{\"full_name\":\"Ram\",\"type_code\":\"locataire\"}}" >/dev/null; sleep 3
MID=$(curl -s "$M/search?query=to:$EMAIL" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
LINK=$(curl -s "$M/message/$MID" | python3 -c "import json,sys,re; t=json.load(sys.stdin)['Text']; m=re.search(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)',t); print(m.group(1)+' '+m.group(2))")
code "${H[@]}" -X POST "$GW/auth/v1/redeem" -d "{\"token\":\"${LINK% *}\",\"kind\":\"${LINK#* }\"}" >/dev/null; LAT=$(jq_ "['access_token']")
code "${H[@]}" -H "Authorization: Bearer $LAT" -X POST "$GW/auth/v1/password/set" -d "{\"password\":\"$PW\"}" >/dev/null
TOK=$(jq_ "['access_token']"); UID_=$(jq_ "['user']['id']"); A=(-H "Authorization: Bearer $TOK")
python3 -c "open('$T/big.pdf','wb').write(b'%PDF-1.7\n'+b'0'*(10_000_000-9))"; SZ=$(stat -c %s "$T/big.pdf")
echo "ocioso:        api $(mem habitafrance_pg_api) | garage $(mem habitafrance_pg_garage)"
code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d "{\"folder\":\"coffre\",\"content_type\":\"application/pdf\",\"size\":$SZ}" >/dev/null
URL=$(jq_ "['url']"); TICKET=$(jq_ "['ticket']"); P=$(jq_ "['path']")
curl -s -o /dev/null -X PUT -H 'Content-Type: application/pdf' -H 'Cache-Control: no-store' --data-binary @"$T/big.pdf" "$URL"
echo "commit 10 MB:  HTTP $(code "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/commit" -d "{\"ticket\":\"$TICKET\"}")  api $(mem habitafrance_pg_api) | garage $(mem habitafrance_pg_garage)"
start=$(date +%s.%N)
for c in $(seq 1 8); do ( for i in $(seq 1 6); do curl -s -o /dev/null "${A[@]}" "$GW/storage/v1/object/documents/$P"; done ) & done
sleep 2; echo "durante 48 downloads de 10 MB: api $(mem habitafrance_pg_api) | garage $(mem habitafrance_pg_garage)"
wait; echo "downloads: 480 MB servidos em $(python3 -c "print(round($(date +%s.%N)-$start,1))") s"
for c in $(seq 1 8); do ( for i in $(seq 1 20); do curl -s -o /dev/null "${H[@]}" "${A[@]}" -X POST "$GW/storage/v1/object/upload-url" -d '{"folder":"chambres","content_type":"image/png","size":1000}'; done ) & done; wait
echo "depois de 160 pedidos de upload-url: api $(mem habitafrance_pg_api) | garage $(mem habitafrance_pg_garage)"
echo "pico do cgroup do api: $(( $(docker exec habitafrance_pg_api cat /sys/fs/cgroup/memory.peak) / 1048576 )) MiB (limite 256)"
docker exec habitafrance_pg_api sh -c 'grep VmHWM /proc/1/status'
code "${H[@]}" "${A[@]}" -X DELETE "$GW/storage/v1/object/documents" -d "{\"prefixes\":[\"$P\"]}" >/dev/null
docker exec -i habitafrance_pg_db psql -U postgres -d postgres -X -q -c "select app_auth.user_delete('$UID_')" >/dev/null
