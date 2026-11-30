#!/bin/bash
# E8a — sobe o Garage (S3) do ambiente B e faz o bootstrap idempotente.
#   sg docker -c "scripts/pg/garage_up.sh"
# 1. cria o volume `habitafrance_garage_data` se faltar (external: o `down -v` do rebuild do sandbox NÃO o apaga);
# 2. `compose --profile storage up -d garage`; 3. espera o RPC responder; 4. scripts/pg/garage_bootstrap.sh.
# Nunca toca em contêineres/volumes supabase_*.
set -euo pipefail
cd "$(dirname "$0")/../.."
DC="docker compose -p habitafrance-pg --env-file .env -f infra/docker-compose.pg.yml --profile storage"
docker volume inspect habitafrance_garage_data >/dev/null 2>&1 || docker volume create habitafrance_garage_data >/dev/null
$DC up -d garage
for _ in $(seq 1 30); do
  docker exec habitafrance_pg_garage /garage status >/dev/null 2>&1 && break
  sleep 1
done
exec scripts/pg/garage_bootstrap.sh
