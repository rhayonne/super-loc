#!/usr/bin/env bash
# Medição do tempo real (E9a): RAM do `api` (e do gateway) com N conexões SSE abertas PELO GATEWAY + latência
# evento -> cliente (do INSERT no Postgres até o quadro chegar ao cliente). Nunca imprime token/segredo.
#   scripts/api/measure_realtime.sh                 -> estágios 0, 100 e 500 conexões (100 usuários x 5)
#   STAGES=0,100,300 USERS=60 EVENTS=200 scripts/api/measure_realtime.sh
# Pré-requisito: api + gateway + mailpit de pé e os limites do .env/compose (REALTIME_MAX_PER_USER >= 5, REALTIME_MAX_TOTAL >= 500).
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -f .env ] || { echo ".env ausente"; exit 2; }
set -a; . ./.env; set +a
export GATEWAY_URL="${GATEWAY_URL:-http://127.0.0.1:${GATEWAY_PORT:-54431}}"
for c in habitafrance_pg_db habitafrance_pg_api habitafrance_pg_gateway; do
  [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ] || { echo "contêiner $c não está de pé"; exit 2; }
done
echo "mem_limit do api: $(docker inspect -f '{{.HostConfig.Memory}}' habitafrance_pg_api | awk '{printf "%d MiB", $1/1048576}')  |  JAVA_OPTS: $(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' habitafrance_pg_api | grep '^JAVA_OPTS=' | cut -d= -f2-)"
echo "limites: $(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' habitafrance_pg_api | grep -E '^REALTIME_(MAX|QUEUE|HEART)' | tr '\n' ' ')"
exec python3 -I scripts/api/realtime_harness.py measure --stages "${STAGES:-0,100,500}" --users "${USERS:-100}" --events "${EVENTS:-120}"
