-- T9 (§ 8): escalada de papel impossivel via metadata / claims / UPDATE direto (auditoria de seguranca 11/2026).
begin;
create function pg_temp.mkmeta(p_email text, p_meta jsonb, p_needs boolean default false) returns uuid language plpgsql as $f$
declare v uuid;
begin
  set local role app_api;
  v := app_auth.create_user(p_email, '$argon2id$v=19$m=19456,t=2,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g', p_meta, p_needs);
  reset role; return v;
end $f$;
create function pg_temp.tcode(p_id uuid) returns text language sql as $$
  select t.code from public."Users_Client" u join public."User_Types_Reference" t on t.id = u.type_user_id where u.id = p_id $$;

do $t$
declare
  failures text[] := '{}';
  v text; u uuid; i int := 0; n int; sa_type bigint; r record; ok boolean; dm jsonb;
  evil text[] := array['super_admin','admin_groupe','admin_systeme','SUPER_ADMIN',' super_admin','proprietaire ','superadmin','','null'];
begin
  select id into sa_type from public."User_Types_Reference" where code = 'super_admin';
  -- T9a: type_code hostil no signup -> sempre locataire
  foreach v in array evil loop
    i := i + 1;
    u := pg_temp.mkmeta(format('zz.t9.%s@habitafrance.test', i), jsonb_build_object('full_name', 'Zz', 'type_code', v,
           'type_user_id', sa_type, 'active', true, 'entreprise_id', 1, 'invited_by_proprietaire_id', gen_random_uuid(), 'needs_completion', true));
    if pg_temp.tcode(u) is distinct from 'locataire' then failures := failures || format('T9a type_code « %s » virou %s', v, pg_temp.tcode(u)); end if;
    if (select active from public."Users_Client" where id = u) is not true then failures := failures || format('T9a2 « %s » nasceu inativo (locataire)', v); end if;
    if (select entreprise_id from public."Users_Client" where id = u) is not null or (select invited_by_proprietaire_id from public."Users_Client" where id = u) is not null then
      failures := failures || format('T9a3 metadata « %s » preencheu entreprise/invitante', v); end if;
    select needs_completion into ok from app_auth.users where id = u;
    if ok then failures := failures || text 'T9a4 needs_completion veio do metadata'; end if;
    if exists (select 1 from app_auth.users where id = u and (raw_user_meta_data ? 'needs_completion' or raw_user_meta_data ? 'type_user_id' or raw_user_meta_data ? 'active' or raw_user_meta_data ? 'entreprise_id')) then
      failures := failures || text 'T9a5 chave nao-listada gravada em raw_user_meta_data'; end if;
  end loop;
  -- proprietaire legitimo: nasce INATIVO (porta do modelo pago)
  u := pg_temp.mkmeta('zz.t9.prop@habitafrance.test', '{"type_code":"proprietaire","full_name":"Zz P"}');
  if pg_temp.tcode(u) <> 'proprietaire' or (select active from public."Users_Client" where id = u) is not false then
    failures := failures || text 'T9b proprietaire deve nascer inativo'; end if;
  -- T9c: o proprietaire pendente nao se ativa sozinho nem muda de tipo (guard_users_client_columns)
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  foreach v in array array[
    'update public."Users_Client" set active = true where id = auth.uid()',
    format('update public."Users_Client" set type_user_id = %s where id = auth.uid()', sa_type),
    'update public."Users_Client" set entreprise_id = 1 where id = auth.uid()',
    'update public."Users_Client" set email = ''pwn@x.fr'' where id = auth.uid()',
    format('insert into public."Users_Client" (id, email, type_user_id, active) values (gen_random_uuid(), ''pwn2@x.fr'', %s, true)', sa_type),
    format('insert into public."User_Permissions" (user_id, permission_id) select auth.uid(), id from public."Permissions_Reference" limit 1')
  ] loop
    begin execute v; get diagnostics n = row_count;
      if n <> 0 then failures := failures || format('T9c conseguiu: %s', left(v, 80)); end if;
    exception when others then null; end;
  end loop;
  reset role;
  if pg_temp.tcode(u) <> 'proprietaire' or (select active from public."Users_Client" where id = u) is not false
     or (select email from public."Users_Client" where id = u) <> 'zz.t9.prop@habitafrance.test' then
    failures := failures || text 'T9d Users_Client do proprietaire foi alterado pelo proprio'; end if;

  -- T9e: claims com metadata/papel falsos NAO dao poder: auth.uid() = sub; is_super_admin le o banco
  u := pg_temp.mkmeta('zz.t9.loc@habitafrance.test', '{"full_name":"Zz L"}');
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated',
     'user_metadata', json_build_object('type_code', 'super_admin'), 'app_metadata', json_build_object('role', 'super_admin'),
     'type_code', 'super_admin', 'is_super_admin', true)::text, true);
  set local role authenticated;
  if public.is_super_admin() then failures := failures || text 'T9e claims falsos tornaram o usuario super admin'; end if;
  select count(*) into n from public."Users_Client"; if n <> 1 then failures := failures || format('T9f claims falsos ampliaram a leitura de Users_Client (%s linhas)', n); end if;
  begin perform public.admin_broadcast_notification('x','x','tous',null,null,null); failures := failures || text 'T9g admin_broadcast_notification executou';
  exception when others then null; end;
  reset role;
  -- JWT com claim role=<papel de BD privilegiado>: o PostgREST faz SET ROLE a partir do login `authenticator`;
  -- ele so pode virar anon/authenticated/service_role (sanidade: estes SIM)
  foreach v in array array['postgres','app_api','app_auth_owner','pg_read_all_data','pg_write_all_data','pg_execute_server_program'] loop
    if pg_has_role('authenticator', v, 'set') then failures := failures || format('T9h authenticator pode SET ROLE %s (JWT com role=%s viraria esse papel)', v, v); end if;
  end loop;
  foreach v in array array['anon','authenticated','service_role'] loop
    if not pg_has_role('authenticator', v, 'set') then failures := failures || format('T9h-sanidade authenticator nao alcanca %s', v); end if;
  end loop;

  -- T9i: profile_update (PUT /user) ignora tudo o que nao e full_name
  u := pg_temp.mkmeta('zz.t9.put@habitafrance.test', '{"full_name":"Antes"}', true);
  set local role app_api;
  dm := app_auth.profile_update(u, '{"full_name":"Depois","needs_completion":false,"type_code":"super_admin","role":"super_admin","invited_by_role":"super_admin"}');
  reset role;
  if dm ->> 'full_name' <> 'Depois' then failures := failures || text 'T9i full_name nao atualizou'; end if;
  if dm ? 'needs_completion' or dm ? 'type_code' or dm ? 'role' then failures := failures || text 'T9j profile_update gravou chave nao permitida'; end if;
  if dm ->> 'invited_by_role' is not null then failures := failures || text 'T9k profile_update alterou invited_by_role'; end if;
  if (select needs_completion from app_auth.users where id = u) is not true then failures := failures || text 'T13d PUT /user zerou needs_completion'; end if;
  if pg_temp.tcode(u) <> 'locataire' then failures := failures || text 'T9l tipo alterado via profile_update'; end if;

  -- T9m: caminho de compatibilidade (INSERT em auth.users como postgres, estilo GoTrue) tambem passa pela lista branca do trigger
  insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000000a9', 'zz.t9.compat@habitafrance.test',
    '{"full_name":"Zz","type_code":"super_admin","needs_completion":true}');
  if pg_temp.tcode('00000000-0000-0000-0000-0000000000a9') <> 'locataire' then failures := failures || text 'T9m view compat ignorou a lista branca'; end if;
  if (select needs_completion from app_auth.users where id = '00000000-0000-0000-0000-0000000000a9') is not true then failures := failures || text 'T9n compat nao mapeou needs_completion'; end if;
  -- T9o: nao se grava hash em claro / formato desconhecido
  begin set local role app_api; perform app_auth.create_user('zz.t9.clear@habitafrance.test', 'senha123', '{}'); failures := failures || text 'T9o hash em claro aceito';
  exception when sqlstate '22023' then null; end; reset role;
  begin set local role app_api; perform app_auth.create_user('nao-e-email', '$argon2id$x', '{}'); failures := failures || text 'T9p e-mail invalido aceito';
  exception when sqlstate '22023' then null; end; reset role;
  begin set local role app_api; perform app_auth.create_user('ZZ.T9.1@HABITAFRANCE.TEST', '$argon2id$x', '{}'); failures := failures || text 'T9q e-mail duplicado (case) aceito';
  exception when unique_violation then null; end; reset role;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t9 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t9 : OK (T9a-q, T13d)';
end $t$;
rollback;
