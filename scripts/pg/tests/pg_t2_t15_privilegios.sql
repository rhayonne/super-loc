-- T2 + T15 (§ 8): privacidade de app_auth e execucao. SANDBOX Postgres puro (habitafrance_pg_db). Tudo em transacao/rollback.
--   scripts/pg/run_pg_tests.sh scripts/pg/tests/pg_t2_t15_privilegios.sql
begin;
do $t$
declare
  failures text[] := '{}';
  r record; role_name text; obj record; priv text;
  roles text[] := array['anon','authenticated','service_role','authenticator','public'];
begin
  -- T2a: nenhum papel de API tem USAGE nos schemas privados
  foreach role_name in array roles loop
    if has_schema_privilege(role_name, 'app_auth', 'usage') or has_schema_privilege(role_name, 'app_auth', 'create') then
      failures := failures || format('T2a %s tem privilegio no schema app_auth', role_name); end if;
  end loop;
  -- app_auth_hooks: so USAGE (anon/authenticated/service_role) para o pre_request; nunca CREATE
  foreach role_name in array roles loop
    if has_schema_privilege(role_name, 'app_auth_hooks', 'create') then
      failures := failures || format('T2a2 %s pode CRIAR em app_auth_hooks', role_name); end if;
  end loop;
  if has_schema_privilege('public', 'app_auth_hooks', 'usage') then
    failures := failures || text 'T2a3 PUBLIC tem USAGE em app_auth_hooks'; end if;

  -- T2b: nenhuma tabela/sequencia de app_auth e legivel/escrevivel por ninguem alem do dono
  for obj in select c.oid::regclass as rel, c.relkind, c.relrowsecurity from pg_class c
              where c.relnamespace = 'app_auth'::regnamespace and c.relkind in ('r','S','v','m') loop
    foreach role_name in array array['anon','authenticated','service_role','authenticator','public','app_api'] loop
      foreach priv in array case when obj.relkind = 'S' then array['usage','select','update']
                                 else array['select','insert','update','delete','truncate','references','trigger'] end
      loop
        if (obj.relkind = 'S' and has_sequence_privilege(role_name, obj.rel, priv))
           or (obj.relkind <> 'S' and has_table_privilege(role_name, obj.rel, priv)) then
          failures := failures || format('T2b %s tem %s em %s', role_name, priv, obj.rel);
        end if;
      end loop;
    end loop;
    if obj.relkind = 'r' and not obj.relrowsecurity then failures := failures || format('T2c RLS desligada em %s', obj.rel); end if;
  end loop;
  if (select count(*) from pg_class where relnamespace='app_auth'::regnamespace and relkind='r') <> 5 then
    failures := failures || text 'T2d esperadas 5 tabelas em app_auth'; end if;
  -- as 5 tabelas pertencem ao dono NOLOGIN
  if exists (select 1 from pg_class c join pg_roles o on o.oid = c.relowner
              where c.relnamespace = 'app_auth'::regnamespace and c.relkind = 'r' and (o.rolname <> 'app_auth_owner' or o.rolcanlogin)) then
    failures := failures || text 'T2e tabela de app_auth com dono errado/com login'; end if;

  -- T2f: a VIEW de compatibilidade auth.users e as demais relacoes do schema auth: sem privilegio para a API
  for obj in select c.oid::regclass as rel from pg_class c where c.relnamespace = 'auth'::regnamespace and c.relkind in ('r','v','m') loop
    foreach role_name in array array['anon','authenticated','service_role','authenticator','public','app_api'] loop
      foreach priv in array array['select','insert','update','delete'] loop
        if has_table_privilege(role_name, obj.rel, priv) then
          failures := failures || format('T2f %s tem %s em %s', role_name, priv, obj.rel); end if;
      end loop;
    end loop;
  end loop;

  -- T15a: funcoes de app_auth: nenhuma executavel por anon/authenticated/service_role/PUBLIC/authenticator
  for obj in select p.oid::regprocedure as sig, p.proname, p.prosecdef, p.proconfig, p.prorettype = 'trigger'::regtype as trg
               from pg_proc p where p.pronamespace = 'app_auth'::regnamespace loop
    foreach role_name in array array['anon','authenticated','service_role','authenticator','public'] loop
      if has_function_privilege(role_name, obj.sig, 'execute') then
        failures := failures || format('T15a %s executa %s', role_name, obj.sig); end if;
    end loop;
    if not obj.trg and not has_function_privilege('app_api', obj.sig, 'execute') then
      failures := failures || format('T15b app_api nao executa %s', obj.sig); end if;
    if obj.trg and has_function_privilege('app_api', obj.sig, 'execute') then
      failures := failures || format('T15b2 app_api executa funcao de trigger %s', obj.sig); end if;
    -- T15c: search_path fixo em TODA funcao (secdef ou nao)
    if obj.proconfig is null or not exists (select 1 from unnest(obj.proconfig) c where c like 'search_path=%') then
      failures := failures || format('T15c %s sem search_path fixo', obj.sig); end if;
    if not obj.trg and not obj.prosecdef then failures := failures || format('T15d %s nao e SECURITY DEFINER', obj.sig); end if;
    if obj.prosecdef and exists (select 1 from unnest(obj.proconfig) c where c like 'search_path=%' and c <> 'search_path=""') then
      failures := failures || format('T15c2 %s search_path diferente de vazio', obj.sig); end if;
  end loop;
  -- T15e: app_auth_hooks: EXECUTE so de pre_request, so para as 3 roles do PostgREST; nada para PUBLIC
  for obj in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'app_auth_hooks'::regnamespace loop
    if has_function_privilege('public', obj.sig, 'execute') then failures := failures || format('T15e PUBLIC executa %s', obj.sig); end if;
    foreach role_name in array array['anon','authenticated','service_role'] loop
      if not has_function_privilege(role_name, obj.sig, 'execute') then failures := failures || format('T15e %s nao executa %s', role_name, obj.sig); end if;
    end loop;
    if obj.proname <> 'pre_request' then failures := failures || format('T15e funcao inesperada em app_auth_hooks: %s', obj.sig); end if;
    if has_function_privilege('app_api', obj.sig, 'execute') and not (select prosecdef from pg_proc where oid = obj.sig::regproc) then
      failures := failures || text 'T15e pre_request nao e SECURITY DEFINER'; end if;
  end loop;

  -- Papéis: app_api nao e superuser/bypassrls; authenticator nao e membro de app_api/app_auth_owner; dono nao loga
  if exists (select 1 from pg_roles where rolname = 'app_api' and (rolsuper or rolbypassrls or rolcreaterole or rolcreatedb or not rolcanlogin)) then
    failures := failures || text 'T2g app_api com atributos excessivos'; end if;
  if exists (select 1 from pg_roles where rolname = 'app_auth_owner' and (rolsuper or rolbypassrls or rolcanlogin)) then
    failures := failures || text 'T2h app_auth_owner com atributos excessivos'; end if;
  if pg_has_role('authenticator', 'app_api', 'member') or pg_has_role('authenticator', 'app_auth_owner', 'member')
     or pg_has_role('anon', 'app_auth_owner', 'member') or pg_has_role('authenticated', 'app_auth_owner', 'member')
     or pg_has_role('service_role', 'app_auth_owner', 'member') or pg_has_role('app_api', 'app_auth_owner', 'member')
     or pg_has_role('app_api', 'service_role', 'member')
     or pg_has_role('app_api', 'authenticated', 'usage') then   -- E4: app_api pode TROCAR para authenticated (SET), nunca herdar (ver pg_t20)
    failures := failures || text 'T2i heranca de papeis indevida'; end if;

  -- app_api sem DML direto em NENHUMA tabela de public/storage (so executa funcoes de app_auth)
  for obj in select c.oid::regclass as rel from pg_class c where c.relnamespace in ('public'::regnamespace, 'storage'::regnamespace) and c.relkind in ('r','p','v') loop
    if has_table_privilege('app_api', obj.rel, 'select,insert,update,delete') or has_table_privilege('app_api', obj.rel, 'insert')
       or has_table_privilege('app_api', obj.rel, 'update') or has_table_privilege('app_api', obj.rel, 'delete')
       or has_table_privilege('app_api', obj.rel, 'select') then
      failures := failures || format('T2j app_api tem privilegio de tabela em %s', obj.rel); end if;
  end loop;

  -- ---- tentativas reais (nao so catalogo) ----
  foreach role_name in array array['anon','authenticated','service_role'] loop
    execute format('set local role %I', role_name);
    begin perform 1 from app_auth.users limit 1; failures := failures || format('T2k %s leu app_auth.users', role_name);
    exception when insufficient_privilege then null; end;
    begin perform 1 from auth.users limit 1; failures := failures || format('T2k %s leu a view auth.users', role_name);
    exception when insufficient_privilege then null; end;
    begin perform app_auth.session_valid(gen_random_uuid(), gen_random_uuid()); failures := failures || format('T15k %s executou session_valid', role_name);
    exception when insufficient_privilege then null; end;
    begin perform app_auth.create_user('x@y.fr', '$argon2id$x', '{}'::jsonb); failures := failures || format('T15k %s executou create_user', role_name);
    exception when insufficient_privilege then null; end;
    begin insert into app_auth.users (email) values ('z@y.fr'); failures := failures || format('T2k %s inseriu em app_auth.users', role_name);
    exception when insufficient_privilege then null; end;
    begin insert into auth.users (id, email) values (gen_random_uuid(), 'z@y.fr'); failures := failures || format('T2k %s inseriu via view auth.users', role_name);
    exception when insufficient_privilege then null; end;
    reset role;
  end loop;
  -- o hook SIM e executavel (excecao explicita) e nao levanta para anon/sem claims
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon; perform app_auth_hooks.pre_request(); reset role;

  -- PUBLIC nao deve ter EXECUTE em funcoes SECURITY DEFINER de public que devolvem PII ou escrevem (lista do CLAUDE.md)
  for r in select unnest(array['search_locataires(text)','list_invited_locataires(uuid)','admin_broadcast_notification','process_echeances_relances()']) as n loop
    if r.n like '%(%' then
      if has_function_privilege('anon', 'public.' || r.n, 'execute') then failures := failures || format('T2l anon executa public.%s', r.n); end if;
    end if;
  end loop;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t2_t15 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t2_t15 : OK (T2a-T2l, T15a-T15e)';
end $t$;
rollback;
