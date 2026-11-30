-- T20 (E4): o papel app_api NAO ganhou DML; as funcoes de servico (app_fn) so servem a app_api e fixam search_path.
--   scripts/pg/run_pg_tests.sh scripts/pg/tests/pg_t20_app_fn.sql        SANDBOX Postgres puro; tudo em transacao/rollback.
begin;
do $t$
declare
  failures text[] := '{}';
  r record; role_name text; tbl text; priv text;
begin
  -- a) app_api nao tem NENHUM privilegio de tabela em public (nem SELECT): so executa funcoes
  for r in select c.oid::regclass as rel from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p','v') loop
    foreach priv in array array['select','insert','update','delete','truncate'] loop
      if has_table_privilege('app_api', r.rel, priv) then failures := failures || format('T20a app_api tem %s em %s', priv, r.rel); end if;
    end loop;
  end loop;
  -- b) app_api NAO e membro de service_role nem de postgres/dono; e membro de authenticated SEM herdar (so SET)
  if pg_has_role('app_api', 'service_role', 'member') then failures := failures || text 'T20b app_api e membro de service_role'; end if;
  if pg_has_role('app_api', 'app_fn_owner', 'member') then failures := failures || text 'T20b2 app_api e membro de app_fn_owner'; end if;
  if pg_has_role('app_api', 'app_auth_owner', 'member') then failures := failures || text 'T20b3 app_api e membro de app_auth_owner'; end if;
  if not pg_has_role('app_api', 'authenticated', 'member') then failures := failures || text 'T20b4 app_api deveria poder trocar para authenticated'; end if;
  if pg_has_role('app_api', 'authenticated', 'usage') then failures := failures || text 'T20b5 app_api HERDA os privilegios de authenticated (deveria so poder SET ROLE)'; end if;
  -- c) schema app_fn: so app_api tem USAGE; ninguem de API tem EXECUTE nas funcoes; app_api sim
  foreach role_name in array array['anon','authenticated','service_role','authenticator','public'] loop
    if has_schema_privilege(role_name, 'app_fn', 'usage') then failures := failures || format('T20c %s tem USAGE em app_fn', role_name); end if;
  end loop;
  if not has_schema_privilege('app_api', 'app_fn', 'usage') then failures := failures || text 'T20c2 app_api sem USAGE em app_fn'; end if;
  for r in select p.oid::regprocedure as sig, p.oid, p.prosecdef, p.proconfig, pg_get_userbyid(p.proowner) as owner
             from pg_proc p where p.pronamespace = 'app_fn'::regnamespace loop
    if not r.prosecdef then failures := failures || format('T20d %s nao e SECURITY DEFINER', r.sig); end if;
    if r.owner <> 'app_fn_owner' then failures := failures || format('T20e %s pertence a %s', r.sig, r.owner); end if;
    if r.proconfig is null or not ('search_path=""' = any (r.proconfig) or 'search_path=' = any (r.proconfig)) then
      failures := failures || format('T20f %s sem search_path vazio', r.sig); end if;
    foreach role_name in array array['anon','authenticated','service_role','authenticator'] loop
      if has_function_privilege(role_name, r.oid, 'execute') then failures := failures || format('T20g %s executa %s', role_name, r.sig); end if;
    end loop;
    if not has_function_privilege('app_api', r.oid, 'execute') then failures := failures || format('T20h app_api nao executa %s', r.sig); end if;
  end loop;
  -- d) o dono das funcoes NAO faz login e so tem o minimo: nada de DML em Notifications/Recettes/etat_de_lieux...
  if (select rolcanlogin from pg_roles where rolname = 'app_fn_owner') then failures := failures || text 'T20i app_fn_owner pode logar'; end if;
  foreach tbl in array array['Notifications','Recettes','etat_de_lieux','Immeubles','Chambres','Messages','Documents_Locataire','Contrat_Archives'] loop
    foreach priv in array array['insert','update','delete'] loop
      if has_table_privilege('app_fn_owner', format('public.%I', tbl), priv) then failures := failures || format('T20j app_fn_owner tem %s em %s', priv, tbl); end if;
    end loop;
  end loop;
  -- e) anti-spam de send-quittance: app_api executa claim/release (e so elas, das funcoes de service_role)
  if not has_function_privilege('app_api', 'public.claim_quittance_email(bigint,text)', 'execute') then failures := failures || text 'T20k app_api sem claim_quittance_email'; end if;
  -- f) funcao real, sem claims: devolve vazio para id desconhecido (nao levanta)
  set local role app_api;
  if (select count(*) from app_fn.profiles_get(array[gen_random_uuid()])) <> 0 then failures := failures || text 'T20l profiles_get devolveu linha para id inexistente'; end if;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception 'FAIL: %', array_to_string(failures, E'\n       ');
  end if;
  raise notice 'T20 OK: app_api sem DML, sem service_role; app_fn so para app_api';
end $t$;
rollback;
