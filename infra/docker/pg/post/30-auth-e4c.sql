-- E4c (decisoes de seguranca de 30/11/2026) — IDEMPOTENTE. Roda como `postgres` DEPOIS de 10-app-auth.sql e 20-app-fn.sql.
-- NAO e uma migration do Supabase. Aqui: a SENHA so existe depois de confirmar o e-mail.
--   * signup_pending: cadastro publico so com e-mail (+ metadata da lista branca): conta nasce SEM hash e SEM confirmacao;
--   * session_valid_setup: valida tambem a sessao LIMITADA (origin='confirmation'), que session_valid (10) NAO aceita;
--   * password_first_set: define a PRIMEIRA senha, uma unica vez, so com sessao limitada valida e e-mail confirmado;
--   * novo tipo de link de uso unico: login_unlock (teto de falhas por conta: o dono prova a caixa de e-mail).

-- 1. Tipo de link novo ------------------------------------------------------------------------------------------
do $$ begin
  alter table app_auth.one_time_tokens drop constraint if exists one_time_tokens_kind_check;
  alter table app_auth.one_time_tokens add constraint one_time_tokens_kind_check
    check (kind in ('invite', 'recovery', 'confirmation', 'login_unlock'));
end $$;

-- 2. Estado herdado da E4b: conta NAO confirmada com senha escolhida por quem a cadastrou. Ninguem pode entrar com
--    uma senha escolhida por outra pessoa: o hash e apagado (o dono define a sua depois de confirmar). Convites e
--    contas importadas ja nascem confirmados (0 linhas afetadas); idempotente.
update app_auth.users set password_hash = null, password_changed_at = null
 where email_confirmed_at is null and password_hash is not null;

-- 3. Funcoes -----------------------------------------------------------------------------------------------------
-- status: 'created' (conta nova, link a enviar) · 'pending' (existe SEM senha: reemitir o link; o anterior morre) ·
--         'existing' (tem senha, ou banida/apagada: so o aviso « vous avez déjà un compte », SEM link)
create or replace function app_auth.signup_pending(p_email text, p_meta jsonb default '{}'::jsonb)
returns table (o_user_id uuid, o_status text)
language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(btrim(p_email));
  v_id    uuid := gen_random_uuid();
  v_cn    text;
  r       record;
begin
  if v_email is null or length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_email' using errcode = '22023';
  end if;
  p_meta := coalesce(p_meta, '{}'::jsonb);
  for i in 1..2 loop
    select u.id, u.password_hash, u.banned_until, u.deleted_at into r from app_auth.users u where u.email = v_email;
    if found then
      return query select r.id, case when r.password_hash is null and r.deleted_at is null
                                      and (r.banned_until is null or r.banned_until <= now())
                                     then 'pending' else 'existing' end;
      return;
    end if;
    begin
      insert into app_auth.users (id, email, password_hash, password_changed_at, email_confirmed_at, needs_completion,
                                  raw_user_meta_data, display_meta)
      values (v_id, v_email, null, null, null, false, app_auth.signup_meta(p_meta),
              jsonb_strip_nulls(jsonb_build_object('full_name', left(p_meta ->> 'full_name', 200))));
      return query select v_id, 'created'::text;
      return;
    exception when unique_violation then
      get stacked diagnostics v_cn = constraint_name;
      if v_cn is distinct from 'users_email_key' then raise; end if;   -- ex.: telefone (gatilho de Users_Client)
      -- corrida: outra transacao criou o mesmo e-mail agora -> tenta ler de novo
    end;
  end loop;
  return query select null::uuid, 'existing'::text;
end $$;

create or replace function app_auth.session_valid_setup(p_session uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app_auth.sessions s join app_auth.users u on u.id = s.user_id
                  where s.id = p_session and s.user_id = p_user and s.revoked_at is null and s.not_after > now()
                    and u.deleted_at is null and (u.banned_until is null or u.banned_until <= now())) $$;

-- Primeira senha: ATOMICA e unica (`where password_hash is null`). Exige a sessao LIMITADA do proprio usuario, ainda
-- valida, e o e-mail ja confirmado (o /redeem confirma). Depois: nenhum link pendente e NENHUMA sessao (a limitada tambem
-- morre; o backend abre uma sessao normal nova).
create or replace function app_auth.password_first_set(p_user uuid, p_session uuid, p_hash text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_locked uuid;
begin
  if p_hash is null or p_hash !~ '^\$(argon2id\$|2[aby]\$)' then raise exception 'invalid_password_hash' using errcode = '22023'; end if;
  select u.id into v_locked
    from app_auth.users u join app_auth.sessions s on s.user_id = u.id
   where u.id = p_user and s.id = p_session and s.origin = 'confirmation' and s.revoked_at is null and s.not_after > now()
     and u.email_confirmed_at is not null and u.password_hash is null
     and u.deleted_at is null and (u.banned_until is null or u.banned_until <= now())
     for update of u;
  if not found then return false; end if;
  update app_auth.users set password_hash = p_hash, password_changed_at = now(), failed_attempts = 0, locked_until = null
   where id = p_user and password_hash is null;
  if not found then return false; end if;
  update app_auth.one_time_tokens set superseded_at = now()
   where user_id = p_user and consumed_at is null and superseded_at is null;
  perform app_auth.revoke_sessions(p_user, null, 'global', 'password_first_set');
  return true;
end $$;

-- 4. Privilegios (mesma regra do fim de 10-app-auth.sql, para as funcoes novas) ----------------------------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig, p.prorettype = 'trigger'::regtype as is_trigger
             from pg_proc p where p.pronamespace = 'app_auth'::regnamespace loop
    execute format('alter function %s owner to app_auth_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role, app_api', f.sig);
    if not f.is_trigger then
      execute format('grant execute on function %s to app_api', f.sig);
    end if;
  end loop;
end $$;
