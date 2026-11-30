#!/bin/bash
# Biblioteca (source): contêiner LEITOR descartável do dump (E5). Postgres 17.12 (mesma imagem do sandbox), SEM rede,
# --rm, nome fixo habitafrance_pg_reader. Serve só para (a) ler o dump com pg_restore, (b) ter uma cópia consultável do
# dump (contagens/impressões digitais por tabela, transformação de auth.users). O dump é montado SOMENTE LEITURA e nunca
# é copiado. Nada sensível é gravado em disco por estes scripts.
READER=habitafrance_pg_reader
PG_IMAGE=postgres:17.12-bookworm
DUMP=${DUMP:-$HOME/backups/habitafrance/db-20261129-2046.dump}
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

dump_guard() {
  [ -r "$DUMP" ] || { echo "dump ilegivel/ausente: $DUMP" >&2; return 2; }
  local real; real=$(readlink -f "$DUMP")
  case "$real" in "$REPO_ROOT"/*) echo "recusado: o dump nao pode ficar dentro do repositorio ($real)" >&2; return 2;; esac
}
container_guard() { case "$1" in supabase_*|*supabase*) echo "recusado: contêiner $1 (nunca supabase_*)" >&2; return 2;; esac; }

reader_start() {
  dump_guard || return $?
  docker rm -f $READER >/dev/null 2>&1
  docker run -d --rm --name $READER --network none -e POSTGRES_PASSWORD=reader -e POSTGRES_HOST_AUTH_METHOD=trust \
    -v "$(readlink -f "$DUMP"):/dump/db.dump:ro" $PG_IMAGE postgres -c fsync=off -c shared_buffers=32MB -c max_connections=10 >/dev/null || return 1
  local i; for i in $(seq 1 60); do
    docker exec $READER pg_isready -U postgres >/dev/null 2>&1 && sleep 2 && docker exec $READER pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
  docker exec -i -e PGOPTIONS='-c client_min_messages=error' $READER psql -U postgres -X -q -v ON_ERROR_STOP=1 < "$REPO_ROOT/scripts/pg/restore_reader_shim.sql" || return 1
  # root: o dump e 0600 do usuario do host; o contêiner so le como root. A conexao e por socket local (trust), sem rede.
  docker exec -u root $READER pg_restore -U postgres -d postgres --no-owner --no-privileges -n public -n auth -n storage /dump/db.dump 2>&1 \
    | { grep -E '^pg_restore: (error|warning)' || true; } | sed 's/^/  [leitor] /' >&2
  return 0
}
reader_stop() { docker rm -f $READER >/dev/null 2>&1; }
reader_psql() { docker exec -i $READER psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
