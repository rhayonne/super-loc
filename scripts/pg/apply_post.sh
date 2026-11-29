#!/bin/bash
# Aplica infra/docker/pg/post/*.sql (idempotentes) no SANDBOX, depois do replay das migrations.
# Contêiner fixo (nunca supabase_*). Registra em bootstrap_meta.applied_post.
cd "$(dirname "$0")/../.."
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
docker exec -i $C psql -U postgres -d postgres -X -q -c "create table if not exists bootstrap_meta.applied_post(name text primary key, md5 text, applied_at timestamptz default now())"
for f in infra/docker/pg/post/*.sql; do
  b=$(basename $f); h=$(md5sum < $f | cut -d' ' -f1)
  if docker exec -i $C psql -U postgres -d postgres -X -q -1 -v ON_ERROR_STOP=1 < $f; then
    docker exec -i $C psql -U postgres -d postgres -X -q -c "insert into bootstrap_meta.applied_post(name,md5) values ('$b','$h') on conflict (name) do update set md5=excluded.md5, applied_at=now()"
    echo "post ok  $b"
  else echo "post ERRO $b"; exit 1; fi
done
docker exec -i $C psql -U postgres -d postgres -X -q -c "notify pgrst, 'reload schema'"
