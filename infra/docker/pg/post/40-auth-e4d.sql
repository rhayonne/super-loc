-- E4d (decisao de 30/11/2026) — IDEMPOTENTE. Roda como `postgres` DEPOIS de 10, 20 e 30. NAO e uma migration do Supabase
-- (o trilho Supabase legado continua criando o perfil no INSERT de auth.users).
--   1. Users_Client SO existe depois da confirmacao do e-mail (conta que se cadastra e nunca confirma nao deixa lixo
--      nem dispara o aviso `nouveau_proprietaire`). Os metadados do cadastro ficam em app_auth.users.raw_user_meta_data
--      (lista branca de signup_meta) ate la.
--   2. app_fn.purge_unconfirmed_accounts: remove contas NUNCA confirmadas e sem perfil, mais antigas que a janela.

-- 1. Perfil na confirmacao -----------------------------------------------------------------------------------------
-- Redefine a funcao de gatilho usada pelo trilho Supabase (mesmo nome: as ~150 migrations do replay nao sao editadas).
--   * IDEMPOTENTE: se o perfil ja existe (conta importada pela E5, reconfirmacao), NAO toca nele, nao duplica e nao
--     notifica — o `ON CONFLICT DO UPDATE` antigo reescrevia e-mail/nome/telefone; e o `ON CONFLICT DO NOTHING` sozinho
--     nao basta, pois o gatilho BEFORE INSERT de unicidade de telefone roda antes da arbitragem do conflito.
--   * Telefone de OUTRO locataire ativo: o gatilho levantaria 23505, o ott_redeem inteiro desfaria e o link nunca mais
--     serviria (conta travada). Aqui o perfil nasce SEM o telefone (o dono o preenche em « Mon Profil ») e um evento
--     `profile_phone_dropped` (sem o numero) vai para app_auth.audit_log. A resposta HTTP e a mesma de uma confirmacao
--     normal: nada revela que o numero pertence a outra conta. So vale para a transicao de confirmacao (UPDATE); num
--     INSERT ja confirmado (convite/administracao: quem cria esta presente) o 23505 segue como antes. Outro erro: voz alta.
--   * Papel privilegiado impossivel por metadata (auditoria 11/2026): so locataire/proprietaire; proprietaire nasce inativo.
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_type_code text;
  v_type_id   bigint;
  v_active    boolean;
  v_cn        text;
begin
  if exists (select 1 from public."Users_Client" c where c.id = new.id) then
    return new;
  end if;

  v_type_code := coalesce(new.raw_user_meta_data ->> 'type_code', 'locataire');
  if v_type_code not in ('locataire', 'proprietaire') then
    v_type_code := 'locataire';
  end if;
  select t.id into v_type_id from public."User_Types_Reference" t where t.code = v_type_code;
  if v_type_id is null then
    select t.id into v_type_id from public."User_Types_Reference" t where t.code = 'locataire';
    v_type_code := 'locataire';
  end if;
  v_active := (v_type_code <> 'proprietaire');

  begin
    insert into public."Users_Client" (id, email, full_name, phone, age, date_of_birth, type_user_id, active)
    values (new.id, new.email, new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'phone',
            (new.raw_user_meta_data ->> 'age')::int, (new.raw_user_meta_data ->> 'date_of_birth')::date,
            v_type_id, v_active)
    on conflict (id) do nothing;
  exception when unique_violation then
    get stacked diagnostics v_cn = constraint_name;
    -- so na CONFIRMACAO (UPDATE: o dono nao tem como corrigir nada naquele instante). No INSERT ja confirmado (convite,
    -- administracao) quem cria esta presente e o erro 23505 continua a ser a resposta (PhoneAlreadyUsed no backend).
    if tg_op <> 'UPDATE' or v_cn is distinct from 'users_client_phone_unique_locataire' then raise; end if;
    insert into public."Users_Client" (id, email, full_name, phone, age, date_of_birth, type_user_id, active)
    values (new.id, new.email, new.raw_user_meta_data ->> 'full_name', null,
            (new.raw_user_meta_data ->> 'age')::int, (new.raw_user_meta_data ->> 'date_of_birth')::date,
            v_type_id, v_active)
    on conflict (id) do nothing;
    insert into app_auth.audit_log (event, user_id, details)
    values ('profile_phone_dropped', new.id, jsonb_build_object('reason', 'phone_in_use'));
  end;
  return new;
