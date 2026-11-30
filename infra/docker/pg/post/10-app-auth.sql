-- E2 — schema privado app_auth (usuarios, sessoes, refresh tokens, OTT, auditoria) + hook pre_request.
-- Roda como `postgres`, DEPOIS das 150 migrations (`scripts/pg/apply_post.sh`). IDEMPOTENTE.
-- NAO e uma migration do Supabase: nao deve ser aplicada ao stack Supabase (auth.users la e do GoTrue).
-- Principios (skill supabase-postgres-best-practices: security-rls-basics, security-privileges, schema-*):
--   * app_auth e app_auth_hooks pertencem a app_auth_owner (NOLOGIN). anon/authenticated/service_role/PUBLIC
--     NAO tem USAGE em app_auth, nem privilegio em tabela/funcao (service_role tem BYPASSRLS, mas BYPASSRLS
--     nao concede privilegio de tabela).
--   * app_api (login do backend) so tem USAGE + EXECUTE nas funcoes de app_auth; nenhum DML direto.
--   * Toda funcao SECURITY DEFINER fixa search_path = '' e revoga EXECUTE de PUBLIC.
--   * Unica excecao pedida pelo PostgREST: app_auth_hooks.pre_request (executado DEPOIS do SET ROLE).

-- 0. Schemas ---------------------------------------------------------------------------------------
create schema if not exists app_auth       authorization app_auth_owner;
create schema if not exists app_auth_hooks authorization app_auth_owner;
revoke all on schema app_auth       from public;
revoke all on schema app_auth_hooks from public;
grant usage on schema app_auth to app_api;
grant usage on schema app_auth_hooks to anon, authenticated, service_role;

-- 1. auth.users (shim do bootstrap) -> app_auth.users ------------------------------------------------
do $$
begin
  if to_regclass('auth.users') is not null
     and (select relkind from pg_class where oid = 'auth.users'::regclass) = 'r' then
    alter table auth.users set schema app_auth;     -- FKs (22), trigger on_auth_user_created e RLS seguem a tabela
  end if;
end $$;

alter table app_auth.users owner to app_auth_owner;
alter table app_auth.users alter column id set default gen_random_uuid();
alter table app_auth.users alter column email set not null;
alter table app_auth.users alter column raw_user_meta_data set default '{}'::jsonb;
update app_auth.users set raw_user_meta_data = '{}'::jsonb where raw_user_meta_data is null;
alter table app_auth.users alter column raw_user_meta_data set not null;
alter table app_auth.users alter column created_at set not null;
alter table app_auth.users alter column updated_at set not null;
-- colunas GoTrue sem uso (o shim as tinha para o replay): fora.
alter table app_auth.users drop column if exists instance_id, drop column if exists aud, drop column if exists role;
alter table app_auth.users
  add column if not exists password_hash        text,
  add column if not exists password_changed_at  timestamptz,
  add column if not exists email_confirmed_at   timestamptz,
  add column if not exists needs_completion     boolean not null default false,   -- SO o backend escreve
  add column if not exists banned_until         timestamptz,
  add column if not exists deleted_at           timestamptz,
  add column if not exists failed_attempts      int not null default 0,
  add column if not exists locked_until         timestamptz,
  add column if not exists display_meta         jsonb not null default '{}'::jsonb, -- so exibicao (full_name, invited_by_*)
  add column if not exists last_sign_in_at      timestamptz;
-- raw_user_meta_data = metadados de INSCRICAO, escritos uma vez pelo backend (lista branca) e lidos pelo
-- trigger handle_new_auth_user. Nunca vira claim de JWT e nunca e editavel pelo usuario.
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'users_email_lower_chk') then
    alter table app_auth.users add constraint users_email_lower_chk check (email = lower(email) and length(email) <= 254);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'users_password_hash_fmt_chk') then
    alter table app_auth.users add constraint users_password_hash_fmt_chk
      check (password_hash is null or password_hash ~ '^\$(argon2id\$|2[aby]\$)');
  end if;
end $$;
create unique index if not exists users_email_key on app_auth.users (email);

