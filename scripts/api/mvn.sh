#!/usr/bin/env bash
# Roda o Maven do backend/api DENTRO de um contêiner (o host só tem Java 21; nada é instalado no host).
# Uso:  scripts/api/mvn.sh <args do mvn>        ex.: scripts/api/mvn.sh verify
# - imagem Maven + JDK 25 fixada por digest (ver docs/infra/BACKEND_SPRING.md § E3);
# - cache de dependências no volume nomeado `habitafrance_m2` (não rebaixa tudo a cada execução);
# - roda como o seu usuário (os arquivos de target/ não ficam com dono root);
# - entra na rede do sandbox Postgres (`habitafrance-pg_default`) para os testes de integração (*IT):
#   conecta em db:5432 como `app_api`. Segredos: lidos do .env e passados por NOME (-e VAR), nunca na linha de comando.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="${API_BUILD_IMAGE:-maven:3.9.11-eclipse-temurin-25@sha256:407c4423cec0cf2981055bc2c6c0dc211d9605b6669279b95997f2d1c7e91e2c}"
NETWORK="${API_DOCKER_NETWORK:-habitafrance-pg_default}"

if [ -f "$ROOT/.env" ]; then
  set -a; . "$ROOT/.env"; set +a
fi
export DB_URL="${DB_URL:-jdbc:postgresql://db:5432/postgres}"
export DB_USER="${DB_USER:-app_api}"
export DB_PASSWORD="${APP_API_PASSWORD:-}"
export AUTH_JWT_SECRET="${AUTH_JWT_SECRET:-}"
# SÓ para os fixtures dos testes de integração (src/test): o código de produção usa apenas app_api
export DB_ADMIN_PASSWORD="${POSTGRES_PASSWORD:-}"
export SMTP_HOST="${API_TEST_SMTP_HOST:-mailpit}"
export SMTP_PORT="${API_TEST_SMTP_PORT:-1025}"
# E8a — arquivos: os ITs falam com o Garage pela rede do compose (garage:3900); o host público (127.0.0.1:54433) não existe lá dentro
export STORAGE_SIGNING_KEY="${STORAGE_SIGNING_KEY:-}"
export S3_ENDPOINT="${API_TEST_S3_ENDPOINT:-http://garage:3900}"
export S3_PUBLIC_ENDPOINT="${API_TEST_S3_PUBLIC_ENDPOINT:-http://garage:3900}"
export S3_REGION="${S3_REGION:-garage}"
export S3_ACCESS_KEY="${S3_ACCESS_KEY:-}"
export S3_SECRET_KEY="${S3_SECRET_KEY:-}"
export MAILPIT_API_URL="${MAILPIT_API_URL:-http://mailpit:8025}"

# volume do cache do Maven: criado uma vez e entregue ao usuário atual
if ! docker volume inspect habitafrance_m2 >/dev/null 2>&1; then
  docker volume create habitafrance_m2 >/dev/null
  docker run --rm -v habitafrance_m2:/m2 --entrypoint chown "$IMAGE" "$(id -u):$(id -g)" /m2
fi

NET_ARGS=()
if docker network inspect "$NETWORK" >/dev/null 2>&1; then NET_ARGS=(--network "$NETWORK"); fi

exec docker run --rm "${NET_ARGS[@]}" \
  --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$ROOT/backend/api:/workspace" -v habitafrance_m2:/m2 -w /workspace \
  -e DB_URL -e DB_USER -e DB_PASSWORD -e AUTH_JWT_SECRET -e SMTP_HOST -e SMTP_PORT -e MAILPIT_API_URL \
  -e STORAGE_SIGNING_KEY -e S3_ENDPOINT -e S3_PUBLIC_ENDPOINT -e S3_REGION -e S3_ACCESS_KEY -e S3_SECRET_KEY -e DB_ADMIN_PASSWORD -e LEGACY_LOGIN_FILE -e PGRST_URL -e API_IT_REQUIRE_DB \
  --entrypoint mvn "$IMAGE" -B -Dmaven.repo.local=/m2/repository "$@"
