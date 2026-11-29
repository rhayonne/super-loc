#!/bin/bash
# T3 (concorrencia): resgate simultaneo do MESMO token de uso unico -> exatamente 1 vencedora.
# (1) DETERMINISTICO: a sessao 1 resgata e SEGURA a transacao aberta por 2 s; a sessao 2 comeca ~0,5 s depois.
#     Esperado: s1 = 1 linha, s2 = 0 linhas, e s2 demorou >= 1,5 s (bloqueou no lock da linha e reavaliou o WHERE).
# (2) estresse: N resgates em paralelo -> 1 vencedora (so confirma o uso unico; nao prova simultaneidade por si).
# Cria dados REAIS (commit) e os apaga no fim. Contêiner fixo do sandbox; nunca supabase_*.
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
N=${N:-12}; EMAIL="zz.t3.conc.$$@habitafrance.test"; fail=0
P="docker exec -i $C psql -U postgres -d postgres -X -q -At -v ON_ERROR_STOP=1"
cleanup() { $P -c "delete from app_auth.users where email = '$EMAIL'" >/dev/null 2>&1; rm -rf "$tmp"; }
tmp=$(mktemp -d); trap cleanup EXIT
H="\$argon2id\$v=19\$m=19456,t=2,p=1\$c2FsdHNhbHRzYWx0\$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g"
UID_=$($P -c "set role app_api; select app_auth.create_user('$EMAIL', '$H', '{}')" | head -1)
issue() { $P -c "set role app_api; select app_auth.ott_issue('$UID_', 'recovery', sha256('$1'::bytea), 3600, null, null)" >/dev/null; }
# (1) deterministico
issue det-token
( printf "begin;\nset local role app_api;\nselect count(*) from app_auth.ott_redeem(sha256('det-token'::bytea), 'recovery');\nselect pg_sleep(2);\ncommit;\n" | $P > $tmp/s1 ) &
sleep 0.5
t0=$(date +%s%N)
$P -c "set role app_api; select count(*) from app_auth.ott_redeem(sha256('det-token'::bytea), 'recovery')" | tail -1 > $tmp/s2
ms=$(( ($(date +%s%N) - t0) / 1000000 ))
wait
r1=$(head -1 $tmp/s1); r2=$(cat $tmp/s2)
if [ "$r1" = 1 ] && [ "$r2" = 0 ] && [ "$ms" -ge 1200 ]; then echo "  ok   deterministico: s1=$r1 s2=$r2, s2 bloqueou no lock por ${ms} ms"
else echo "  FAIL deterministico: s1=$r1 (esp. 1) s2=$r2 (esp. 0) s2=${ms} ms (esp. >= 1200: tem de ter esperado o lock)"; fail=1; fi
# (2) estresse
issue stress-token
for i in $(seq 1 $N); do ( $P -c "set role app_api; select count(*) from app_auth.ott_redeem(sha256('stress-token'::bytea), 'recovery')" 2>&1 | tail -1 > $tmp/$i ) & done
wait
winners=$(cat $tmp/[0-9]* | awk '{s+=$1} END {print s+0}')
if [ "$winners" = 1 ]; then echo "  ok   estresse: $N resgates em paralelo, 1 vencedora"; else echo "  FAIL estresse: vencedoras=$winners"; fail=1; fi
[ $fail = 0 ] && echo "pg_t3_concorrencia : OK" || { echo "pg_t3_concorrencia : FAIL"; exit 1; }