-- 2. Tabelas novas ------------------------------------------------------------------------------------
create table if not exists app_auth.sessions (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references app_auth.users(id) on delete cascade,
  origin       text not null default 'password' check (origin in ('password','signup','invite','recovery','confirmation')),
  created_at   timestamptz not null default now(),
  refreshed_at timestamptz,
  not_after    timestamptz not null,
  revoked_at   timestamptz,
  revoke_reason text,
  user_agent   text,
  ip           inet
);
create index if not exists sessions_user_id_idx on app_auth.sessions (user_id);

create table if not exists app_auth.refresh_tokens (
  id         bigint generated always as identity primary key,
  session_id uuid not null references app_auth.sessions(id) on delete cascade,
  token_hash bytea not null unique,                 -- SHA-256 (32 bytes) do token opaco; o token em claro nunca e gravado
  parent_id  bigint references app_auth.refresh_tokens(id) on delete set null,
  created_at timestamptz not null default now(),
  used_at    timestamptz,
  revoked_at timestamptz,
  constraint refresh_tokens_hash_len_chk check (octet_length(token_hash) = 32)
);
create index if not exists refresh_tokens_session_idx on app_auth.refresh_tokens (session_id);
create index if not exists refresh_tokens_parent_idx on app_auth.refresh_tokens (parent_id);

create table if not exists app_auth.one_time_tokens (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references app_auth.users(id) on delete cascade,
  kind          text not null check (kind in ('invite','recovery','confirmation')),
  token_hash    bytea not null unique,
  created_at    timestamptz not null default now(),
  expires_at    timestamptz not null,
  consumed_at   timestamptz,
  superseded_at timestamptz,
  created_by    uuid,
  redirect_to   text,
  constraint ott_hash_len_chk check (octet_length(token_hash) = 32)
);
-- no maximo UM token ativo por (usuario, tipo): « Renvoyer » invalida o link anterior
create unique index if not exists ott_one_active_idx on app_auth.one_time_tokens (user_id, kind)
  where consumed_at is null and superseded_at is null;

create table if not exists app_auth.audit_log (
  id       bigint generated always as identity primary key,
  at       timestamptz not null default now(),
  event    text not null,
  user_id  uuid,
  actor_id uuid,
  ip       inet,
  ua       text,
  details  jsonb not null default '{}'::jsonb      -- NUNCA token, hash, senha ou link
);
create index if not exists audit_log_at_idx on app_auth.audit_log (at);
create index if not exists audit_log_user_idx on app_auth.audit_log (user_id);

do $$ declare t text; begin
  for t in select unnest(array['users','sessions','refresh_tokens','one_time_tokens','audit_log']) loop
    execute format('alter table app_auth.%I owner to app_auth_owner', t);
    execute format('alter table app_auth.%I enable row level security', t);   -- sem politica: defesa em profundidade
    execute format('revoke all on app_auth.%I from public, anon, authenticated, service_role, app_api', t);
  end loop;
end $$;

-- 3. Funcoes (todas SECURITY DEFINER, search_path = '') ---------------------------------------------------
-- Convencao de retorno: status em texto; erros « duros » com errcode explicito para o backend mapear:
--   23505 unique_violation (e-mail repetido / telefone) · 22023 dado invalido · 42501 usuario nao autorizado.

-- LISTA BRANCA de metadata de inscricao (auditoria 11/2026): so locataire/proprietaire; qualquer outro valor vira
-- locataire. Unica fonte: create_user (convite/admin) e signup_pending (cadastro publico) a usam.
create or replace function app_auth.signup_meta(p_meta jsonb)
returns jsonb language plpgsql immutable security definer set search_path = '' as $$
declare v_type text; v_age text; v_dob text;
begin
  p_meta := coalesce(p_meta, '{}'::jsonb);
  v_type := coalesce(p_meta ->> 'type_code', 'locataire');
  if v_type not in ('locataire', 'proprietaire') then v_type := 'locataire'; end if;
  begin v_age := ((p_meta ->> 'age')::int)::text; if v_age::int not between 0 and 150 then v_age := null; end if;
  exception when others then v_age := null; end;
  begin v_dob := ((p_meta ->> 'date_of_birth')::date)::text; exception when others then v_dob := null; end;
  return jsonb_strip_nulls(jsonb_build_object(
    'full_name', left(p_meta ->> 'full_name', 200), 'phone', left(p_meta ->> 'phone', 40),
    'date_of_birth', v_dob, 'age', v_age, 'type_code', v_type));
