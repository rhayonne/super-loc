-- T23 (E4d): app_fn.purge_unconfirmed_accounts — purga de contas NUNCA confirmadas. Adverso: o que NAO pode ser tocado.
-- Chamada COMO app_api (papel real do backend). Tudo revertido (ROLLBACK).
begin;
create function pg_temp.h(t text) returns bytea language sql as $$ select sha256(convert_to(t, 'UTF8')) $$;
create function pg_temp.api_signup(p_email text, p_meta jsonb default '{}') returns table (o_user_id uuid, o_status text)
language plpgsql as $f$
begin
  set local role app_api;
  return query select * from app_auth.signup_pending(p_email, p_meta);
  reset role;
exception when others then reset role; raise;
end $f$;
create function pg_temp.purge(p_older interval, p_limit int default 500) returns int language plpgsql as $f$
declare n int;
begin
  set local role app_api;
  select app_fn.purge_unconfirmed_accounts(p_older, p_limit) into n;
  reset role;
  return n;
exception when others then reset role; raise;
end $f$;
create function pg_temp.existe(p_id uuid) returns boolean language sql as $$ select exists (select 1 from app_auth.users where id = p_id) $$;
-- conta pendente com 10 dias, sessao limitada + refresh token + links + auditoria
create function pg_temp.pendente_velha(p_tag text, p_dias int default 10) returns uuid language plpgsql as $f$
declare r record; sid uuid;
begin
  select * into r from pg_temp.api_signup(format('zz.t23.%s@habitafrance.test', p_tag), '{"full_name":"Pendente"}');
  update app_auth.users set created_at = now() - make_interval(days => p_dias) where id = r.o_user_id;
  set local role app_api;
  sid := app_auth.session_create(r.o_user_id, 'confirmation', 1800, pg_temp.h('rt-' || p_tag), 'ua', null);
  perform app_auth.ott_issue(r.o_user_id, 'confirmation', pg_temp.h('ott-' || p_tag), 3600, null, null);
  perform app_auth.audit_write('signup', r.o_user_id, null, null, 'ua', '{}'::jsonb);
  reset role;
  update app_auth.one_time_tokens set expires_at = now() - interval '1 hour' where user_id = r.o_user_id;   -- link ja vencido
  return r.o_user_id;
end $f$;

do $t$
declare
  failures text[] := '{}';
  hash text := '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g';
  semsenha uuid; confirmada uuid; importada uuid; convidada uuid; nova uuid; velha uuid; velha2 uuid; ativa uuid; comperfil uuid; comsenha uuid;
  n1 int; n2 int; n3 int; r record; role_name text; priv text;
