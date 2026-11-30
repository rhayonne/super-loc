#!/usr/bin/env bash
# Contrato do CLIENTE Flutter (E6) contra o novo backend: gateway + api + PostgREST + sandbox + Mailpit.
# Roda frontend/tool/contract/pg_contract_test.dart (fora da suíte normal) com as variáveis lidas do .env raiz
# (nunca impressas). Imprime só nomes de passos e códigos. Remove as contas `e6-*@example.fr` que criou.
#
# Pré-requisito (sandbox já de pé; limites de rate-limit elevados porque todo o host é UM IP no balde do gateway):
#   API_RATELIMIT_AUTHPER5MIN=300 API_RATELIMIT_REDEEMPER5MIN=300 \
#   sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml --profile mail --profile gateway up -d --build mailpit api gateway"
# Uso: sg docker -c "scripts/api/e6_contract.sh"
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
GW="http://127.0.0.1:${GATEWAY_PORT:-54431}"
export PG_CONTRACT_URL="$GW"
export PG_CONTRACT_ANON="$AUTH_ANON_KEY"
export PG_CONTRACT_MAILPIT="http://127.0.0.1:${MAILPIT_UI_PORT:-54425}/api/v1"
export PG_CONTRACT_OWNER_EMAIL="camille.dubois.qa@habitafrance.local"
export PG_CONTRACT_OWNER_PASSWORD="$QA_PASSWORD_PROPRIETAIRE"
export PG_CONTRACT_EXISTING_EMAIL="lucas.martin.qa@habitafrance.local"
curl -fs "$GW/auth/v1/health" >/dev/null || { echo "gateway/api fora do ar em $GW (ver o cabeçalho do script)"; exit 2; }
curl -fs "$PG_CONTRACT_MAILPIT/messages?limit=1" >/dev/null || { echo "Mailpit fora do ar"; exit 2; }
cd frontend
systemd-run --user --scope -p MemoryMax=5G fvm flutter test tool/contract/pg_contract_test.dart --reporter expanded --concurrency=1
rc=$?
docker exec habitafrance_pg_db psql -U postgres -d postgres -X -q -c "delete from app_auth.users where email like 'e6-%@example.fr'" >/dev/null 2>&1
exit $rc
