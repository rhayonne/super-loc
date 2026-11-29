#!/bin/bash
# Roda UMA vez (volume vazio). Lê o segredo do ambiente do contêiner; nada em arquivo.
set -euo pipefail
psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
     -v authenticator_pw="$AUTHENTICATOR_PASSWORD" -v app_api_pw="$APP_API_PASSWORD" -f /bootstrap/bootstrap-roles.sql
psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
     -v dbname="$POSTGRES_DB" -f /bootstrap/bootstrap-db.sql
