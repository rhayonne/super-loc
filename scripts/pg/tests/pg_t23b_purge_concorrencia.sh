#!/bin/bash
# T23b (E4d, concorrencia): a purga NAO pode apagar uma conta que confirmou o e-mail ao mesmo tempo.
# A sessao 1 confirma (UPDATE de email_confirmed_at -> cria o perfil) e SEGURA a transacao aberta por 2 s; a sessao 2
# chama a purga ~0,5 s depois. Esperado: a purga bloqueia no lock da linha (>= 1,2 s), reavalia o WHERE, remove 0 linhas
# e a conta continua la, confirmada e com perfil. Cria dados REAIS (commit) e os apaga no fim. Contêiner fixo do sandbox.
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
EMAIL="zz.t23b.conc.$$@habitafrance.test"; fail=0
P="docker exec -i $C psql -U postgres -d postgres -X -q -At -v ON_ERROR_STOP=1"
tmp=$(mktemp -d)
cleanup() { $P -c "delete from public.\"Users_Client\" where email = '$EMAIL'; delete from app_auth.users where email = '$EMAIL'" >/dev/null 2>&1; rm -rf "$tmp"; }
trap cleanup EXIT
UID_=$($P -c "set role app_api; select o_user_id from app_auth.signup_pending('$EMAIL', '{}')" | head -1)
$P -c "update app_auth.users set created_at = now() - interval '10 days' where id = '$UID_'" >/dev/null
( printf "begin;\nupdate app_auth.users set email_confirmed_at = now() where id = '$UID_';\nselect pg_sleep(2);\ncommit;\n" | $P > $tmp/s1 ) &
sleep 0.5
t0=$(date +%s%N)
$P -c "set role app_api; select app_fn.purge_unconfirmed_accounts(interval '7 days', 1000)" | tail -1 > $tmp/s2
ms=$(( ($(date +%s%N) - t0) / 1000000 ))
wait
removed=$(cat $tmp/s2)
left=$($P -c "select count(*) from app_auth.users u where u.id = '$UID_' and u.email_confirmed_at is not null and exists (select 1 from public.\"Users_Client\" c where c.id = u.id)")
if [ "$left" = 1 ] && [ "$ms" -ge 1200 ]; then echo "  ok   a conta confirmada sobreviveu (purga esperou o lock ${ms} ms; removidas por ela: $removed)"
else echo "  FAIL conta confirmada em corrida: sobrou=$left (esp. 1), purga ${ms} ms (esp. >= 1200: tem de ter esperado o lock)"; fail=1; fi
[ $fail = 0 ] && echo "pg_t23b_purge_concorrencia : OK" || { echo "pg_t23b_purge_concorrencia : FAIL"; exit 1; }
