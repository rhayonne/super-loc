#!/usr/bin/env bash
# Portão de qualidade do backend/api: formatação (Spotless) + testes unitários + ArchUnit + integração + JaCoCo.
#   scripts/api/verify.sh           -> `mvn verify` completo (exige o sandbox Postgres de pé)
#   scripts/api/verify.sh --quick   -> só formatação + testes unitários + ArchUnit (sem banco), usado pelo hook
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ "${1:-}" = "--quick" ]; then
  exec "$HERE/mvn.sh" spotless:check test
fi
exec "$HERE/mvn.sh" spotless:check verify
