#!/bin/bash
# Roda backend/supabase/tests/*.sql no SANDBOX (habitafrance_pg_db). Contêiner fixo: nunca supabase_db_*.
# Os cabeçalhos dos testes citam `docker exec -i supabase_db_habitafrance` — NÃO copiar.
# Classifica: PASS / BLOQUEADO (dados QA ausentes) / ERRO.
cd "$(dirname "$0")/../.."
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
for f in ${@:-backend/supabase/tests/*.sql}; do
  out=$(docker exec -i $C psql -U postgres -d postgres -X -v ON_ERROR_STOP=1 < "$f" 2>&1); rc=$?
  if [ $rc -eq 0 ] && ! echo "$out" | grep -qiE 'FAIL|failures'; then s=PASS
  elif echo "$out" | grep -qiE 'introuvable|not found|Données QA|QA'; then s=BLOQUEADO
  else s=ERRO; fi
  printf '%-10s %s\n' "$s" "$(basename $f)"
  [ "$s" != PASS ] && echo "$out" | grep -iE 'ERROR|FAIL|introuvable|Exception' | head -3 | sed 's/^/           /'
done
