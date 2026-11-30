#!/bin/bash
# RECRIA do zero o sandbox `habitafrance-pg` (projeto compose proprio): down -v, up db, 150 migrations, seed,
# infra/docker/pg/post/*.sql, up rest, contagens. Valida o bootstrap a partir do compose (initdb roda 1x em volume vazio).
# DESTRUTIVO apenas para o volume habitafrance_pg_data. Recusa qualquer outro projeto/contêiner (nunca supabase_*).
set -euo pipefail
cd "$(dirname "$0")/.."/..
[ "${CONFIRMA_RECRIAR_SANDBOX:-}" = "sim" ] || { echo "defina CONFIRMA_RECRIAR_SANDBOX=sim (apaga o volume habitafrance_pg_data)"; exit 2; }
DC="docker compose -p habitafrance-pg --env-file .env -f infra/docker-compose.pg.yml"
$DC down -v --remove-orphans
$DC up -d db
for i in $(seq 1 40); do [ "$(docker inspect -f '{{.State.Health.Status}}' habitafrance_pg_db)" = healthy ] && break; sleep 2; done
n=$(ls backend/supabase/migrations/*.sql | wc -l)
scripts/pg/replay_migrations.sh 1 "$n" rebuild | tail -2
docker exec -i habitafrance_pg_db psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 < backend/supabase/seed.sql
scripts/pg/apply_post.sh
$DC up -d rest
scripts/pg/check.sh
# E8a: o `down --remove-orphans` acima remove o CONTÊINER do Garage (perfil `storage`), mas NÃO o volume (external).
echo "Garage: se estava de pé, suba de novo com: scripts/pg/garage_up.sh (idempotente; os arquivos continuam no volume)"