begin
  -- contas que NUNCA podem ser tocadas (todas com 30 dias)
  confirmada := app_auth.create_user('zz.t23.conf@habitafrance.test', hash, '{"full_name":"Confirmada"}', false, true);
  importada  := app_auth.create_user('zz.t23.imp@habitafrance.test', '$2a$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ0123456', '{}', false, true);
  convidada  := app_auth.create_user('zz.t23.inv@habitafrance.test', hash, '{"full_name":"Convidada"}', true, true);   -- needs_completion, nunca ativou
  update app_auth.users set created_at = now() - interval '30 days' where id in (confirmada, importada, convidada);
  -- confirmou o e-mail mas ainda nao criou a senha (sessao limitada em curso), sem perfil (apagado so para isolar o criterio)
  select o_user_id into semsenha from pg_temp.api_signup('zz.t23.semsenha@habitafrance.test');
  update app_auth.users set email_confirmed_at = now(), created_at = now() - interval '30 days' where id = semsenha;
  delete from public."Users_Client" where id = semsenha;
  -- recem-cadastrada pendente (nova) e pendente velha (10 dias, sem link valido)
  select o_user_id into nova from pg_temp.api_signup('zz.t23.nova@habitafrance.test');
  velha := pg_temp.pendente_velha('velha');
  -- pendente velha COM link valido (pediu novo link agora): nao e purgada
  ativa := pg_temp.pendente_velha('ativa');
  set local role app_api; perform app_auth.ott_issue(ativa, 'confirmation', pg_temp.h('ott-ativa-novo'), 3600, null, null); reset role;
  -- legado (antes da E4d): pendente velha COM perfil -> nao se arrasta dado de negocio
  comperfil := app_auth.create_user('zz.t23.perfil@habitafrance.test', hash, '{}', false, true);
  update app_auth.users set email_confirmed_at = null, password_hash = null, created_at = now() - interval '10 days' where id = comperfil;
  -- invariante defensiva: pendente velha COM hash (nao deveria existir) tambem nao
  comsenha := app_auth.create_user('zz.t23.hash@habitafrance.test', hash, '{}', false, true);
  update app_auth.users set email_confirmed_at = null, created_at = now() - interval '10 days' where id = comsenha;
  delete from public."Users_Client" where id = comsenha;

  -- T23a: janela recente / invalida e recusada NO BANCO (nao so no Java) e nada e tocado
  foreach priv in array array['0 seconds', '1 hour', '23 hours', '-5 days'] loop
    begin perform pg_temp.purge(priv::interval); failures := failures || format('T23a janela « %s » aceita', priv);
    exception when sqlstate '22023' then null; end;
  end loop;
  begin perform pg_temp.purge(null); failures := failures || text 'T23a2 janela nula aceita'; exception when sqlstate '22023' then null; end;
  if not (pg_temp.existe(velha) and pg_temp.existe(nova)) then failures := failures || text 'T23a3 janela invalida apagou conta'; end if;

  -- T23b: purga de 7 dias — so a pendente velha sem link valido, sem perfil e sem senha
  n1 := pg_temp.purge(interval '7 days');
  if n1 < 1 then failures := failures || format('T23b1 nada purgado (n=%s)', n1); end if;
  if pg_temp.existe(velha) then failures := failures || text 'T23b2 pendente antiga NAO foi removida'; end if;
  if exists (select 1 from app_auth.sessions where user_id = velha) then failures := failures || text 'T23b3 sessao da conta purgada sobrou'; end if;
  if exists (select 1 from app_auth.refresh_tokens rt where not exists (select 1 from app_auth.sessions s where s.id = rt.session_id)) then
    failures := failures || text 'T23b4 refresh token orfao'; end if;
  if exists (select 1 from app_auth.one_time_tokens where user_id = velha) then failures := failures || text 'T23b5 link da conta purgada sobrou'; end if;
  if exists (select 1 from app_auth.audit_log where user_id = velha) then failures := failures || text 'T23b6 auditoria da conta purgada sobrou'; end if;
  foreach role_name in array array['confirmada','importada','convidada','semsenha','nova','ativa','comperfil','comsenha'] loop
    if not pg_temp.existe(case role_name when 'confirmada' then confirmada when 'importada' then importada when 'convidada' then convidada when 'semsenha' then semsenha
                                         when 'nova' then nova when 'ativa' then ativa when 'comperfil' then comperfil else comsenha end) then
      failures := failures || format('T23c conta « %s » foi removida (nao podia)', role_name); end if;
  end loop;
  if (select count(*) from public."Users_Client" where id in (confirmada, importada, convidada)) <> 3 then
    failures := failures || text 'T23c2 perfil de conta confirmada sumiu'; end if;
  if not exists (select 1 from app_auth.sessions where user_id = ativa) or not exists (select 1 from app_auth.audit_log where user_id = ativa) then
    failures := failures || text 'T23c3 dados da conta protegida (link valido) foram mexidos'; end if;

  -- T23d: idempotente (o lote de 500 ja levou tudo o que era elegivel; a 2a chamada nao acha nada e nao erra)
  n2 := pg_temp.purge(interval '7 days');
  if n2 <> 0 then failures := failures || format('T23d 2a chamada devolveu %s (esperado 0)', n2); end if;

  -- T23e: lote limitado — 3 pendentes velhas, p_limit = 2 remove EXATAMENTE 2 (sem tocar as protegidas); a proxima remove o resto
  perform pg_temp.purge(interval '7 days', 1000);                    -- limpa qualquer outra pendente do ambiente
  velha := pg_temp.pendente_velha('lote1', 12); velha2 := pg_temp.pendente_velha('lote2', 11);
  n3 := (select count(*) from app_auth.users where email_confirmed_at is null and password_hash is null and created_at < now() - interval '7 days'
            and not exists (select 1 from public."Users_Client" c where c.id = app_auth.users.id)
            and not exists (select 1 from app_auth.one_time_tokens t where t.user_id = app_auth.users.id and t.consumed_at is null
                              and t.superseded_at is null and t.expires_at > now()));
  if n3 <> 2 then failures := failures || format('T23e0 preparo: %s elegiveis (esperado 2)', n3); end if;
  if pg_temp.purge(interval '7 days', 1) <> 1 then failures := failures || text 'T23e1 p_limit=1 nao removeu exatamente 1'; end if;
  if pg_temp.purge(interval '7 days', 0) <> 1 then failures := failures || text 'T23e2 p_limit=0 deveria virar 1'; end if;
  if pg_temp.existe(velha) or pg_temp.existe(velha2) then failures := failures || text 'T23e3 sobrou pendente elegivel'; end if;
  if pg_temp.purge(interval '7 days', 1000000) <> 0 then failures := failures || text 'T23e4 limite enorme mal tratado'; end if;

  -- T23f: depois da purga o mesmo e-mail se cadastra de novo como conta NOVA e a resposta nao muda (nenhuma existencia vaza)
  select * into r from pg_temp.api_signup('zz.t23.velha@habitafrance.test');
  if r.o_status is distinct from 'created' then failures := failures || format('T23f1 recadastro apos purga = %s', r.o_status); end if;
  select * into r from pg_temp.api_signup('zz.t23.conf@habitafrance.test');
  if r.o_status is distinct from 'existing' then failures := failures || text 'T23f2 conta confirmada deixou de ser « existing »'; end if;
  if (select prorettype::regtype::text from pg_proc where oid = 'app_fn.purge_unconfirmed_accounts(interval,integer)'::regprocedure) <> 'integer' then
    failures := failures || text 'T23f3 a funcao nao devolve so um inteiro'; end if;

  -- T23g: privilegios — so app_api executa; ninguem mais; dono sem excesso em app_auth
  foreach role_name in array array['anon','authenticated','service_role','authenticator','public'] loop
    if has_function_privilege(role_name, 'app_fn.purge_unconfirmed_accounts(interval,integer)', 'execute') then
      failures := failures || format('T23g1 %s executa a purga', role_name); end if;
  end loop;
  if not has_function_privilege('app_api', 'app_fn.purge_unconfirmed_accounts(interval,integer)', 'execute') then failures := failures || text 'T23g2 app_api nao executa'; end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop
    begin
      execute format('set local role %I', role_name);
      perform app_fn.purge_unconfirmed_accounts(interval '7 days', 10);
      reset role; failures := failures || format('T23g3 %s conseguiu chamar a purga', role_name);
    exception when insufficient_privilege then reset role; end;
  end loop;
  if (select pg_get_userbyid(proowner) from pg_proc where oid = 'app_fn.purge_unconfirmed_accounts(interval,integer)'::regprocedure) <> 'app_fn_owner' then
    failures := failures || text 'T23g4 dono errado'; end if;
  foreach priv in array array['insert','update','truncate','references','trigger'] loop
    if has_table_privilege('app_fn_owner', 'app_auth.users', priv) or has_table_privilege('app_fn_owner', 'app_auth.audit_log', priv) then
      failures := failures || format('T23g5 app_fn_owner tem %s em app_auth.users/audit_log', priv); end if;
  end loop;
  foreach role_name in array array['sessions','refresh_tokens','one_time_tokens'] loop
    foreach priv in array array['insert','update','delete','truncate'] loop
      if has_table_privilege('app_fn_owner', 'app_auth.' || role_name, priv) then failures := failures || format('T23g6 app_fn_owner tem %s em %s', priv, role_name); end if;
    end loop;
  end loop;
  if has_column_privilege('app_fn_owner', 'app_auth.one_time_tokens', 'token_hash', 'select')
     or has_column_privilege('app_fn_owner', 'app_auth.users', 'raw_user_meta_data', 'select')
     or has_column_privilege('app_fn_owner', 'app_auth.users', 'email', 'select') then
    failures := failures || text 'T23g7 app_fn_owner le segredo/dado pessoal de app_auth'; end if;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t23 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t23 : OK (T23a-g)';
end $t$;
rollback;
