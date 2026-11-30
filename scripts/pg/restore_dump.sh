#!/bin/bash
# E5 — carrega no SANDBOX (habitafrance_pg_db) os dados do backup do Supabase local (dump custom do pg_dump 17).
# IDEMPOTENTE: substitui TODO o conteudo de `public` e `app_auth` (nao toca storage.*, bootstrap_meta, cron).
#   CONFIRMA_RESTORE=sim [DUMP=/caminho/db-....dump] sg docker -c "scripts/pg/restore_dump.sh"
# Seguranca: recusa contêiner supabase_*; dump so em modo leitura e fora do repositorio; nada sensivel em disco nem
# no terminal (hashes/e-mails nunca sao impressos, so contagens); tudo numa UNICA transacao (falhou = nada mudou).
#   1. leitor descartavel (postgres:17.12, sem rede) restaura o dump e transforma auth.users
#   2. 1 transacao no sandbox: session_replication_role=replica (nao dispara gatilhos nem confere FK durante a carga;
#      sobretudo `on_auth_user_created`, que duplicaria Users_Client) ; TRUNCATE do que tiver linhas (lista por consulta);
#      COPY de public (pg_restore --data-only) ; COPY de app_auth.users mapeado (bcrypt preservado, e-mail confirmado)
#   3. sequences -> max(coluna); ANALYZE; prova de que nenhum gatilho ficou em tgenabled='D'
#   4. scripts/pg/verify_restore.sh (contagem + impressao digital por tabela, integridade, 1:1 users)
set -euo pipefail
cd "$(dirname "$0")/../.."
. scripts/pg/lib_dump_reader.sh
[ "${CONFIRMA_RESTORE:-}" = "sim" ] || { echo "defina CONFIRMA_RESTORE=sim (SUBSTITUI os dados de public e app_auth do sandbox)"; exit 2; }
C=${PG_CONTAINER:-habitafrance_pg_db}; container_guard "$C"
case "$C" in habitafrance_pg_*) ;; *) echo "recusado: so contêineres do sandbox (habitafrance_pg_*): sob replica este script ignora gatilhos de imutabilidade (ex.: Contrat_Archives)"; exit 2;; esac
dump_guard
[ "$(docker inspect -f '{{.State.Health.Status}}' "$C" 2>/dev/null)" = healthy ] || { echo "sandbox $C nao esta healthy (suba: docker compose -p habitafrance-pg --env-file .env -f infra/docker-compose.pg.yml up -d db)"; exit 2; }
psq() { docker exec -i "$C" psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
[ "$(psq -tA -c "select count(*) from pg_namespace where nspname='app_auth'")" = 1 ] || { echo "app_auth ausente: rode scripts/pg/rebuild_sandbox.sh antes"; exit 2; }
LOADLOG=$(mktemp); chmod 600 "$LOADLOG"
trap 'reader_stop; rm -f "$LOADLOG"' EXIT
bad=$(psq -tA -c "select count(*) from pg_trigger where not tgisinternal and tgenabled <> 'O'")
[ "$bad" = 0 ] || { echo "recusado: $bad gatilhos de usuario fora do estado 'O' (replica so suprime 'O'; 'A'/'R' disparariam)"; exit 2; }
echo "[1/4] leitor descartavel (postgres 17.12, sem rede) restaurando o dump (so leitura)..."
reader_start
n_src=$(reader_psql -tA -c "select count(*) from auth.users")
echo "      auth.users no dump: $n_src"
# diagnostico da transformacao (so contagens)
reader_psql -tA -F ' ' -c "select 'sem_email_confirmed_at_na_origem='||count(*) filter (where email_confirmed_at is null)||' sem_hash='||count(*) filter (where coalesce(encrypted_password,'')='')||' hash_nao_2a10='||count(*) filter (where encrypted_password !~ '^\\\$2a\\\$10\\\$')||' banidos='||count(*) filter (where banned_until is not null)||' needs_completion=true='||count(*) filter (where raw_user_meta_data->>'needs_completion'='true') from auth.users" | sed 's/^/      /'

echo "[2/4] carga numa unica transacao no sandbox ($C)..."
{
cat <<'SQL'
begin;
set local session_replication_role = replica;   -- sem gatilhos de usuario, sem checagem de FK durante a carga (checada em seguida)
do $$
declare r record; n bigint; lst text[] := '{}';
begin
  for r in select schemaname s, tablename t from pg_tables where schemaname in ('public','app_auth') order by 1,2 loop
    execute format('select count(*) from %I.%I', r.s, r.t) into n;
    if n > 0 then lst := lst || format('%I.%I', r.s, r.t); raise notice 'esvaziando %.% (% linhas)', r.s, r.t, n; end if;
  end loop;
  if array_length(lst,1) > 0 then execute 'truncate table '||array_to_string(lst, ', ')||' restart identity cascade'; end if;
end $$;
SQL
docker exec -u root $READER pg_restore --data-only -n public --no-owner --no-privileges -f - /dump/db.dump </dev/null
cat <<'SQL'
select pg_catalog.set_config('search_path', '"$user", public, extensions', false);
set client_min_messages = notice;
-- auth.users (GoTrue) -> app_auth.users: mesmos UUIDs; bcrypt $2a$10$ copiado como esta; e-mail em minusculas;
-- email_confirmed_at obrigatorio (senao ninguem entra: login_lookup/E4b); needs_completion da metadata;
-- raw_user_meta_data = lista branca de create_user (type_code so locataire/proprietaire: nunca um papel privilegiado);
-- display_meta = so exibicao. identities/sessions/refresh_tokens/flow_state NAO migram (todos relogam).
copy app_auth.users (id, email, password_hash, email_confirmed_at, last_sign_in_at, created_at, updated_at,
                     banned_until, deleted_at, needs_completion, raw_user_meta_data, display_meta) from stdin with (format csv);
SQL
reader_psql -c "copy (
  select id, lower(btrim(email)), encrypted_password,
         coalesce(email_confirmed_at, confirmed_at, created_at), last_sign_in_at, created_at, updated_at,
         banned_until, deleted_at,
         coalesce((raw_user_meta_data->>'needs_completion')::boolean, false),
         coalesce((select jsonb_object_agg(k, v) from jsonb_each(raw_user_meta_data) e(k, v)
                    where k in ('full_name','phone','date_of_birth','age')
                       or (k = 'type_code' and v #>> '{}' in ('locataire','proprietaire'))), '{}'::jsonb),
         coalesce((select jsonb_object_agg(k, v) from jsonb_each(raw_user_meta_data) e(k, v)
                    where k in ('full_name','invited_by_name','invited_by_role')), '{}'::jsonb)
    from auth.users order by created_at) to stdout with (format csv)" </dev/null
cat <<'SQL'
\.
-- sequences: nunca abaixo do max da coluna dona (o dump ja traz os setval; isto cobre qualquer divergencia)
do $$
declare r record; mx bigint; lv bigint; ic boolean;
begin
  for r in select format('%I.%I', sn.nspname, s.relname) seq, format('%I.%I', tn.nspname, t.relname) tbl, a.attname col
             from pg_class s join pg_namespace sn on sn.oid = s.relnamespace
             join pg_depend d on d.objid = s.oid and d.classid = 'pg_class'::regclass and d.deptype in ('a','i')
             join pg_class t on t.oid = d.refobjid join pg_namespace tn on tn.oid = t.relnamespace
             join pg_attribute a on a.attrelid = t.oid and a.attnum = d.refobjsubid
            where s.relkind = 'S' and tn.nspname in ('public','app_auth') order by 1 loop
    execute format('select max(%I)::bigint from %s', r.col, r.tbl) into mx;
    execute format('select last_value, is_called from %s', r.seq) into lv, ic;
    if mx is not null and (not ic or lv < mx) then
      perform setval(r.seq, mx); raise notice 'sequence % : % -> %', r.seq, lv, mx;
    end if;
  end loop;
end $$;
commit;
SQL
} | psq > "$LOADLOG" 2>&1 && rc=0 || rc=$?
# so NOTICE/ERROR sao mostrados: DETAIL/CONTEXT de um erro de COPY repetem a LINHA (hash/e-mail) e ficam de fora
grep -E 'NOTICE:|ERROR:' "$LOADLOG" | sed 's/^psql:[^ ]* *//; s/^/      /' | head -60 || true
[ "$rc" = 0 ] || { echo "ERRO na carga (rc=$rc): transacao revertida, sandbox inalterado"; exit 1; }

echo "[3/4] pos-carga: ANALYZE, gatilhos, sequences..."
psq -c "analyze" -c "notify pgrst, 'reload schema'"
d=$(psq -tA -c "select count(*) from pg_trigger where tgenabled = 'D' and not tgisinternal")
echo "      gatilhos de usuario com tgenabled='D': $d  (tgenabled por valor: $(psq -tA -c "select string_agg(tgenabled::text||'='||c, ' ') from (select tgenabled, count(*) c from pg_trigger where not tgisinternal group by 1 order by 1) x"))"
[ "$d" = 0 ] || { echo "ERRO: gatilhos desabilitados"; exit 1; }
echo "      session_replication_role da sessao nova: $(psq -tA -c 'show session_replication_role')"

echo "[4/4] verificacao..."
READER_REUSE=1 scripts/pg/verify_restore.sh
