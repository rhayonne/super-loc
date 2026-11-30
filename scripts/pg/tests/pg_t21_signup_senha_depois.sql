-- T21 (E4c, decisao 30/11): a senha so existe DEPOIS de confirmar o e-mail; sessao de confirmacao LIMITADA.
-- Funcoes chamadas COMO app_api (papel real do backend). Tudo revertido (ROLLBACK).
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
create function pg_temp.tcode(p_id uuid) returns text language sql as $$
  select t.code from public."Users_Client" u join public."User_Types_Reference" t on t.id = u.type_user_id where u.id = p_id $$;

do $t$
declare
  failures text[] := '{}';
  r record; u uuid; u2 uuid; sid uuid; sid2 uuid; ok boolean; n int; v text; claims text;
  hash text := '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g';
begin
  -- T21a: conta nova nasce SEM senha e SEM confirmacao (nenhum hash escolhido por quem cadastrou)
  select * into r from pg_temp.api_signup('ZZ.T21.A@habitafrance.test', '{"full_name":"Zz A","type_code":"proprietaire"}');
  u := r.o_user_id;
  if r.o_status is distinct from 'created' then failures := failures || format('T21a1 status %s != created', r.o_status); end if;
  if (select password_hash from app_auth.users where id = u) is not null then failures := failures || text 'T21a2 conta nova ja tem hash'; end if;
  if (select email_confirmed_at from app_auth.users where id = u) is not null then failures := failures || text 'T21a3 conta nova ja confirmada'; end if;
  -- E4d: o perfil so nasce na confirmacao (T22); o signup guarda o tipo pedido em app_auth.users e nao cria Users_Client
  if exists (select 1 from public."Users_Client" where id = u) then failures := failures || text 'T21a4 perfil criado antes da confirmacao'; end if;
  if (select raw_user_meta_data ->> 'type_code' from app_auth.users where id = u) is distinct from 'proprietaire' then
    failures := failures || text 'T21a5 metadata de cadastro (proprietaire) nao guardada'; end if;

  -- T21b: type_code hostil -> locataire (lista branca igual a de create_user)
  foreach v in array array['super_admin','admin_groupe','SUPER_ADMIN',' super_admin',''] loop
    select * into r from pg_temp.api_signup(format('zz.t21.b%s@habitafrance.test', md5(v)),
        jsonb_build_object('type_code', v, 'type_user_id', 1, 'active', true, 'needs_completion', true, 'entreprise_id', 1));
    update app_auth.users set email_confirmed_at = now() where id = r.o_user_id;      -- E4d: perfil so na confirmacao
    if pg_temp.tcode(r.o_user_id) is distinct from 'locataire' then failures := failures || format('T21b « %s » virou %s', v, pg_temp.tcode(r.o_user_id)); end if;
    if (select needs_completion from app_auth.users where id = r.o_user_id) then failures := failures || text 'T21b2 needs_completion veio do metadata'; end if;
  end loop;

  -- T21c: segundo cadastro do mesmo e-mail (caixa diferente) = 'pending', mesmo id, nenhuma troca de dado
  select * into r from pg_temp.api_signup('zz.t21.a@HABITAFRANCE.test', '{"full_name":"Intruso","type_code":"locataire"}');
  if r.o_status is distinct from 'pending' or r.o_user_id is distinct from u then failures := failures || text 'T21c1 re-signup nao devolveu pending/mesmo id'; end if;
  if (select display_meta ->> 'full_name' from app_auth.users where id = u) <> 'Zz A' then failures := failures || text 'T21c2 re-signup sobrescreveu o metadata'; end if;

  -- T21d: e-mail invalido
  begin perform * from pg_temp.api_signup('nao-e-email'); failures := failures || text 'T21d e-mail invalido aceito';
  exception when sqlstate '22023' then null; end;

  -- T21e: sessao LIMITADA (origin confirmation) nao vale para PostgREST/backend; vale so para o escopo de senha
  set local role app_api;
  sid := app_auth.session_create(u, 'confirmation', 1800, pg_temp.h('rt-1'), 'ua', null);
  reset role;
  if app_auth.session_valid(sid, u) then failures := failures || text 'T21e1 session_valid aceita sessao de confirmacao'; end if;
  if not app_auth.session_valid_setup(sid, u) then failures := failures || text 'T21e2 session_valid_setup recusa sessao de confirmacao'; end if;
  claims := json_build_object('sub', u, 'role', 'authenticated', 'session_id', sid)::text;
  perform set_config('request.jwt.claims', claims, true);
  begin perform app_auth_hooks.pre_request(); failures := failures || text 'T21e3 pre_request deixou a sessao limitada passar para o PostgREST';
  exception when sqlstate 'PT401' then null; end;
  set local role app_api;
  sid2 := app_auth.session_create(u, 'password', 900, pg_temp.h('rt-2'), 'ua', null);
  reset role;
  if app_auth.session_valid_setup(sid2, u) is not true then failures := failures || text 'T21e4 session_valid_setup recusa sessao normal'; end if;
  if app_auth.session_valid(sid2, u) is not true then failures := failures || text 'T21e5 session_valid recusa sessao normal'; end if;
  -- refresh preserva a origem (continua limitada)
  set local role app_api;
  select * into r from app_auth.refresh_rotate(pg_temp.h('rt-1'), pg_temp.h('rt-1b'), 10);
  reset role;
  if r.o_status <> 'ok' or r.o_origin <> 'confirmation' then failures := failures || text 'T21e6 refresh nao preservou a origem limitada'; end if;
  perform app_auth.revoke_sessions(u, null, 'global', 'teste');

  -- T21f: password_first_set — so com sessao de confirmacao valida, e-mail confirmado, conta SEM hash; uma vez so
  set local role app_api;
  sid := app_auth.session_create(u, 'confirmation', 1800, pg_temp.h('rt-3'), 'ua', null);
  ok := app_auth.password_first_set(u, sid, hash);
  reset role;
  if ok then failures := failures || text 'T21f1 definiu senha com e-mail NAO confirmado'; end if;
  update app_auth.users set email_confirmed_at = now() where id = u;     -- o /redeem faria isto
  set local role app_api;
  ok := app_auth.password_first_set(u, sid2, hash);                       -- sessao 'password' (nao limitada)
  reset role;
  if ok then failures := failures || text 'T21f2 sessao normal definiu a primeira senha'; end if;
  set local role app_api;
  perform app_auth.ott_issue(u, 'confirmation', pg_temp.h('c-1'), 3600, null, null);
  perform app_auth.ott_issue(u, 'recovery', pg_temp.h('r-1'), 3600, null, null);
  begin perform app_auth.password_first_set(u, sid, 'senha-em-claro'); failures := failures || text 'T21f3 hash em claro aceito';
  exception when sqlstate '22023' then null; end;
  ok := app_auth.password_first_set(u, sid, hash);
  reset role;
  if ok is not true then failures := failures || text 'T21f4 sessao de confirmacao valida nao definiu a senha'; end if;
  if (select password_hash from app_auth.users where id = u) is distinct from hash then failures := failures || text 'T21f5 hash nao gravado'; end if;
  if exists (select 1 from app_auth.sessions where user_id = u and revoked_at is null) then failures := failures || text 'T21f6 sessao sobrou depois da senha (limitada ou outra)'; end if;
  if exists (select 1 from app_auth.one_time_tokens where user_id = u and consumed_at is null and superseded_at is null) then
    failures := failures || text 'T21f7 link pendente sobrou depois da senha'; end if;
  -- segunda vez (ex.: link antigo/replay, sessao nova de confirmacao): recusado, hash intacto
  set local role app_api;
  sid := app_auth.session_create(u, 'confirmation', 1800, pg_temp.h('rt-4'), 'ua', null);
  ok := app_auth.password_first_set(u, sid, '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$b3V0cm9oYXNoYWFhYWFhYWFhYWFhYWFhYWFhYWFh');
  reset role;
  if ok then failures := failures || text 'T21f8 sobrescreveu uma senha ja definida'; end if;
  if (select password_hash from app_auth.users where id = u) is distinct from hash then failures := failures || text 'T21f9 hash alterado na 2a tentativa'; end if;
  -- sessao de OUTRO usuario nao serve
  select * into r from pg_temp.api_signup('zz.t21.other@habitafrance.test');
  u2 := r.o_user_id;
  update app_auth.users set email_confirmed_at = now() where id = u2;
  set local role app_api;
  ok := app_auth.password_first_set(u2, sid, hash);
  reset role;
  if ok then failures := failures || text 'T21f10 sessao de outro usuario definiu a senha'; end if;
  if (select password_hash from app_auth.users where id = u2) is not null then failures := failures || text 'T21f11 conta alheia ganhou hash'; end if;

  -- T21g: estados do signup depois da senha: conta com hash = 'existing' (sem link); confirmada SEM hash = 'pending'
  select * into r from pg_temp.api_signup('zz.t21.a@habitafrance.test');
  if r.o_status is distinct from 'existing' then failures := failures || format('T21g1 conta com senha deu %s', r.o_status); end if;
  select * into r from pg_temp.api_signup('zz.t21.other@habitafrance.test');
  if r.o_status is distinct from 'pending' then failures := failures || format('T21g2 confirmada sem senha deu %s', r.o_status); end if;
  update app_auth.users set banned_until = now() + interval '1 day' where id = u2;
  select * into r from pg_temp.api_signup('zz.t21.other@habitafrance.test');
  if r.o_status is distinct from 'existing' then failures := failures || format('T21g3 conta banida deu %s (nao pode ganhar link)', r.o_status); end if;

  -- T21h (E4d): o cadastro NAO consulta mais o telefone (nao ha perfil ate confirmar) -> nenhum oraculo de telefone no
  -- signup; o conflito e tratado na confirmacao (T22g)
  update public."Users_Client" set phone = '+33611223344' where id = u2;
  begin
    perform * from pg_temp.api_signup('zz.t21.fone@habitafrance.test', '{"phone":"+33 6 11 22 33 44"}');
  exception when unique_violation then failures := failures || text 'T21h signup revelou telefone ja usado';
  end;

  -- T21i: tipo de link novo + privilegios
  set local role app_api;
  perform app_auth.ott_issue(u, 'login_unlock', pg_temp.h('lu-1'), 3600, null, null);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('lu-1'), 'login_unlock');
  reset role;
  if n <> 1 then failures := failures || text 'T21i1 login_unlock nao e resgatavel'; end if;
  foreach v in array array['anon','authenticated','service_role'] loop
    if has_function_privilege(v, 'app_auth.signup_pending(text,jsonb)', 'execute')
       or has_function_privilege(v, 'app_auth.password_first_set(uuid,uuid,text)', 'execute')
       or has_function_privilege(v, 'app_auth.session_valid_setup(uuid,uuid)', 'execute') then
      failures := failures || format('T21i2 %s executa funcao de auth', v); end if;
  end loop;
  if has_function_privilege('public', 'app_auth.signup_pending(text,jsonb)', 'execute') then failures := failures || text 'T21i3 PUBLIC executa signup_pending'; end if;

  -- T21i4: password_set (troca por recuperacao/convite) tambem mata o link de CONFIRMACAO pendente
  select * into r from pg_temp.api_signup('zz.t21.conf@habitafrance.test');
  u2 := r.o_user_id;
  update app_auth.users set email_confirmed_at = now() where id = u2;
  set local role app_api;
  perform app_auth.ott_issue(u2, 'confirmation', pg_temp.h('conf-old'), 3600, null, null);
  perform app_auth.password_set(u2, hash, null, false);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('conf-old'), 'confirmation');
  reset role;
  if n <> 0 then failures := failures || text 'T21i4 link de confirmacao sobreviveu a uma troca de senha'; end if;

  -- T21j: invariante — nenhuma conta nao confirmada tem senha (estado E4b: hash escolhido por quem cadastrou)
  select count(*) into n from app_auth.users where email_confirmed_at is null and password_hash is not null;
  if n <> 0 then failures := failures || format('T21j %s conta(s) nao confirmada(s) com hash', n); end if;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t21 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t21 : OK (T21a-j)';
end $t$;
rollback;
