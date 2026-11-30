-- E9a — tempo real próprio — IDEMPOTENTE. Roda como `postgres` DEPOIS de 10, 20, 30 e 40. NÃO é uma migration do Supabase
-- (as migrations legadas não são editadas; o `alter publication supabase_realtime` delas virou no-op neste ambiente).
--
-- O app só precisa saber QUE algo mudou em 3 tabelas (Notifications, Demandes_Contact, Messages) para invalidar o cache.
-- Cada gatilho emite `pg_notify('app_realtime', <payload mínimo>)`. O NOTIFY é TRANSACIONAL: só sai no COMMIT (um rollback
-- não gera evento) e, sob `session_replication_role = replica` (restauração do dump), os gatilhos nem disparam.
--
-- Payload: {"t": tabela, "op": INSERT|UPDATE|DELETE, "id": id da linha, "to": [uuid dos DESTINATÁRIOS]}.
--   * NUNCA corpo de mensagem, título, nome, e-mail, telefone, endereço. Os uuids de `to` servem só para o backend
--     escolher a quem entregar e NÃO são repassados ao cliente.
--   * Destinatários = exatamente quem a RLS deixa LER a linha: Notifications.recipient_id; Messages.sender_id/recipient_id;
--     Demandes_Contact.locataire_id + dono do imóvel (resolvido aqui, pela PK). UPDATE: OLD ∪ NEW (quem perdeu a linha também
--     precisa invalidar o cache). Sem destinatário (linha legada com recipient_id nulo) = NENHUM evento.
--   * Tamanho: no máximo 4 uuids (~230 B), muito abaixo do limite de 8000 B do NOTIFY.
--
-- Limite conhecido: apagar um IMÓVEL apaga as demandas em CASCATA; nesse momento o imóvel já não existe e o dono não é
-- resolvido (o evento vai só ao locataire). Quem apaga o imóvel já invalida o próprio cache na ação.

-- 1. Schema privado: ninguém de API o enxerga; o gatilho roda como o dono (SECURITY DEFINER) --------------------------
create schema if not exists app_rt authorization app_fn_owner;
revoke all on schema app_rt from public;

-- o dono lê SÓ (id, owner_id) de Immeubles (bypassrls já é do papel; este GRANT é o privilégio mínimo de coluna)
grant usage on schema public to app_fn_owner;
grant select (id, owner_id) on public."Immeubles" to app_fn_owner;

-- 2. Destinatários de UMA imagem de linha ---------------------------------------------------------------------------
create or replace function app_rt.audience(p_table text, p_row jsonb)
returns uuid[] language sql stable set search_path = '' as $$
  select case
    when p_row is null then '{}'::uuid[]
    when p_table = 'Notifications' then
      array_remove(array[(p_row ->> 'recipient_id')::uuid], null)
    when p_table = 'Messages' then
      array_remove(array[(p_row ->> 'sender_id')::uuid, (p_row ->> 'recipient_id')::uuid], null)
    when p_table = 'Demandes_Contact' then
      array_remove(array[
        (p_row ->> 'locataire_id')::uuid,
        (select i.owner_id from public."Immeubles" i where i.id = (p_row ->> 'immeuble_id')::bigint)
      ], null)
    else '{}'::uuid[]
  end $$;

-- 3. O payload completo (função pura -> testável sem NOTIFY): NULL = não emitir ------------------------------------------
create or replace function app_rt.event(p_table text, p_op text, p_new jsonb, p_old jsonb)
returns text language plpgsql stable set search_path = '' as $$
declare
  v_id bigint;
  v_to uuid[];
begin
  if p_table not in ('Notifications', 'Messages', 'Demandes_Contact') or p_op not in ('INSERT', 'UPDATE', 'DELETE') then
    return null;
  end if;
  v_id := coalesce((p_new ->> 'id')::bigint, (p_old ->> 'id')::bigint);
  select coalesce(array_agg(distinct x), '{}'::uuid[]) into v_to
    from unnest(app_rt.audience(p_table, p_new) || app_rt.audience(p_table, p_old)) as x;
  if v_id is null or cardinality(v_to) = 0 then
    return null;
  end if;
  return jsonb_build_object('t', p_table, 'op', p_op, 'id', v_id, 'to', to_jsonb(v_to))::text;
end $$;

-- 4. Gatilho: um rastro de realtime NUNCA pode quebrar a escrita de negócio --------------------------------------------
create or replace function app_rt.emit()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_payload text;
begin
  v_payload := app_rt.event(tg_table_name, tg_op,
                            case when tg_op <> 'DELETE' then to_jsonb(new) end,
                            case when tg_op <> 'INSERT' then to_jsonb(old) end);
  -- 8000 B é o teto do NOTIFY; o payload real tem < 300 B. Se um dia passar, melhor perder o aviso que quebrar a escrita.
  if v_payload is not null and octet_length(v_payload) < 7900 then
    perform pg_catalog.pg_notify('app_realtime', v_payload);
  end if;
  return null;
exception when others then
  raise warning 'app_rt.emit falhou em % (sqlstate %)', tg_table_name, sqlstate;
  return null;
end $$;

-- 5. Privilégios: dono = app_fn_owner, ninguém executa (gatilhos não exigem EXECUTE em tempo de disparo) -----------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'app_rt'::regnamespace loop
    execute format('alter function %s owner to app_fn_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role, app_api', f.sig);
  end loop;
end $$;
alter default privileges for role app_fn_owner in schema app_rt revoke execute on functions from public;

-- 6. Gatilhos (nome com `zz`: dispara DEPOIS dos demais AFTER, vê o estado final; tgenabled='O' — a restauração exige) ------
drop trigger if exists zz_app_rt_emit on public."Notifications";
create trigger zz_app_rt_emit after insert or update or delete on public."Notifications"
  for each row execute function app_rt.emit();
drop trigger if exists zz_app_rt_emit on public."Messages";
create trigger zz_app_rt_emit after insert or update or delete on public."Messages"
  for each row execute function app_rt.emit();
drop trigger if exists zz_app_rt_emit on public."Demandes_Contact";
create trigger zz_app_rt_emit after insert or update or delete on public."Demandes_Contact"
  for each row execute function app_rt.emit();

-- 7. Validação em LOTE das sessões abertas (o backend revalida as conexões SSE a cada N s: UMA consulta, não uma por evento) --
-- Mesmas regras de app_auth.session_valid (sessão normal; a limitada do link de e-mail NÃO vale; revogada/banido/apagado não).
create or replace function app_auth.sessions_valid_many(p_sessions uuid[], p_users uuid[])
returns setof uuid language sql stable security definer set search_path = '' as $$
  select t.sid from unnest(p_sessions, p_users) as t(sid, uid) where app_auth.session_valid(t.sid, t.uid) $$;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'app_auth'::regnamespace and p.proname = 'sessions_valid_many' loop
    execute format('alter function %s owner to app_auth_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role, app_api', f.sig);
    execute format('grant execute on function %s to app_api', f.sig);
  end loop;
end $$;
