#!/bin/bash
# Replay de backend/supabase/migrations/ no sandbox habitafrance-pg, em lotes, parando no 1º erro.
# Uso: scripts/pg/replay_migrations.sh <inicio> <fim> [rotulo]   (índices 1-based, inclusivos)
# Requer o contêiner habitafrance_pg_db (docker compose -f infra/docker-compose.pg.yml). Envolver em
#   sg docker -c "…"  se o grupo docker não estiver ativo na sessão.
# NUNCA aponta para supabase_db_*: o contêiner é fixo abaixo.
set -uo pipefail
cd "$(dirname "$0")/../.."
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac; OUT=$(mktemp); trap "rm -f $OUT" EXIT
FROM=${1:?inicio}; TO=${2:?fim}; LABEL=${3:-lote-$FROM-$TO}
mapfile -t FILES < <(ls backend/supabase/migrations/*.sql | sort)
psqlc() { docker exec -i "$C" psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
for ((i=FROM; i<=TO && i<=${#FILES[@]}; i++)); do
  f=${FILES[$((i-1))]}; b=$(basename "$f" .sql); ver=${b%%_*}; name=${b#*_}
  # Depois do `post` (auth.users virou VIEW), uma migration NOVA que referencie auth.users (FK/trigger/ALTER) quebraria no meio do replay.
  if grep -qE 'auth\.users' "$f" && [ "$(psqlc -tA -c "select to_regclass('bootstrap_meta.applied_post') is not null and exists (select 1 from bootstrap_meta.applied_post)" 2>/dev/null)" = t ] \
     && [ "$(psqlc -tA -c "select 1 from bootstrap_meta.applied_migrations where version='$ver'")" != 1 ]; then
    echo "RECUSADA [$i] $b: cita auth.users e o schema auth.users ja foi movido para app_auth (view de compatibilidade so le/insere). Decisao de politica de migrations pendente (MIGRATION_POSTGRES.md § 15.3)."; exit 3
  fi
  done_=$(psqlc -tA -c "select 1 from bootstrap_meta.applied_migrations where version='$ver'")
  [ "$done_" = 1 ] && { echo "skip   [$i] $b"; continue; }
  if psqlc -1 < "$f" > "$OUT" 2>&1; then
    psqlc -c "insert into bootstrap_meta.applied_migrations(version,name,batch) values ('$ver','$name','$LABEL')"
    echo "ok     [$i] $b"
  else
    echo "ERRO   [$i] $b"; grep -v '^$' "$OUT" | head -12; exit 1
  fi
done
psqlc -c "notify pgrst, 'reload schema'" >/dev/null