end $$;

revoke all on function public.handle_new_auth_user() from public, anon, authenticated, service_role;

-- Dois gatilhos (ambos tgenabled='O': a restauracao do dump roda sob `replica` e nao pode dispara-los):
--   * INSERT ja confirmado: convite, criacao por administrador, importacao, view de compatibilidade auth.users;
--   * UPDATE da confirmacao NULL -> NOT NULL: o ott_redeem (invite / confirmation / recovery).
drop trigger if exists on_auth_user_created   on app_auth.users;
drop trigger if exists on_auth_user_confirmed on app_auth.users;
create trigger on_auth_user_created after insert on app_auth.users
  for each row when (new.email_confirmed_at is not null) execute function public.handle_new_auth_user();
create trigger on_auth_user_confirmed after update of email_confirmed_at on app_auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.handle_new_auth_user();

-- 2. Purga de contas nunca confirmadas -----------------------------------------------------------------------------
-- O dono das funcoes de app_fn (app_fn_owner, NOLOGIN) ganha o MINIMO em app_auth, por coluna: ler o necessario para
-- decidir, DELETE em users/audit_log (sessoes, refresh tokens e links caem por FK em cascata — os gatilhos de RI rodam
-- como dono da tabela). Nenhum INSERT/UPDATE; nada em sessions/refresh_tokens; token_hash ilegivel.
grant usage on schema app_auth to app_fn_owner;
grant select (id, email_confirmed_at, password_hash, created_at) on app_auth.users to app_fn_owner;
grant delete on app_auth.users to app_fn_owner;
grant select (user_id) on app_auth.audit_log to app_fn_owner;
grant delete on app_auth.audit_log to app_fn_owner;
grant select (user_id, consumed_at, superseded_at, expires_at) on app_auth.one_time_tokens to app_fn_owner;

-- Devolve SO a contagem (nunca ids/e-mails). Criterios (todos): e-mail NUNCA confirmado, SEM senha, criada ha mais de
-- p_older_than, SEM perfil em Users_Client (um perfil arrastaria dados de negocio pelo CASCADE: nao se toca), e SEM link
-- de uso unico ainda valido (quem acabou de pedir um novo link nao e purgado). Contas confirmadas, convidadas
-- (confirmadas, mesmo sem ativar: EDL as referencia) e importadas NUNCA entram. Janela minima de 1 dia (o link de
-- ativacao vale 24 h) e lote de 1..1000, validados AQUI (o servico Java tambem valida; o banco nao confia nele).
-- Concorrencia: o DELETE re-avalia `email_confirmed_at is null` sob o lock da linha — um resgate simultaneo ou ganha
-- (a linha e pulada) ou perde (0 linhas, falha limpa).
create or replace function app_fn.purge_unconfirmed_accounts(p_older_than interval, p_limit integer default 500)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 500), 1), 1000);
  v_n     integer;
begin
  if p_older_than is null or p_older_than < interval '1 day' then
    raise exception 'purge_window_too_short' using errcode = '22023';
  end if;
  with victims as (
    select u.id
      from app_auth.users u
     where u.email_confirmed_at is null and u.password_hash is null
       and u.created_at < now() - p_older_than
       and not exists (select 1 from public."Users_Client" c where c.id = u.id)
       and not exists (select 1 from app_auth.one_time_tokens t
                        where t.user_id = u.id and t.consumed_at is null and t.superseded_at is null and t.expires_at > now())
     order by u.created_at, u.id
     limit v_limit),
  gone as (
    delete from app_auth.users u using victims v
     where u.id = v.id and u.email_confirmed_at is null and u.password_hash is null
    returning u.id),
  trail as (
    delete from app_auth.audit_log a where a.user_id in (select id from gone) returning 1)
  select count(*)::integer into v_n from gone;
  return v_n;
end $$;

-- 3. Privilegios das funcoes de app_fn (mesma regra do fim de 20-app-fn.sql, para a funcao nova) ----------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'app_fn'::regnamespace loop
    execute format('alter function %s owner to app_fn_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to app_api', f.sig);
  end loop;
end $$;
