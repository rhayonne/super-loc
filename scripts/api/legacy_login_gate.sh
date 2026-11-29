#!/usr/bin/env bash
# GATE do hash bcrypt legado: prova que o backend Java faz LOGIN real com os hashes $2a$10$ do dump do GoTrue.
# Cria um Postgres DESCARTÁVEL (habitafrance_pg_scratch, na rede do sandbox, sem porta no host) com as migrations +
# app_auth + os usuários do dump, roda LegacyBcryptLoginIT contra ele e destrói tudo. NÃO toca o sandbox principal
# nem supabase_*. Senhas: QA_PASSWORD_* do .env, passadas por ARQUIVO temporário (chmod 600, apagado); nunca impressas.
# Uso: sg docker -c "scripts/api/legacy_login_gate.sh"
set -uo pipefail
cd "$(dirname "$0")/../.."
DUMP=${DUMP:-$HOME/backups/habitafrance/db-20261129-2046.dump}; [ -r "$DUMP" ] || { echo "dump ausente: $DUMP"; exit 2; }
C=habitafrance_pg_scratch
NET=habitafrance-pg_default
set -a; . ./.env; set +a
TMP=$(mktemp -d); chmod 700 "$TMP"   # só o seu usuário lê (o contêiner roda com o MESMO uid)
cleanup() { docker rm -f $C >/dev/null 2>&1; rm -rf "$TMP"; }
trap cleanup EXIT
docker rm -f $C >/dev/null 2>&1
docker run -d --rm --name $C --network $NET --env-file .env -e POSTGRES_USER=postgres -e POSTGRES_DB=postgres \
  -v "$PWD/infra/docker/pg/initdb:/docker-entrypoint-initdb.d:ro" -v "$PWD/infra/docker/pg/bootstrap:/bootstrap:ro" -v "$PWD/infra/docker/pg/post:/post:ro" \
  -v "$PWD/infra/docker/pg/ext/pg_cron.control:/usr/share/postgresql/17/extension/pg_cron.control:ro" \
  -v "$PWD/infra/docker/pg/ext/pg_cron--1.0.sql:/usr/share/postgresql/17/extension/pg_cron--1.0.sql:ro" \
  -v "$DUMP:/dump/db.dump:ro" postgres:17.12-bookworm postgres -c shared_buffers=128MB -c max_connections=60 >/dev/null
for i in $(seq 1 60); do docker exec $C pg_isready -U postgres -d postgres >/dev/null 2>&1 && sleep 3 && docker exec $C pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
export PG_CONTAINER=$C
n=$(ls backend/supabase/migrations/*.sql | wc -l)
scripts/pg/replay_migrations.sh 1 "$n" scratch | tail -1
scripts/pg/apply_post.sh | grep -E 'post'
docker exec $C psql -U postgres -X -q -c "create database old"
docker exec $C psql -U postgres -d old -X -q -c "create schema auth"
docker exec $C pg_restore -U postgres -d old --no-owner --no-privileges -n auth -t users /dump/db.dump >/dev/null 2>&1
docker exec $C psql -U postgres -d old -X -q -c "\copy (select id, lower(email), encrypted_password, email_confirmed_at, last_sign_in_at, created_at, updated_at, banned_until, coalesce((raw_user_meta_data->>'needs_completion')::boolean,false), '{}'::jsonb, '{}'::jsonb from auth.users where banned_until is null) to '/tmp/users.csv' csv"
docker exec $C psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 -c "set session_replication_role = replica" \
  -c "\copy app_auth.users (id, email, password_hash, email_confirmed_at, last_sign_in_at, created_at, updated_at, banned_until, needs_completion, raw_user_meta_data, display_meta) from '/tmp/users.csv' csv"
docker exec $C psql -U postgres -d postgres -X -At -c "select 'contas no scratch: '||count(*)||' (bcrypt: '||count(*) filter (where password_hash like '\$2a\$10\$%')||')' from app_auth.users"
# arquivo email<TAB>senha (as 4 contas QA) — nunca impresso
printf '%s\t%s\n' "qa-admin@habitafrance.local" "$QA_PASSWORD_ADMIN" "camille.dubois.qa@habitafrance.local" "$QA_PASSWORD_PROPRIETAIRE" \
  "lucas.martin.qa@habitafrance.local" "$QA_PASSWORD_LOCATAIRE_1" "sofia.bernard.qa@habitafrance.local" "$QA_PASSWORD_LOCATAIRE_2" > "$TMP/legacy.tsv"
chmod 600 "$TMP/legacy.tsv"   # o contêiner do Maven roda com --user $(id -u):$(id -g): 600/700 bastam
rm -f backend/api/target/medicoes.txt
docker run --rm --network $NET --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$PWD/backend/api:/workspace" -v habitafrance_m2:/m2 -v "$TMP:/legacy:ro" -w /workspace \
  -e DB_URL="jdbc:postgresql://$C:5432/postgres" -e DB_USER=app_api -e DB_PASSWORD="$APP_API_PASSWORD" -e AUTH_JWT_SECRET -e SMTP_HOST=mailpit \
  -e LEGACY_LOGIN_FILE=/legacy/legacy.tsv -e PGRST_URL=http://rest:3000 \
  --entrypoint mvn maven:3.9.11-eclipse-temurin-25@sha256:407c4423cec0cf2981055bc2c6c0dc211d9605b6669279b95997f2d1c7e91e2c \
  -B -q -Dmaven.repo.local=/m2/repository verify -Dtest=NONE -Dit.test=LegacyBcryptLoginIT -Djacoco.skip=true -Dsurefire.failIfNoSpecifiedTests=false 2>&1 | grep -E "Tests run:|BUILD|ERROR\]  " | head
echo "resultado: $(cat backend/api/target/medicoes.txt 2>/dev/null)"
