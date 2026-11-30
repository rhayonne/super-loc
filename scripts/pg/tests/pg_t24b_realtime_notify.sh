#!/bin/bash
# T24b (E9a): o NOTIFY REAL dos gatilhos, de ponta a ponta no SANDBOX. Uma sessão ouve `app_realtime`; outras escrevem.
# Prova: (1) cada escrita emite 1 evento com a audiência certa (inclusive INSERT feito como `authenticated` sob RLS, que não
# enxerga o imóvel); (2) ROLLBACK não emite; (3) Notifications sem recipient_id não emite; (4) o payload não carrega conteúdo;
# (5) apagar o imóvel (cascata) emite só ao locataire sem erro. Cria dados REAIS (commit) e os apaga no fim.
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
P="docker exec -i $C psql -U postgres -d postgres -X -q -At -v ON_ERROR_STOP=1"
HASH='$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g'
tag=$$; fail=0
tmp=$(mktemp -d); chmod 700 "$tmp"
mk() { $P -c "select app_auth.create_user('zz.t24b.$1.$tag@habitafrance.test', '$HASH', '{}'::jsonb, false, true)" | head -1; }
A=$(mk a); B=$(mk b); Cc=$(mk c)
cleanup() {
  $P -c "delete from public.\"Messages\" where sender_id in ('$A','$B','$Cc') or recipient_id in ('$A','$B','$Cc');
         delete from public.\"Notifications\" where proprietaire_id in ('$A','$B','$Cc') or recipient_id in ('$A','$B','$Cc');
         delete from public.\"Demandes_Contact\" where locataire_id in ('$A','$B','$Cc');
         delete from public.\"Immeubles\" where owner_id in ('$A','$B','$Cc');" >/dev/null 2>&1
  for u in $A $B $Cc; do $P -c "select app_auth.user_delete('$u')" >/dev/null 2>&1; done
  rm -rf "$tmp"
}
trap cleanup EXIT

# a sessão que ouve: fica 6 s num pg_sleep (psql imprime as notificações ao fim de cada comando)
( $P -c "LISTEN app_realtime" -c "select pg_sleep(6)" > "$tmp/ouvido" 2>&1 ) &
sleep 1.5

IMM=$($P -c "insert into public.\"Immeubles\" (owner_id, type_id, name, address) values ('$B', 1, 'T24b imm', '1 rue X') returning id" | head -1)
# (1a) o LOCATAIRE (papel authenticated, sob RLS: não lê Immeubles) cria a demanda -> o dono tem de ser resolvido mesmo assim
DEM=$($P -c "begin; set local role authenticated; select set_config('request.jwt.claims', json_build_object('sub','$A','role','authenticated')::text, true);
             insert into public.\"Demandes_Contact\" (locataire_id, chambre_id, immeuble_id) values ('$A', null, $IMM) returning id; commit" | tail -1)
# (1b) mensagem com corpo sensível
MSG=$($P -c "insert into public.\"Messages\" (demande_id, sender_id, recipient_id, body) values ($DEM, '$A', '$B', 'SEGREDO-NOTIFY-CORPO') returning id" | head -1)
# (1c) notificação para C
NOT=$($P -c "insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title, body) values ('$B', '$Cc', 'x', 'SEGREDO-TITULO', 'SEGREDO-NOTIF') returning id" | head -1)
# (2) rollback: nenhum evento
$P -c "begin; insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) values ('$B', '$Cc', 'rollback', 'ROLLBACK-MARCA'); rollback" >/dev/null
# (3) sem destinatário: nenhum evento
$P -c "insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) values ('$B', null, 'legado', 'LEGADO-MARCA')" >/dev/null
# (1d) UPDATE de leitura (read_at) em Messages
$P -c "update public.\"Messages\" set read_at = now() where id = $MSG" >/dev/null
# (5) apaga o imóvel: a FK é SET NULL -> a demanda sofre UPDATE e o dono (imóvel já apagado) NÃO é resolvido: só o locataire
$P -c "delete from public.\"Immeubles\" where id = $IMM" >/dev/null
# (6) apaga a demanda: Messages cai em cascata
$P -c "delete from public.\"Demandes_Contact\" where id = $DEM" >/dev/null
wait
grep -c 'Asynchronous notification' "$tmp/ouvido" > "$tmp/n"
payloads=$(sed -n 's/.*payload "\(.*\)" received from.*/\1/p' "$tmp/ouvido")

check() { # descricao, padrao egrep, esperado (n de linhas)
  local n; n=$(echo "$payloads" | grep -cE -- "$2")
  if [ "$n" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1 (achou $n, esperado $3)"; fail=1; fi
}
echo "  eventos recebidos: $(cat $tmp/n)"
check "Demandes_Contact INSERT por 'authenticated': locataire E dono do imóvel" "\"t\": \"Demandes_Contact\", \"id\": $DEM, \"op\": \"INSERT\", .*(\"$A\".*\"$B\"|\"$B\".*\"$A\")" 1
check "Messages INSERT: remetente e destinatário" "\"t\": \"Messages\", \"id\": $MSG, \"op\": \"INSERT\", " 1
check "Messages UPDATE (read_at)" "\"t\": \"Messages\", \"id\": $MSG, \"op\": \"UPDATE\", " 1
check "Notifications INSERT: só o destinatário C" "\"t\": \"Notifications\", \"id\": $NOT, \"op\": \"INSERT\", \"to\": \[\"$Cc\"\]" 1
check "imóvel apagado (SET NULL): UPDATE da demanda só ao locataire" "\"t\": \"Demandes_Contact\", \"id\": $DEM, \"op\": \"UPDATE\", \"to\": \[\"$A\"\]" 1
check "Demandes_Contact DELETE: só o locataire (sem imóvel)" "\"t\": \"Demandes_Contact\", \"id\": $DEM, \"op\": \"DELETE\", \"to\": \[\"$A\"\]" 1
check "Messages DELETE em cascata da demanda" "\"t\": \"Messages\", \"id\": $MSG, \"op\": \"DELETE\", " 1
if grep -qE 'SEGREDO|ROLLBACK-MARCA|LEGADO-MARCA|habitafrance.test|T24b imm' "$tmp/ouvido"; then echo "  FAIL payload carrega conteúdo/ dado pessoal ou evento indevido (rollback/legado)"; fail=1; else echo "  ok   nada de conteúdo no payload; rollback e linha sem destinatário não emitiram"; fi
# 3 (demandes: ins, upd, del) + 3 (msg: ins, upd, del) + 1 (notif) -> o resto seria evento indevido
[ "$(cat $tmp/n)" = 7 ] && echo "  ok   exatamente 7 eventos" || { echo "  FAIL esperava 7 eventos, recebeu $(cat $tmp/n)"; fail=1; }
[ $fail = 0 ] && echo "pg_t24b_realtime_notify : OK" || { echo "pg_t24b_realtime_notify : FAIL"; exit 1; }
