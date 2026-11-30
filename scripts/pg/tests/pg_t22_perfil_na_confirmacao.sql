-- T22 (E4d, decisao 30/11): Users_Client SO existe depois da confirmacao do e-mail. Tudo revertido (ROLLBACK).
-- Funcoes chamadas COMO app_api (papel real do backend); o transitorio NULL -> NOT NULL de email_confirmed_at
-- vem do ott_redeem (o /redeem) e nao de um UPDATE manual (exceto onde dito).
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
-- Resgata um link de confirmacao novo como o backend (ott_issue + ott_redeem). Devolve nº de linhas do resgate.
create function pg_temp.confirma(p_user uuid, p_tag text) returns int language plpgsql as $f$
declare n int;
begin
  set local role app_api;
  perform app_auth.ott_issue(p_user, 'confirmation', pg_temp.h(p_tag), 3600, null, null);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h(p_tag), 'confirmation');
  reset role;
  return n;
exception when others then reset role; raise;
end $f$;
create function pg_temp.tcode(p_id uuid) returns text language sql as $$
  select t.code from public."Users_Client" u join public."User_Types_Reference" t on t.id = u.type_user_id where u.id = p_id $$;
create function pg_temp.perfis(p_id uuid) returns int language sql as $$ select count(*)::int from public."Users_Client" where id = p_id $$;
create function pg_temp.avisos(p_id uuid) returns int language sql as $$
  select count(*)::int from public."Notifications" where type = 'nouveau_proprietaire' and proprietaire_id = p_id $$;
create function pg_temp.super_admin(p_tag text) returns uuid language plpgsql as $f$
declare v uuid;
begin
  v := app_auth.create_user(format('zz.t22.sa.%s@habitafrance.test', p_tag),
         '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g', '{}', false, true);
  update public."Users_Client" set type_user_id = (select id from public."User_Types_Reference" where code = 'super_admin'),
         active = true where id = v;
  return v;
end $f$;

do $t$
declare
  failures text[] := '{}';
  r record; u uuid; u2 uuid; u3 uuid; sa1 uuid; sa2 uuid; n int; n_sa int; v text; v_body text;
  hash text := '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g';
  sid uuid; ok boolean;
