#!/usr/bin/env bash
# Smoke REAL do tempo real (E9a): gateway -> api -> Postgres (gatilhos + LISTEN). Cria 3 atores descartáveis, provoca
# Messages/Notifications/Demandes_Contact no sandbox e confere QUEM recebe — e quem NÃO. Nunca imprime token/segredo/UUID.
#   sg docker -c "docker compose -p habitafrance-pg --env-file .env -f infra/docker-compose.pg.yml --profile mail --profile gateway up -d mailpit api gateway"
#   sg docker -c "scripts/api/smoke_realtime.sh"                  # fluxo normal
#   sg docker -c "RESTART_PG=1 scripts/api/smoke_realtime.sh"     # + queda REAL do Postgres (docker restart do sandbox)
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -f .env ] || { echo ".env ausente"; exit 2; }
set -a; . ./.env; set +a
export GATEWAY_URL="${GATEWAY_URL:-http://127.0.0.1:${GATEWAY_PORT:-54431}}"
for c in habitafrance_pg_db habitafrance_pg_api habitafrance_pg_gateway; do
  [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ] || { echo "contêiner $c não está de pé"; exit 2; }
done
exec python3 -I scripts/api/realtime_harness.py smoke ${RESTART_PG:+--restart-pg}
