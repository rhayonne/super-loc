#!/usr/bin/env bash
# Contrato REAL dos ARQUIVOS (E8b): o código do app (StorageService / PgStorageApi / DocumentsLocataireDatasource)
# contra gateway + api + Garage (S3) + PostgREST + sandbox + Mailpit. Roda
# frontend/tool/contract/pg_storage_contract_test.dart (fora da suíte normal) com as variáveis do .env raiz
# (nunca impressas). Imprime só nomes de passos e códigos. Remove as contas `e8b-*@example.fr` e as fixtures
# (imóvel/EDL do bailleur QA) que criou; os objetos do Garage são apagados pelo próprio teste (tearDownAll).
#
# Pré-requisito (sandbox com dados; limites de rate-limit elevados: todo o host é UM IP no balde do gateway):
#   sg docker -c "scripts/pg/garage_up.sh"
#   API_RATELIMIT_AUTHPER5MIN=300 API_RATELIMIT_REDEEMPER5MIN=300 API_RATELIMIT_REFRESHPER5MIN=300 \
#   sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml --profile mail --profile gateway --profile storage up -d --build mailpit api gateway"
# Uso: sg docker -c "scripts/api/e8b_contract.sh"
# Ao final (manual): compose stop api gateway mailpit (NUNCA down) ; CONFIRMA_RESTORE=sim scripts/pg/restore_dump.sh && scripts/pg/verify_restore.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
GW="http://127.0.0.1:${GATEWAY_PORT:-54431}"
export PG_CONTRACT_URL="$GW"
export PG_CONTRACT_ANON="$AUTH_ANON_KEY"
export PG_CONTRACT_MAILPIT="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
export PG_CONTRACT_OWNER_EMAIL="camille.dubois.qa@habitafrance.local"
export PG_CONTRACT_OWNER_PASSWORD="$QA_PASSWORD_PROPRIETAIRE"
export PG_CONTRACT_DB="habitafrance_pg_db"
export PG_CONTRACT_ORIGIN="${PG_CONTRACT_ORIGIN:-http://localhost:44785}"
curl -fs "$GW/auth/v1/health" >/dev/null || { echo "gateway/api fora do ar em $GW (ver o cabeçalho do script)"; exit 2; }
curl -fs "$PG_CONTRACT_MAILPIT/messages?limit=1" >/dev/null || { echo "Mailpit fora do ar"; exit 2; }
docker exec habitafrance_pg_garage /garage status >/dev/null 2>&1 || { echo "Garage fora do ar (scripts/pg/garage_up.sh)"; exit 2; }
cd frontend
systemd-run --user --scope -p MemoryMax=5G fvm flutter test tool/contract/pg_storage_contract_test.dart --reporter expanded --concurrency=1
rc=$?
# Limpeza das contas e das fixtures (as linhas do cofre caem em cascata com a conta).
docker exec habitafrance_pg_db psql -U postgres -d postgres -X -q -c "
  delete from public.etat_de_lieux where immeuble_id in (select id from public.\"Immeubles\" where name = 'E8b contrat');
  delete from public.\"Immeubles\" where name = 'E8b contrat';
  delete from app_auth.users where email like 'e8b-%@example.fr'" >/dev/null 2>&1
exit $rc
