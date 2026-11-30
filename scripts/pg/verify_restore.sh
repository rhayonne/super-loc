#!/bin/bash
# E5 — verificacao tabela a tabela: dump x sandbox (contagem E impressao digital do conteudo), auth.users x
# app_auth.users, integridade (FKs, 1:1, login), RLS. Imprime so `tabela dump=N sandbox=N OK/DIFERE` — nunca dados.
#   sg docker -c "scripts/pg/verify_restore.sh"      (READER_REUSE=1: reaproveita o leitor ja de pe)
set -uo pipefail
cd "$(dirname "$0")/../.."
. scripts/pg/lib_dump_reader.sh
C=${PG_CONTAINER:-habitafrance_pg_db}; container_guard "$C" || exit 2
psq() { docker exec -i "$C" psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
if [ "${READER_REUSE:-}" != 1 ]; then reader_start || exit 1; trap reader_stop EXIT; fi
T=$(mktemp -d); chmod 700 "$T"; trap 'rm -rf "$T"; [ "${READER_REUSE:-}" = 1 ] || reader_stop' EXIT
reader_psql < scripts/pg/fingerprint.sql > "$T/dump.txt" || exit 1
psq < scripts/pg/fingerprint.sql > "$T/sandbox.txt" || exit 1
rc=0
echo "== tabela a tabela (public): contagem + md5 do conteudo =="
join -t'|' -a1 -a2 -e MISSING -o 0,1.2,2.2,1.3,2.3 <(sort -t'|' -k1,1 "$T/dump.txt") <(sort -t'|' -k1,1 "$T/sandbox.txt") > "$T/join.txt"
nt=0; nok=0; sd=0; ss=0
while IFS='|' read -r t nd ns hd hs; do
  nt=$((nt+1)); st=OK
  if [ "$nd" != "$ns" ]; then st=DIFERE; elif [ "$hd" != "$hs" ]; then st="DIFERE(conteudo)"; fi
  [ "$st" = OK ] && nok=$((nok+1)) || rc=1
  [[ $nd =~ ^[0-9]+$ ]] && sd=$((sd+nd)); [[ $ns =~ ^[0-9]+$ ]] && ss=$((ss+ns))
  printf '%-34s dump=%-5s sandbox=%-5s %s\n' "$t" "$nd" "$ns" "$st"
done < "$T/join.txt"
echo "-- $nok/$nt tabelas identicas; linhas totais dump=$sd sandbox=$ss"
echo "== auth.users (dump) x app_auth.users (sandbox) =="
reader_psql -tA -c "select count(*), md5(string_agg(id::text, ',' order by id)), md5(string_agg(lower(btrim(email)), ',' order by id)), md5(string_agg(id::text||encrypted_password, ',' order by id)) from auth.users" > "$T/ud.txt"
psq -tA -c "select count(*), md5(string_agg(id::text, ',' order by id)), md5(string_agg(email, ',' order by id)), md5(string_agg(id::text||password_hash, ',' order by id)) from app_auth.users" > "$T/us.txt"
IFS='|' read -r c1 i1 e1 h1 < "$T/ud.txt"; IFS='|' read -r c2 i2 e2 h2 < "$T/us.txt"
f() { [ "$1" = "$2" ] && echo OK || { rc=1; echo DIFERE; }; }
echo "usuarios: dump=$c1 sandbox=$c2 $(f $c1 $c2) | ids $(f $i1 $i2) | e-mails $(f $e1 $e2) | hashes bcrypt identicos $(f $h1 $h2)"
echo "== integridade =="
psq < scripts/pg/verify_integrity.sql 2>&1 | grep -v '^$' | sed 's/^psql:[^ ]* //; s/^NOTICE:  //' | tee "$T/integ.txt"
grep -qE 'ERROR|FALHA|ORFAOS|tgenabled=D: [1-9]|invalidos.*: [1-9]|nao validadas: [1-9]|desabilitados: [1-9]' "$T/integ.txt" && rc=1
echo "== resultado: $([ $rc = 0 ] && echo TUDO OK || echo DIFERENCAS) =="
exit $rc