begin
  sa1 := pg_temp.super_admin('1');
  sa2 := pg_temp.super_admin('2');
  select count(*) into n_sa from public."Users_Client" a join public."User_Types_Reference" t on t.id = a.type_user_id
   where t.code = 'super_admin' and a.active;

  -- T22a: signup publico NAO cria perfil nem aviso; os metadados ficam em app_auth.users
  select * into r from pg_temp.api_signup('zz.t22.a@habitafrance.test',
      '{"full_name":"[x](http://evil) *Dono*","type_code":"proprietaire","phone":"+33 6 10 20 30 40"}');
  u := r.o_user_id;
  if r.o_status is distinct from 'created' then failures := failures || format('T22a1 status %s', r.o_status); end if;
  if pg_temp.perfis(u) <> 0 then failures := failures || text 'T22a2 perfil criado ANTES da confirmacao'; end if;
  if pg_temp.avisos(u) <> 0 then failures := failures || text 'T22a3 aviso aos super admins ANTES da confirmacao'; end if;
  if (select raw_user_meta_data ->> 'type_code' from app_auth.users where id = u) is distinct from 'proprietaire'
     or (select raw_user_meta_data ->> 'full_name' from app_auth.users where id = u) is null
     or (select raw_user_meta_data ->> 'phone' from app_auth.users where id = u) is null then
    failures := failures || text 'T22a4 metadados do cadastro nao ficaram guardados em app_auth.users'; end if;
  -- repetir o cadastro (pendente) continua sem perfil e sem aviso
  perform * from pg_temp.api_signup('zz.t22.a@habitafrance.test', '{"full_name":"Outro"}');
  if pg_temp.perfis(u) <> 0 or pg_temp.avisos(u) <> 0 then failures := failures || text 'T22a5 re-signup criou perfil/aviso'; end if;

  -- T22b: a confirmacao (transicao NULL -> NOT NULL) cria o perfil; proprietaire inativo; aviso == nº de super admins ativos
  if pg_temp.confirma(u, 'a-1') <> 1 then failures := failures || text 'T22b0 resgate recusado'; end if;
  if pg_temp.perfis(u) <> 1 then failures := failures || text 'T22b1 perfil nao foi criado na confirmacao'; end if;
  if pg_temp.tcode(u) is distinct from 'proprietaire' or (select active from public."Users_Client" where id = u) is not false then
    failures := failures || text 'T22b2 proprietaire nao nasceu inativo'; end if;
  if (select phone from public."Users_Client" where id = u) is distinct from '+33 6 10 20 30 40' then
    failures := failures || text 'T22b3 telefone do cadastro perdido'; end if;
  if pg_temp.avisos(u) <> n_sa then failures := failures || format('T22b4 avisos=%s, esperado %s (super admins ativos)', pg_temp.avisos(u), n_sa); end if;
  select "body" into v_body from public."Notifications" where type = 'nouveau_proprietaire' and proprietaire_id = u limit 1;
  if v_body is null or position('[x](' in v_body) > 0 or position('(http' in replace(v_body, '\(', '')) > 0 then
    failures := failures || text 'T22b5 nome hostil nao foi escapado (Markdown) no aviso'; end if;

  -- T22c: idempotencia — 2o resgate (replay), novo link, novo signup e UPDATE sem transicao NAO duplicam nada
  set local role app_api;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('a-1'), 'confirmation');
  reset role;
  if n <> 0 then failures := failures || text 'T22c1 replay do mesmo link foi aceito'; end if;
  perform pg_temp.confirma(u, 'a-2');
  perform * from pg_temp.api_signup('zz.t22.a@habitafrance.test');
  update app_auth.users set email_confirmed_at = now(), updated_at = now() where id = u;     -- NOT NULL -> NOT NULL
  if pg_temp.perfis(u) <> 1 or pg_temp.avisos(u) <> n_sa then failures := failures || text 'T22c2 duplicou perfil/aviso'; end if;

  -- T22d: lista branca do papel — type_code hostil vira locataire NA CONFIRMACAO; nada de metadata privilegiada
  foreach v in array array['super_admin','admin_groupe','SUPER_ADMIN',' super_admin',''] loop
    select * into r from pg_temp.api_signup(format('zz.t22.d%s@habitafrance.test', md5(v)),
        jsonb_build_object('type_code', v, 'type_user_id', 1, 'active', true, 'entreprise_id', 1, 'needs_completion', true));
    perform pg_temp.confirma(r.o_user_id, 'd-' || md5(v));
    if pg_temp.tcode(r.o_user_id) is distinct from 'locataire' then failures := failures || format('T22d1 « %s » virou %s', v, pg_temp.tcode(r.o_user_id)); end if;
    if (select entreprise_id from public."Users_Client" where id = r.o_user_id) is not null
       or (select active from public."Users_Client" where id = r.o_user_id) is not true then
      failures := failures || format('T22d2 metadata hostil « %s » afetou entreprise/active', v); end if;
    if pg_temp.avisos(r.o_user_id) <> 0 then failures := failures || text 'T22d3 locataire disparou aviso de proprietaire'; end if;
  end loop;

  -- T22e: contas que JA nascem confirmadas (convite, administracao, importacao, view de compatibilidade) ganham perfil no INSERT
  u2 := app_auth.create_user('zz.t22.e@habitafrance.test', hash, '{"full_name":"Convidado","type_code":"locataire"}', true, true);
  if pg_temp.perfis(u2) <> 1 then failures := failures || text 'T22e1 create_user confirmado sem perfil'; end if;
  insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at)
    values ('00000000-0000-0000-0000-0000000022e2', 'zz.t22.e2@habitafrance.test', '{"full_name":"Compat"}', now());
  if pg_temp.perfis('00000000-0000-0000-0000-0000000022e2') <> 1 then failures := failures || text 'T22e2 insert confirmado pela view de compat sem perfil'; end if;
  -- e SEM confirmacao (create_user p_confirmed=false): so depois
  u3 := app_auth.create_user('zz.t22.e3@habitafrance.test', hash, '{"full_name":"Nao confirmado"}', false, false);
  if pg_temp.perfis(u3) <> 0 then failures := failures || text 'T22e3 create_user NAO confirmado ja tem perfil'; end if;
  update app_auth.users set email_confirmed_at = now() where id = u3;
  if pg_temp.perfis(u3) <> 1 then failures := failures || text 'T22e4 UPDATE da confirmacao nao criou o perfil'; end if;

  -- T22f: conta com perfil pre-existente (importada pela E5) — confirmar de novo NAO altera o perfil, nem duplica, nem avisa
  update public."Users_Client" set full_name = 'Editado pelo dono', phone = '+33 6 55 55 55 55' where id = u2;
  update app_auth.users set email_confirmed_at = null, raw_user_meta_data = '{"full_name":"Trocado","type_code":"proprietaire"}' where id = u2;
  update app_auth.users set email_confirmed_at = now() where id = u2;      -- transicao NULL -> NOT NULL com perfil ja existente
  if (select full_name from public."Users_Client" where id = u2) is distinct from 'Editado pelo dono'
     or pg_temp.tcode(u2) is distinct from 'locataire' or pg_temp.perfis(u2) <> 1 or pg_temp.avisos(u2) <> 0 then
    failures := failures || text 'T22f1 perfil existente foi alterado/duplicado/notificado pela reconfirmacao'; end if;
  -- cenario do gatilho BEFORE INSERT: perfil existente INATIVO com o telefone P + outro locataire ATIVO com o mesmo P.
  -- Sem a checagem de existencia, a reconfirmacao tentaria um INSERT que levantaria 23505 e travaria o resgate.
  update public."Users_Client" set active = false, phone = '+33 6 55 55 55 55' where id = u2;
  update public."Users_Client" set phone = '+33 6 55 55 55 55' where id = u3;
  update app_auth.users set email_confirmed_at = null,
         raw_user_meta_data = '{"full_name":"Trocado","phone":"+33 6 55 55 55 55"}' where id = u2;
  update app_auth.users set email_confirmed_at = now() where id = u2;
  if pg_temp.perfis(u2) <> 1 or (select active from public."Users_Client" where id = u2) is not false then
    failures := failures || text 'T22f2 reconfirmacao quebrou/alterou um perfil existente em conflito de telefone'; end if;
  update public."Users_Client" set phone = '+33 6 77 00 00 01' where id = u3;

  -- T22g: telefone de OUTRO locataire ativo: confirmar NAO falha, NAO vaza e NAO trava; perfil sem o telefone; evento sem o numero
  select * into r from pg_temp.api_signup('zz.t22.g@habitafrance.test', '{"full_name":"Duplicado","phone":"+33 6 77 00 00 01"}');
  if r.o_status is distinct from 'created' then failures := failures || format('T22g0 signup com telefone alheio deu %s (nao pode revelar)', r.o_status); end if;
  if pg_temp.confirma(r.o_user_id, 'g-1') <> 1 then failures := failures || text 'T22g1 confirmacao travada por telefone duplicado'; end if;
  if pg_temp.perfis(r.o_user_id) <> 1 or (select phone from public."Users_Client" where id = r.o_user_id) is not null then
    failures := failures || text 'T22g2 perfil ausente ou ficou com o telefone duplicado'; end if;
  if (select email_confirmed_at from app_auth.users where id = r.o_user_id) is null then failures := failures || text 'T22g3 e-mail nao ficou confirmado'; end if;
  if not exists (select 1 from app_auth.audit_log where event = 'profile_phone_dropped' and user_id = r.o_user_id) then
    failures := failures || text 'T22g4 sem evento de auditoria do telefone descartado'; end if;
  if exists (select 1 from app_auth.audit_log where user_id = r.o_user_id and details::text ~ '77 00 00 01|770000') then
    failures := failures || text 'T22g5 auditoria guardou o numero'; end if;
  -- a conta nao fica travada: segue o fluxo normal (sessao limitada -> primeira senha)
  set local role app_api;
  sid := app_auth.session_create(r.o_user_id, 'confirmation', 1800, pg_temp.h('g-rt'), 'ua', null);
  ok := app_auth.password_first_set(r.o_user_id, sid, hash);
  reset role;
  if ok is not true then failures := failures || text 'T22g6 conta ficou travada (nao definiu a primeira senha)'; end if;
  -- proprietaire (bailleur) pode compartilhar numero: mantem o telefone (regra do gatilho de unicidade)
  select * into r from pg_temp.api_signup('zz.t22.g2@habitafrance.test', '{"type_code":"proprietaire","phone":"+33 6 77 00 00 01"}');
  perform pg_temp.confirma(r.o_user_id, 'g-2');
  if (select phone from public."Users_Client" where id = r.o_user_id) is distinct from '+33 6 77 00 00 01' then
    failures := failures || text 'T22g7 bailleur perdeu o telefone sem conflito'; end if;
  -- o usuario ainda pode completar o telefone (livre) depois: UPDATE comum
  update public."Users_Client" set phone = '+33 6 77 00 00 99' where id = (select id from public."Users_Client" where email = 'zz.t22.g@habitafrance.test');

  -- T22g8: no INSERT ja confirmado (convite/administracao) o telefone alheio CONTINUA sendo erro 23505 (quem convida esta presente)
  begin
    perform app_auth.create_user('zz.t22.g8@habitafrance.test', hash, '{"phone":"+33 6 77 00 00 01"}', false, true);
    failures := failures || text 'T22g8 create_user confirmado aceitou telefone de outro locataire ativo';
  exception when unique_violation then null; end;

  -- T22h: pg_proc/privilegios — a funcao de gatilho nao e executavel pela API, nenhum gatilho ENABLE ALWAYS/REPLICA
  foreach v in array array['anon','authenticated','service_role','authenticator'] loop
    if has_function_privilege(v, 'public.handle_new_auth_user()', 'execute') then failures := failures || format('T22h1 %s executa handle_new_auth_user', v); end if;
  end loop;
  if (select count(*) from pg_trigger where tgrelid = 'app_auth.users'::regclass and not tgisinternal and tgfoid = 'public.handle_new_auth_user'::regproc) <> 2 then
    failures := failures || text 'T22h2 esperados 2 gatilhos de perfil em app_auth.users (INSERT confirmado + confirmacao)'; end if;
  if exists (select 1 from pg_trigger where tgrelid = 'app_auth.users'::regclass and not tgisinternal and tgenabled <> 'O') then
    failures := failures || text 'T22h3 gatilho de app_auth.users fora de tgenabled=O (quebra a restauracao do dump)'; end if;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t22 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t22 : OK (T22a-h)';
end $t$;
rollback;
