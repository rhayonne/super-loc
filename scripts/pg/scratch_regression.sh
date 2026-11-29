#!/bin/bash
# Cópia DESCARTÁVEL do ambiente B com os DADOS do dump (QA) para rodar os 15 testes SQL de backend/supabase/tests/ e os
# testes pg_*. Contêiner `habitafrance_pg_scratch` (--rm, volume anônimo, sem porta publicada) — NUNCA toca o
# sandbox principal nem supabase_*. Equivale a uma E5 em miniatura (mapeamento auth.users -> app_auth.users).
# Uso: sg docker -c "scripts/pg/scratch_regression.sh [--ajusta-dados]"   (--ajusta-dados: os 3 ajustes conhecidos)
set -uo pipefail
cd "$(dirname "$0")/../.."
DUMP=${DUMP:-$HOME/backups/habitafrance/db-20261129-2046.dump}; [ -r "$DUMP" ] || { echo "dump ausente: $DUMP"; exit 2; }
C=habitafrance_pg_scratch
docker rm -f $C >/dev/null 2>&1
trap 'docker rm -f $C >/dev/null 2>&1' EXIT
docker run -d --rm --name $C --env-file .env -e POSTGRES_USER=postgres -e POSTGRES_DB=postgres \
  -v "$PWD/infra/docker/pg/initdb:/docker-entrypoint-initdb.d:ro" -v "$PWD/infra/docker/pg/bootstrap:/bootstrap:ro" -v "$PWD/infra/docker/pg/post:/post:ro" \
  -v "$PWD/infra/docker/pg/ext/pg_cron.control:/usr/share/postgresql/17/extension/pg_cron.control:ro" \
  -v "$PWD/infra/docker/pg/ext/pg_cron--1.0.sql:/usr/share/postgresql/17/extension/pg_cron--1.0.sql:ro" \
  -v "$DUMP:/dump/db.dump:ro" postgres:17.12-bookworm postgres -c shared_buffers=128MB -c max_connections=60 >/dev/null
for i in $(seq 1 60); do docker exec $C pg_isready -U postgres -d postgres >/dev/null 2>&1 && sleep 3 && docker exec $C pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
export PG_CONTAINER=$C
psq() { docker exec -i $C psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
n=$(ls backend/supabase/migrations/*.sql | wc -l)
scripts/pg/replay_migrations.sh 1 "$n" scratch | tail -1
scripts/pg/apply_post.sh | grep -E 'post' 
# --- dados: auth.users do dump -> app_auth.users (mesmos UUIDs; whitelist de metadata; bcrypt copiado) ---
docker exec $C psql -U postgres -X -q -c "create database old" 
docker exec $C psql -U postgres -d old -X -q -c "create schema auth"
docker exec $C pg_restore -U postgres -d old --no-owner --no-privileges -n auth -t users /dump/db.dump >/dev/null 2>&1
docker exec $C psql -U postgres -d old -X -At -c "select count(*) from auth.users" | sed 's/^/auth.users no dump: /'
docker exec $C psql -U postgres -d old -X -q -c "\copy (select id, lower(email), encrypted_password, email_confirmed_at, last_sign_in_at, created_at, updated_at, banned_until,
   coalesce((raw_user_meta_data->>'needs_completion')::boolean,false),
   (select coalesce(jsonb_object_agg(k, v), '{}') from jsonb_each(raw_user_meta_data) e(k, v) where k in ('full_name','phone','date_of_birth','age','type_code')),
   (select coalesce(jsonb_object_agg(k, v), '{}') from jsonb_each(raw_user_meta_data) e(k, v) where k in ('full_name','invited_by_name','invited_by_role'))
   from auth.users) to '/tmp/users.csv' csv"
docker exec $C psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 -c "set session_replication_role = replica" \
  -c "\copy app_auth.users (id, email, password_hash, email_confirmed_at, last_sign_in_at, created_at, updated_at, banned_until, needs_completion, raw_user_meta_data, display_meta) from '/tmp/users.csv' csv"
# --- dados de public: esvazia o que as migrations semearam e restaura do dump ---
psq -c "do \$\$ declare t text; begin for t in select format('%I.%I', schemaname, tablename) from pg_tables where schemaname='public' and tablename <> 'Contrat_Archives' loop execute 'truncate '||t||' restart identity cascade'; end loop; end \$\$"
docker exec $C pg_restore -U postgres -d postgres --data-only -n public --disable-triggers --no-owner --no-privileges /dump/db.dump 2>&1 | grep -v '^$' | head -5
psq -tA -c "select 'triggers desabilitados apos restore: ' || count(*) from pg_trigger where tgenabled='D' and not tgisinternal"
psq -tA -c "select 'users_client='||(select count(*) from public.\"Users_Client\")||' app_auth.users='||(select count(*) from app_auth.users)||' orfaos='||(select count(*) from public.\"Users_Client\" u where not exists (select 1 from app_auth.users a where a.id=u.id))"
psq -c "notify pgrst, 'reload schema'" >/dev/null
if [ "${1:-}" = "--ajusta-dados" ]; then
  psq -c "truncate public.\"Candidature_Documents\"; delete from public.\"Documents_Locataire\"; update public.etat_de_lieux set actif=false where id=86"
fi
scripts/pg/check.sh
echo "=== 15 testes de backend/supabase/tests/*.sql ==="
scripts/pg/run_tests.sh
echo "=== testes pg_* (E2) sobre dados reais ==="
scripts/pg/run_pg_tests.sh scripts/pg/tests/pg_t*.sql
