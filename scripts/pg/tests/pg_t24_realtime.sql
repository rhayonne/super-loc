-- T24 (E9a): tempo real próprio. Funções puras do payload do NOTIFY (app_rt.*) + privilégios + gatilhos + validação em lote
-- das sessões (app_auth.sessions_valid_many). Tudo em transação/rollback; o NOTIFY em si (transacional) é provado por
-- pg_t24b_realtime_notify.sh. Adverso: o que NÃO pode estar no payload, o que NÃO pode receber evento.
begin;
create function pg_temp.mkuser(p_tag text) returns uuid language sql as $$
  select app_auth.create_user(format('zz.t24.%s@habitafrance.test', p_tag),
    '$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g',
    '{}'::jsonb, false, true) $$;

do $t$
declare
  failures text[] := '{}';
  a uuid := pg_temp.mkuser('a'); b uuid := pg_temp.mkuser('b'); c uuid := pg_temp.mkuser('c');
  v_imm bigint; v_imm2 bigint; v_dem bigint;
  p jsonb; r record; role_name text; tg text;
  s_ok uuid; s_conf uuid; s_rev uuid; ids uuid[];
begin
  insert into public."Immeubles" (owner_id, type_id, name, address) values (b, 1, 'T24 imm', '1 rue X') returning id into v_imm;
  insert into public."Immeubles" (owner_id, type_id, name, address) values (c, 1, 'T24 imm2', '2 rue X') returning id into v_imm2;

  -- a) Notifications: só o destinatário; chaves EXATAS; nada de título/corpo
  p := app_rt.event('Notifications', 'INSERT',
        jsonb_build_object('id', 7, 'recipient_id', a, 'title', 'SEGREDO-TITULO', 'body', 'SEGREDO-CORPO'), null)::jsonb;
  if p is null then failures := failures || text 'T24a1 evento nulo'; else
    if (select array_agg(k order by k) from jsonb_object_keys(p) k) is distinct from array['id','op','t','to'] then
      failures := failures || format('T24a2 chaves do payload: %s', p); end if;
    if p ->> 't' <> 'Notifications' or p ->> 'op' <> 'INSERT' or (p ->> 'id')::bigint <> 7 then failures := failures || text 'T24a3 conteudo'; end if;
    if p -> 'to' <> jsonb_build_array(a) then failures := failures || format('T24a4 audiencia: %s', p -> 'to'); end if;
    if p::text like '%SEGREDO%' then failures := failures || text 'T24a5 payload carrega titulo/corpo'; end if;
  end if;
  -- a2) sem destinatário (linha legada) -> NENHUM evento
  if app_rt.event('Notifications', 'INSERT', jsonb_build_object('id', 8, 'recipient_id', null, 'proprietaire_id', a), null) is not null then
    failures := failures || text 'T24a6 evento para Notifications sem recipient_id'; end if;
  -- a3) UPDATE que muda o destinatário: antigo E novo (quem perdeu a linha também invalida o cache)
  p := app_rt.event('Notifications', 'UPDATE', jsonb_build_object('id', 9, 'recipient_id', b), jsonb_build_object('id', 9, 'recipient_id', a))::jsonb;
  if (select array_agg(x order by x) from jsonb_array_elements_text(p -> 'to') x) is distinct from (select array_agg(x::text order by x::text) from unnest(array[a, b]) x) then
    failures := failures || text 'T24a7 UPDATE nao uniu OLD e NEW'; end if;
  -- a4) DELETE usa OLD
  p := app_rt.event('Notifications', 'DELETE', null, jsonb_build_object('id', 9, 'recipient_id', a))::jsonb;
  if p ->> 'op' <> 'DELETE' or p -> 'to' <> jsonb_build_array(a) then failures := failures || text 'T24a8 DELETE'; end if;

  -- b) Messages: remetente + destinatário, sem corpo; deduplicado
  p := app_rt.event('Messages', 'INSERT',
        jsonb_build_object('id', 11, 'sender_id', a, 'recipient_id', b, 'body', 'SEGREDO-MENSAGEM', 'demande_id', 3), null)::jsonb;
  if (select array_agg(x order by x) from jsonb_array_elements_text(p -> 'to') x) is distinct from (select array_agg(x::text order by x::text) from unnest(array[a, b]) x) then
    failures := failures || text 'T24b1 audiencia de Messages'; end if;
  if p::text like '%SEGREDO%' or p ? 'body' or p ? 'demande_id' then failures := failures || text 'T24b2 payload de Messages com conteudo'; end if;
  p := app_rt.event('Messages', 'UPDATE', jsonb_build_object('id', 11, 'sender_id', a, 'recipient_id', a), jsonb_build_object('id', 11, 'sender_id', a, 'recipient_id', a))::jsonb;
  if jsonb_array_length(p -> 'to') <> 1 then failures := failures || text 'T24b3 audiencia nao deduplicada'; end if;
  p := app_rt.event('Messages', 'DELETE', null, jsonb_build_object('id', 11, 'sender_id', a, 'recipient_id', b))::jsonb;
  if jsonb_array_length(p -> 'to') <> 2 then failures := failures || text 'T24b4 DELETE de Messages'; end if;
  if app_rt.event('Messages', 'INSERT', jsonb_build_object('id', 12, 'sender_id', null, 'recipient_id', null), null) is not null then
    failures := failures || text 'T24b5 Messages sem destinatario emitiu'; end if;

  -- c) Demandes_Contact: locataire + dono do imóvel (resolvido pela PK)
  p := app_rt.event('Demandes_Contact', 'INSERT', jsonb_build_object('id', 21, 'locataire_id', a, 'immeuble_id', v_imm), null)::jsonb;
  if (select array_agg(x order by x) from jsonb_array_elements_text(p -> 'to') x) is distinct from (select array_agg(x::text order by x::text) from unnest(array[a, b]) x) then
    failures := failures || format('T24c1 audiencia de Demandes_Contact: %s', p -> 'to'); end if;
  -- c2) imóvel inexistente (apagado em cascata): só o locataire, sem erro e sem nulo
  p := app_rt.event('Demandes_Contact', 'DELETE', null, jsonb_build_object('id', 22, 'locataire_id', a, 'immeuble_id', -1))::jsonb;
  if p -> 'to' <> jsonb_build_array(a) then failures := failures || format('T24c2 imovel inexistente: %s', p -> 'to'); end if;
  -- c3) UPDATE que troca de imóvel: dono antigo E novo + locataire
  p := app_rt.event('Demandes_Contact', 'UPDATE', jsonb_build_object('id', 23, 'locataire_id', a, 'immeuble_id', v_imm2),
                    jsonb_build_object('id', 23, 'locataire_id', a, 'immeuble_id', v_imm))::jsonb;
  if jsonb_array_length(p -> 'to') <> 3 then failures := failures || format('T24c3 UPDATE de imovel: %s', p -> 'to'); end if;
  -- c4) nenhum dado do imóvel/pessoa no payload
  if p::text ilike '%T24 imm%' or p::text like '%habitafrance.test%' then failures := failures || text 'T24c4 dado pessoal no payload'; end if;

  -- d) tabela desconhecida / operação inválida -> nada (nunca um evento sem dono)
  if app_rt.event('Users_Client', 'INSERT', jsonb_build_object('id', 1, 'recipient_id', a), null) is not null then failures := failures || text 'T24d1 tabela nao seguida'; end if;
  if app_rt.event('Messages', 'TRUNCATE', null, null) is not null then failures := failures || text 'T24d2 operacao invalida'; end if;
  -- d2) limite do NOTIFY (8000 B): o payload de 1 evento cabe com enorme folga
  if length(app_rt.event('Messages', 'UPDATE', jsonb_build_object('id', 9223372036854775807, 'sender_id', a, 'recipient_id', b),
                         jsonb_build_object('id', 9223372036854775807, 'sender_id', b, 'recipient_id', a))) > 500 then
    failures := failures || text 'T24d3 payload grande demais'; end if;

  -- e) gatilhos: nas 3 tabelas, AFTER, por linha, I/U/D, habilitados em 'O' (a restauração roda sob replica)
  foreach tg in array array['Notifications','Messages','Demandes_Contact'] loop
    select t.tgenabled, t.tgtype into r from pg_trigger t where t.tgrelid = format('public.%I', tg)::regclass and t.tgname = 'zz_app_rt_emit' and not t.tgisinternal;
    if not found then failures := failures || format('T24e1 sem gatilho em %s', tg);
    else
      if r.tgenabled <> 'O' then failures := failures || format('T24e2 gatilho de %s com tgenabled=%s', tg, r.tgenabled); end if;
      -- tgtype: 1=ROW, 4=INSERT, 8=DELETE, 16=UPDATE; BEFORE=2 ausente = AFTER
      if (r.tgtype & 1) = 0 or (r.tgtype & 2) <> 0 or (r.tgtype & 4) = 0 or (r.tgtype & 8) = 0 or (r.tgtype & 16) = 0 then
        failures := failures || format('T24e3 gatilho de %s com tgtype=%s', tg, r.tgtype); end if;
    end if;
  end loop;

  -- f) privilégios: ninguém de API executa nem enxerga app_rt (o gatilho roda como o dono SECURITY DEFINER)
  foreach role_name in array array['anon','authenticated','service_role','authenticator','app_api','public'] loop
    if has_schema_privilege(role_name, 'app_rt', 'usage') then failures := failures || format('T24f1 %s tem USAGE em app_rt', role_name); end if;
  end loop;
  for r in select p.oid, p.oid::regprocedure as sig, p.prosecdef, p.proconfig, pg_get_userbyid(p.proowner) as owner from pg_proc p where p.pronamespace = 'app_rt'::regnamespace loop
    if r.owner <> 'app_fn_owner' then failures := failures || format('T24f2 %s pertence a %s', r.sig, r.owner); end if;
    if r.proconfig is null or not ('search_path=""' = any (r.proconfig) or 'search_path=' = any (r.proconfig)) then failures := failures || format('T24f3 %s sem search_path vazio', r.sig); end if;
    foreach role_name in array array['anon','authenticated','service_role','authenticator','app_api','public'] loop
      if has_function_privilege(role_name, r.oid, 'execute') then failures := failures || format('T24f4 %s executa %s', role_name, r.sig); end if;
    end loop;
  end loop;
  if (select prosecdef from pg_proc where oid = 'app_rt.emit()'::regprocedure) is not true then failures := failures || text 'T24f5 emit() nao e SECURITY DEFINER'; end if;
  -- o dono só LÊ Immeubles (id, owner_id): nenhum DML
  foreach tg in array array['insert','update','delete'] loop
    if has_table_privilege('app_fn_owner', 'public."Immeubles"', tg) then failures := failures || format('T24f6 app_fn_owner tem %s em Immeubles', tg); end if;
  end loop;

  -- g) app_auth.sessions_valid_many: as MESMAS regras de session_valid (normal sim; limitada/revogada/banida/apagada não)
  s_ok   := app_auth.session_create(a, 'password', 3600, sha256('t24-ok'), null, null);
  s_conf := app_auth.session_create(b, 'confirmation', 3600, sha256('t24-conf'), null, null);
  s_rev  := app_auth.session_create(c, 'password', 3600, sha256('t24-rev'), null, null);
  perform app_auth.revoke_sessions(c, s_rev, 'local', 'test');
  select array_agg(x) into ids from app_auth.sessions_valid_many(array[s_ok, s_conf, s_rev, gen_random_uuid()], array[a, b, c, a]) x;
  if ids is distinct from array[s_ok] then failures := failures || format('T24g1 sessions_valid_many devolveu %s itens', coalesce(array_length(ids, 1), 0)); end if;
  -- sessão válida mas com o usuário errado -> não vale
  select array_agg(x) into ids from app_auth.sessions_valid_many(array[s_ok], array[b]) x;
  if ids is not null then failures := failures || text 'T24g2 aceitou sessao de outro usuario'; end if;
  update app_auth.users set banned_until = now() + interval '1 day' where id = a;
  select array_agg(x) into ids from app_auth.sessions_valid_many(array[s_ok], array[a]) x;
  if ids is not null then failures := failures || text 'T24g3 usuario banido continua valido'; end if;
  select array_agg(x) into ids from app_auth.sessions_valid_many('{}'::uuid[], '{}'::uuid[]) x;
  if ids is not null then failures := failures || text 'T24g4 lote vazio'; end if;
  if not has_function_privilege('app_api', 'app_auth.sessions_valid_many(uuid[],uuid[])', 'execute') then failures := failures || text 'T24g5 app_api nao executa'; end if;
  foreach role_name in array array['anon','authenticated','service_role','authenticator','public'] loop
    if has_function_privilege(role_name, 'app_auth.sessions_valid_many(uuid[],uuid[])', 'execute') then failures := failures || format('T24g6 %s executa', role_name); end if;
  end loop;

  if array_length(failures, 1) is not null then
    raise exception 'FAIL: %', array_to_string(failures, E'\n       ');
  end if;
  raise notice 'T24 OK: payload minimo, audiencia por destinatario, sem dados pessoais, gatilhos em O, privilegios fechados, sessions_valid_many';
end $t$;
rollback;