end $$;

create or replace function app_auth.create_user(
  p_email text, p_password_hash text, p_meta jsonb default '{}'::jsonb,
  p_needs_completion boolean default false, p_confirmed boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id    uuid := gen_random_uuid();
  v_email text := lower(btrim(p_email));
begin
  if v_email is null or length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_email' using errcode = '22023';
  end if;
  if p_password_hash is null or p_password_hash !~ '^\$(argon2id\$|2[aby]\$)' then
    raise exception 'invalid_password_hash' using errcode = '22023';
  end if;
  p_meta := coalesce(p_meta, '{}'::jsonb);
  insert into app_auth.users (id, email, password_hash, password_changed_at, email_confirmed_at,
                              needs_completion, raw_user_meta_data, display_meta)
  values (v_id, v_email, p_password_hash, now(), case when p_confirmed then now() end,
          coalesce(p_needs_completion, false), app_auth.signup_meta(p_meta),
          jsonb_strip_nulls(jsonb_build_object('full_name', left(p_meta ->> 'full_name', 200),
                            'invited_by_name', left(p_meta ->> 'invited_by_name', 200),
                            'invited_by_role', left(p_meta ->> 'invited_by_role', 40))));
  return v_id;
end $$;

create or replace function app_auth.login_lookup(p_email text)
returns table (o_id uuid, o_password_hash text, o_banned_until timestamptz, o_locked_until timestamptz,
               o_deleted_at timestamptz, o_needs_completion boolean, o_email_confirmed_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select id, password_hash, banned_until, locked_until, deleted_at, needs_completion, email_confirmed_at
    from app_auth.users where email = lower(btrim(p_email)) $$;

create or replace function app_auth.user_lookup(p_id uuid)
returns table (o_id uuid, o_email text, o_password_hash text, o_banned_until timestamptz, o_deleted_at timestamptz,
               o_needs_completion boolean, o_email_confirmed_at timestamptz, o_display_meta jsonb,
               o_created_at timestamptz, o_updated_at timestamptz, o_last_sign_in_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select id, email, password_hash, banned_until, deleted_at, needs_completion, email_confirmed_at, display_meta,
         created_at, updated_at, last_sign_in_at
    from app_auth.users where id = p_id $$;

-- falha de senha: incrementa; ao atingir p_max bloqueia por p_lock_seconds e zera o contador
create or replace function app_auth.login_failed(p_user uuid, p_max int, p_lock_seconds int)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v_locked timestamptz;
begin
  update app_auth.users
     set failed_attempts = case when failed_attempts + 1 >= p_max then 0 else failed_attempts + 1 end,
         locked_until    = case when failed_attempts + 1 >= p_max then now() + make_interval(secs => p_lock_seconds)
                                else locked_until end
   where id = p_user returning locked_until into v_locked;
  return v_locked;
end $$;

create or replace function app_auth.login_ok(p_user uuid)
returns void language sql security definer set search_path = '' as $$
  update app_auth.users set failed_attempts = 0, locked_until = null, last_sign_in_at = now() where id = p_user $$;

-- usuario utilizavel = nao apagado, nao banido
create or replace function app_auth.session_create(
  p_user uuid, p_origin text, p_ttl_seconds int, p_refresh_hash bytea, p_ua text default null, p_ip inet default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_sid uuid := gen_random_uuid();
begin
  if not exists (select 1 from app_auth.users u where u.id = p_user and u.deleted_at is null
                  and (u.banned_until is null or u.banned_until <= now())) then
    raise exception 'user_not_allowed' using errcode = '42501';
  end if;
  insert into app_auth.sessions (id, user_id, origin, not_after, user_agent, ip)
  values (v_sid, p_user, p_origin, now() + make_interval(secs => p_ttl_seconds), left(p_ua, 400), p_ip);
  insert into app_auth.refresh_tokens (session_id, token_hash) values (v_sid, p_refresh_hash);
  return v_sid;
end $$;

-- rotacao com deteccao de reuso. status: ok | invalid | reuse
--   ok      : token novo gravado (o antigo marcado como usado; reuso dentro da janela devolve outro filho)
--   invalid : desconhecido / sessao revogada ou vencida / usuario banido-apagado
--   reuse   : token ja usado FORA da janela -> sessao inteira revogada (a transacao COMMITA a revogacao)
create or replace function app_auth.refresh_rotate(p_old_hash bytea, p_new_hash bytea, p_reuse_seconds int)
returns table (o_status text, o_session_id uuid, o_user_id uuid, o_origin text)
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select rt.id as rt_id, rt.used_at, rt.revoked_at as rt_revoked, s.id as sid, s.user_id as uid, s.origin as org,
         s.revoked_at as s_revoked, s.not_after,
         (u.deleted_at is not null or (u.banned_until is not null and u.banned_until > now())) as u_blocked
    into r
    from app_auth.refresh_tokens rt
    join app_auth.sessions s on s.id = rt.session_id
    join app_auth.users u on u.id = s.user_id
   where rt.token_hash = p_old_hash
     for update of rt;
  if not found then
    return query select 'invalid'::text, null::uuid, null::uuid, null::text; return;
  end if;
  if r.s_revoked is not null or r.rt_revoked is not null or r.not_after <= now() or r.u_blocked then
    return query select 'invalid'::text, null::uuid, null::uuid, null::text; return;
  end if;
  if r.used_at is not null and r.used_at < now() - make_interval(secs => p_reuse_seconds) then
    update app_auth.sessions set revoked_at = now(), revoke_reason = 'refresh_reuse' where id = r.sid and revoked_at is null;
    update app_auth.refresh_tokens set revoked_at = now() where session_id = r.sid and revoked_at is null;
    insert into app_auth.audit_log (event, user_id, details) values ('refresh_reuse', r.uid, '{}'::jsonb);
    return query select 'reuse'::text, r.sid, r.uid, r.org; return;
  end if;
  if r.used_at is null then
    update app_auth.refresh_tokens set used_at = now() where id = r.rt_id;
  end if;
  insert into app_auth.refresh_tokens (session_id, token_hash, parent_id) values (r.sid, p_new_hash, r.rt_id);
  update app_auth.sessions set refreshed_at = now() where id = r.sid;
  return query select 'ok'::text, r.sid, r.uid, r.org;
end $$;

create or replace function app_auth.session_info(p_session uuid)
returns table (o_user_id uuid, o_origin text, o_created_at timestamptz, o_not_after timestamptz, o_valid boolean)
language sql stable security definer set search_path = '' as $$
  select s.user_id, s.origin, s.created_at, s.not_after,
         (s.revoked_at is null and s.not_after > now() and u.deleted_at is null
          and (u.banned_until is null or u.banned_until <= now()))
    from app_auth.sessions s join app_auth.users u on u.id = s.user_id where s.id = p_session $$;

-- Sessao valida para PostgREST e para o backend. A sessao LIMITADA (origin = 'confirmation': so prova que o dono do
-- e-mail clicou no link) NAO vale aqui: so serve para definir a primeira senha (session_valid_setup).
create or replace function app_auth.session_valid(p_session uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app_auth.sessions s join app_auth.users u on u.id = s.user_id
                  where s.id = p_session and s.user_id = p_user and s.revoked_at is null and s.not_after > now()
                    and s.origin <> 'confirmation'
                    and u.deleted_at is null and (u.banned_until is null or u.banned_until <= now())) $$;

-- scope: global (todas) | local (so p_session) | others (todas menos p_session). Devolve nº de sessoes revogadas.
create or replace function app_auth.revoke_sessions(p_user uuid, p_session uuid, p_scope text, p_reason text default 'logout')
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_scope not in ('global', 'local', 'others') then raise exception 'invalid_scope' using errcode = '22023'; end if;
  with s as (
    update app_auth.sessions set revoked_at = now(), revoke_reason = p_reason
     where user_id = p_user and revoked_at is null
       and case p_scope when 'global' then true when 'local' then id = p_session else id is distinct from p_session end
    returning id),
  t as (
    update app_auth.refresh_tokens set revoked_at = now()
     where session_id in (select id from s) and revoked_at is null returning 1)
  select count(*) into n from s;
  return n;
end $$;

create or replace function app_auth.ott_issue(
  p_user uuid, p_kind text, p_hash bytea, p_ttl_seconds int, p_created_by uuid default null, p_redirect text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not exists (select 1 from app_auth.users where id = p_user and deleted_at is null) then
    raise exception 'user_not_found' using errcode = '22023';
  end if;
  update app_auth.one_time_tokens set superseded_at = now()
   where user_id = p_user and kind = p_kind and consumed_at is null and superseded_at is null;
  insert into app_auth.one_time_tokens (user_id, kind, token_hash, expires_at, created_by, redirect_to)
  values (p_user, p_kind, p_hash, now() + make_interval(secs => p_ttl_seconds), p_created_by, left(p_redirect, 500))
  returning id into v_id;
  return v_id;
end $$;

-- UMA instrucao atomica: 0 linhas = recusado (reuso, expirado, substituido, tipo errado, usuario banido/apagado)
create or replace function app_auth.ott_redeem(p_hash bytea, p_kind text default null)
returns table (o_user_id uuid, o_kind text, o_needs_completion boolean)
language plpgsql security definer set search_path = '' as $$
begin
  return query
  with t as (
    update app_auth.one_time_tokens ot set consumed_at = now()
      from app_auth.users u
     where ot.token_hash = p_hash and (p_kind is null or ot.kind = p_kind)
       and ot.consumed_at is null and ot.superseded_at is null and ot.expires_at > now()
       and u.id = ot.user_id and u.deleted_at is null and (u.banned_until is null or u.banned_until <= now())
    returning ot.user_id as uid, ot.kind as k, u.needs_completion as nc),
  c as (
    update app_auth.users uu set email_confirmed_at = coalesce(uu.email_confirmed_at, now())
      from t where uu.id = t.uid and t.k in ('invite', 'confirmation', 'recovery') returning 1)
  select t.uid, t.k, t.nc from t;
end $$;

-- troca de senha: invalida links pendentes (invite/recovery/confirmation) e as OUTRAS sessoes; zera needs_completion so se p_clear_needs
create or replace function app_auth.password_set(p_user uuid, p_hash text, p_keep_session uuid, p_clear_needs boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_hash is null or p_hash !~ '^\$(argon2id\$|2[aby]\$)' then raise exception 'invalid_password_hash' using errcode = '22023'; end if;
  update app_auth.users
     set password_hash = p_hash, password_changed_at = now(), failed_attempts = 0, locked_until = null,
         needs_completion = case when p_clear_needs then false else needs_completion end
   where id = p_user and deleted_at is null;
  if not found then raise exception 'user_not_found' using errcode = '22023'; end if;
  update app_auth.one_time_tokens set superseded_at = now()
   where user_id = p_user and consumed_at is null and superseded_at is null and kind in ('invite','recovery','confirmation');
  perform app_auth.revoke_sessions(p_user, p_keep_session, 'others', 'password_change');
  update app_auth.sessions set origin = 'password' where id = p_keep_session and user_id = p_user;
end $$;

-- ban_until null = desbanir. Banir revoga todas as sessoes (efeito imediato via pre_request).
create or replace function app_auth.user_ban(p_user uuid, p_until timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update app_auth.users set banned_until = p_until where id = p_user and deleted_at is null;
  if not found then raise exception 'user_not_found' using errcode = '22023'; end if;
  if p_until is not null and p_until > now() then
    perform app_auth.revoke_sessions(p_user, null, 'global', 'banned');
  end if;
end $$;

-- apagar = DELETE fisico (cascata: Users_Client e as 22 FKs; sessoes/tokens por FK)
create or replace function app_auth.user_delete(p_user uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  delete from app_auth.users where id = p_user;
  return found;
end $$;

-- o cliente so pode alterar full_name; qualquer outra chave (needs_completion, type_code, ...) e IGNORADA
create or replace function app_auth.profile_update(p_user uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v jsonb;
begin
  update app_auth.users
     set display_meta = display_meta || jsonb_strip_nulls(jsonb_build_object('full_name', left(p_data ->> 'full_name', 200)))
   where id = p_user and deleted_at is null returning display_meta into v;
  return v;
end $$;

create or replace function app_auth.audit_write(p_event text, p_user uuid, p_actor uuid, p_ip inet, p_ua text, p_details jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into app_auth.audit_log (event, user_id, actor_id, ip, ua, details)
  values (left(p_event, 80), p_user, p_actor, p_ip, left(p_ua, 400), coalesce(p_details, '{}'::jsonb)) $$;

-- manutencao (agendador do backend, E10): sessoes vencidas > 7 d, OTT vencidos > 7 d, auditoria > 90 d
create or replace function app_auth.purge_expired()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a int; b int; c int;
begin
  delete from app_auth.sessions where not_after < now() - interval '7 days' or revoked_at < now() - interval '7 days';
  get diagnostics a = row_count;
  delete from app_auth.one_time_tokens where expires_at < now() - interval '7 days' or consumed_at < now() - interval '7 days' or superseded_at < now() - interval '7 days';
  get diagnostics b = row_count;
  delete from app_auth.audit_log where at < now() - interval '90 days';
  get diagnostics c = row_count;
  return jsonb_build_object('sessions', a, 'ott', b, 'audit', c);
end $$;

-- 4. Hook do PostgREST (revogacao imediata) ----------------------------------------------------------
-- Resposta IDENTICA (errcode PT401, mesma mensagem) para: sem session_id, sessao inexistente, revogada,
-- vencida, de outro usuario, usuario banido/apagado. Nao devolve dado nenhum.
create or replace function app_auth_hooks.pre_request()
returns void language plpgsql security definer set search_path = '' as $$
declare v_claims jsonb; v_sid uuid; v_sub uuid;
begin
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  if v_claims is null or coalesce(v_claims ->> 'role', 'anon') <> 'authenticated' then
    return;                          -- anon / service_role (JWT interno de curta duracao): sem sessao
  end if;
  begin
    v_sid := (v_claims ->> 'session_id')::uuid;
    v_sub := (v_claims ->> 'sub')::uuid;
  exception when others then
    raise exception 'invalid_session' using errcode = 'PT401';
  end;
  if v_sid is null or v_sub is null or not app_auth.session_valid(v_sid, v_sub) then
    raise exception 'invalid_session' using errcode = 'PT401';
  end if;
end $$;

-- 5. Privilegios de execucao ---------------------------------------------------------------------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig, p.prorettype = 'trigger'::regtype as is_trigger, n.nspname
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('app_auth','app_auth_hooks') loop
    execute format('alter function %s owner to app_auth_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role, app_api', f.sig);
    if f.nspname = 'app_auth_hooks' then
      execute format('grant execute on function %s to anon, authenticated, service_role', f.sig);
    elsif not f.is_trigger then
      execute format('grant execute on function %s to app_api', f.sig);
    end if;
  end loop;
end $$;
-- funcoes FUTURAS nesses schemas nascem sem EXECUTE para PUBLIC
-- (o REVOKE de default privileges so remove o PUBLIC implicito se for GLOBAL para o papel; app_auth_owner nao possui nada
--  fora de app_auth. Funcoes criadas por `postgres` aqui: o laco acima as fecha; o teste T15 pega qualquer esquecimento.)
alter default privileges for role app_auth_owner revoke execute on functions from public;

-- 6. Camada de compatibilidade `auth.users` (VIEW so para postgres: testes/ferramentas legadas) ---------------------
-- O stack Supabase tem auth.users real; aqui a VIEW permite que backend/supabase/tests/search_locataires_invites.sql
-- (INSERT com instance_id/aud/role/raw_user_meta_data) rode SEM edicao nos dois stacks. Nenhum papel de API
-- tem privilegio nela (testado em pg_t2_t15_privilegios.sql). Funcoes novas NAO devem usa-la.
create or replace view auth.users with (security_invoker = true) as
select u.id, null::uuid as instance_id, 'authenticated'::text as aud, 'authenticated'::text as role, u.email,
       (u.raw_user_meta_data || jsonb_build_object('needs_completion', u.needs_completion)) as raw_user_meta_data,
       u.email_confirmed_at, u.banned_until, u.created_at, u.updated_at
  from app_auth.users u;
revoke all on auth.users from public, anon, authenticated, service_role, app_api;

create or replace function app_auth.compat_users_ins() returns trigger language plpgsql set search_path = '' as $$
begin
  insert into app_auth.users (id, email, raw_user_meta_data, needs_completion, email_confirmed_at, banned_until, created_at, updated_at)
  values (coalesce(new.id, gen_random_uuid()), lower(new.email),
          coalesce(new.raw_user_meta_data, '{}'::jsonb) - 'needs_completion',
          coalesce((new.raw_user_meta_data ->> 'needs_completion')::boolean, false),
          coalesce(new.email_confirmed_at, now()), new.banned_until, coalesce(new.created_at, now()), coalesce(new.updated_at, now()));
  return new;
end $$;
create or replace function app_auth.compat_users_upd() returns trigger language plpgsql set search_path = '' as $$
begin
  update app_auth.users set email = lower(new.email),
         raw_user_meta_data = coalesce(new.raw_user_meta_data, '{}'::jsonb) - 'needs_completion',
         needs_completion = coalesce((new.raw_user_meta_data ->> 'needs_completion')::boolean, needs_completion),
         email_confirmed_at = new.email_confirmed_at, banned_until = new.banned_until, updated_at = now()
   where id = old.id;
  return new;
end $$;
create or replace function app_auth.compat_users_del() returns trigger language plpgsql set search_path = '' as $$
begin delete from app_auth.users where id = old.id; return old; end $$;
drop trigger if exists compat_ins on auth.users; drop trigger if exists compat_upd on auth.users; drop trigger if exists compat_del on auth.users;
create trigger compat_ins instead of insert on auth.users for each row execute function app_auth.compat_users_ins();
create trigger compat_upd instead of update on auth.users for each row execute function app_auth.compat_users_upd();
create trigger compat_del instead of delete on auth.users for each row execute function app_auth.compat_users_del();
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'app_auth'::regnamespace and p.proname like 'compat\_%' loop
    execute format('alter function %s owner to app_auth_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role, app_api', f.sig);
  end loop;
end $$;

-- 7. Funcoes de public que citavam auth.users pelo NOME (estado final do dump: 2) ------------------------------------
-- Redefinidas a partir da propria definicao instalada (nenhuma migration editada): « needs_completion » passa a ser a
-- COLUNA app_auth.users.needs_completion (verdade do servidor) em vez de raw_user_meta_data. Falha em voz alta se sobrar
-- alguma referencia a auth.users.
do $$
declare d text; f record; n int := 0;
begin
  for f in select p.oid, p.proname from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prosrc ~ '(?<![_a-z])auth\.users' loop
    d := pg_get_functiondef(f.oid);
    d := regexp_replace(d, '\(au\.raw_user_meta_data\s*->>\s*''needs_completion''\)\s*is\s+distinct\s+from\s+''false''',
                        'au.needs_completion', 'gi');
    d := regexp_replace(d, '(?<![_a-z])auth\.users', 'app_auth.users', 'g');
    if d ~ 'raw_user_meta_data' then raise exception 'redefinicao de % incompleta (raw_user_meta_data restante)', f.proname; end if;
    execute d;
    n := n + 1;
  end loop;
  raise notice 'funcoes de public redefinidas: %', n;
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and prosrc ~ '(?<![_a-z])auth\.users') then
    raise exception 'ainda ha funcao em public citando auth.users';
  end if;
  if exists (select 1 from pg_policies where schemaname in ('public','storage')
              and (coalesce(qual,'') || coalesce(with_check,'')) ~ '(?<![_a-z])auth\.users') then
    raise exception 'ha politica RLS citando auth.users';
  end if;
end $$;
