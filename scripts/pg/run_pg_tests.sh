#!/bin/bash
# Testes do ambiente B (scripts/pg/tests/pg_*.sql|sh) no SANDBOX. Contêiner fixo; nunca supabase_*.
# Saida: PASS / FAIL por arquivo (rc != 0 ou texto FAIL).
cd "$(dirname "$0")/../.."
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
rc_all=0
for f in ${@:-scripts/pg/tests/pg_*.sql scripts/pg/tests/pg_*.sh}; do
  case $f in
    *.sql) out=$(docker exec -i $C psql -U postgres -d postgres -X -v ON_ERROR_STOP=1 < "$f" 2>&1); rc=$?;;
    *.sh)  out=$(bash "$f" 2>&1); rc=$?;;
  esac
  if [ $rc -eq 0 ] && ! echo "$out" | grep -qE 'FAIL'; then s=PASS; else s=FAIL; rc_all=1; fi
  printf '%-6s %s\n' "$s" "$(basename $f)"
  if [ $s = FAIL ]; then echo "$out" | grep -vE '^$|^(BEGIN|ROLLBACK|DO)$' | head -${LINES_ON_FAIL:-25} | sed 's/^/       /'; else echo "$out" | grep -E 'NOTICE.*(OK|ok)' | sed 's/^/       /'; fi
done
exit $rc_all
