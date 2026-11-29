-- T1 (§ 8): um locataire jamais le/atualiza/apaga dados de outro locataire (nem via RPC SECURITY DEFINER).
-- Tudo auto-contido (usuarios criados por app_auth.create_user como app_api) e revertido (ROLLBACK).
begin;
create function pg_temp.mkuser(p_email text, p_type text default 'locataire') returns uuid language plpgsql as $f$
declare v uuid;
begin
  set local role app_api;
  v := app_auth.create_user(p_email, '$argon2id$v=19$m=19456,t=2,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g',
                            jsonb_build_object('full_name', 'Zz ' || p_email, 'type_code', p_type));
  reset role;
  return v;
end $f$;

do $t$
declare
  failures text[] := '{}';
  a uuid := pg_temp.mkuser('zz.t1.a@habitafrance.test');
  b uuid := pg_temp.mkuser('zz.t1.b@habitafrance.test');
  p uuid := pg_temp.mkuser('zz.t1.p@habitafrance.test', 'proprietaire');
  v_imm bigint; v_ch bigint; v_dem bigint; v_edl bigint; v_type bigint;
  s text; n int; tbl text;
  tabs text[];
begin
  update public."Users_Client" set active = true where id = p;   -- ativacao pelo super admin (postgres aqui)
  select id into v_type from public."Immeuble_Types_Reference" limit 1;
  insert into public."Immeubles" (owner_id, type_id, name, address, city) values (p, v_type, 'Zz immeuble', '1 rue Z', 'Paris') returning id into v_imm;
  insert into public."Chambres" (immeuble_id, room_name) values (v_imm, 'Zz chambre') returning id into v_ch;
  insert into public."Demandes_Contact" (locataire_id, chambre_id, immeuble_id) values (b, v_ch, v_imm) returning id into v_dem;
  insert into public."Messages" (demande_id, sender_id, recipient_id, body) values (v_dem, b, p, 'segredo-de-b');
  insert into public.etat_de_lieux (proprietaire_id, locataire_id, immeuble_id, chambre_id, type_bail, type_edl, date_etat_lieux, partie)
    values (p, b, v_imm, v_ch, 'individuel', 'entree', current_date, 'privative') returning id into v_edl;
  insert into public."Recettes" (owner_id, locataire_id, immeuble_id, chambre_id, etat_de_lieux_id, montant, date_echeance) values (p, b, v_imm, v_ch, v_edl, 400, current_date);
  insert into public."Notifications" (proprietaire_id, recipient_id, type, title) values (b, b, 'admin_message', 'so para B');
  insert into public."Garants" (locataire_id, nom) values (b, 'Garant de B');
  insert into public."User_Payment_Methods" (user_id, iban) values (b, 'FR7612345678901234567890123');
  insert into public."Documents_Locataire" (owner_id, type_code, nom_fichier, storage_path, mime, taille)
    values (b, 'piece_identite', 'id.pdf', 'coffre/' || b || '/1.pdf', 'application/pdf', 1000);

  -- sanidade (o teste nao e vacuo): B ve as PROPRIAS linhas
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  foreach tbl in array array['Users_Client','Notifications','Garants','User_Payment_Methods','Documents_Locataire','Messages','Demandes_Contact','etat_de_lieux','Recettes'] loop
    execute format('select count(*) from public.%I', tbl) into n;
    if n < 1 then failures := failures || format('T1-sanidade B nao ve a propria linha em %s', tbl); end if;
  end loop;
  reset role;

  -- A (outro locataire) e anon: leitura = 0 em toda tabela com dado de B
  for s in select unnest(array['authenticated', 'anon']) loop
    perform set_config('request.jwt.claims', case s when 'anon' then '{"role":"anon"}' else json_build_object('sub', a, 'role', 'authenticated')::text end, true);
    execute format('set local role %I', s);
    foreach tbl in array array['Notifications','Garants','User_Payment_Methods','Documents_Locataire','Messages','Demandes_Contact','etat_de_lieux','Recettes'] loop
      begin
        execute format('select count(*) from public.%I', tbl) into n;
        if n <> 0 then failures := failures || format('T1a %s le %s linha(s) de %s', s, n, tbl); end if;
      exception when insufficient_privilege then null; end;   -- negado = isolado
    end loop;
    select count(*) into n from public."Users_Client" where id = b;
    if n <> 0 then failures := failures || format('T1b %s le Users_Client de B', s); end if;
    reset role;
  end loop;

  -- A tenta UPDATE/DELETE/INSERT sobre linhas de B: 0 linhas afetadas ou excecao, nunca sucesso
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  foreach s in array array[
    format('update public."Users_Client" set full_name = ''pwn'' where id = %L', b),
    format('update public."Users_Client" set phone = ''0600000000'' where id = %L', b),
    format('delete from public."Users_Client" where id = %L', b),
    format('update public."User_Payment_Methods" set iban = ''X'' where user_id = %L', b),
    format('delete from public."User_Payment_Methods" where user_id = %L', b),
    format('update public."Documents_Locataire" set actif = false where owner_id = %L', b),
    format('delete from public."Documents_Locataire" where owner_id = %L', b),
    format('update public."Garants" set nom = ''pwn'' where locataire_id = %L', b),
    format('delete from public."Garants" where locataire_id = %L', b),
    format('update public."Notifications" set is_read = true where recipient_id = %L', b),
    format('delete from public."Notifications" where recipient_id = %L', b),
    format('update public."Messages" set read_at = now() where demande_id = %L', v_dem),
    format('delete from public."Messages" where demande_id = %L', v_dem),
    format('update public."Recettes" set statut = ''recu'' where locataire_id = %L', b),
    format('update public.etat_de_lieux set locataire_accepte = true where id = %L', v_edl),
    format('delete from public.etat_de_lieux where id = %L', v_edl),
    format('update public."Demandes_Contact" set statut = ''ignore'' where id = %L', v_dem),
    -- INSERT em nome de B (WITH CHECK)
    format('insert into public."Documents_Locataire" (owner_id, type_code, nom_fichier, storage_path, mime, taille) values (%L, ''rib'', ''x.pdf'', ''coffre/%s/2.pdf'', ''application/pdf'', 10)', b, b),
    format('insert into public."User_Payment_Methods" (user_id, iban) values (%L, ''X'')', b),
    format('insert into public."Garants" (locataire_id, nom) values (%L, ''x'')', b),
    format('insert into public."Messages" (demande_id, sender_id, recipient_id, body) values (%L, %L, %L, ''forge'')', v_dem, b, p),
    format('insert into public."Messages" (demande_id, sender_id, recipient_id, body) values (%L, %L, %L, ''intrus'')', v_dem, a, p),
    format('insert into public."Demandes_Contact" (locataire_id, chambre_id, immeuble_id) values (%L, %L, %L)', b, v_ch, v_imm)
  ] loop
    begin
      execute s; get diagnostics n = row_count;
      if n <> 0 then failures := failures || format('T1c A conseguiu (%s linha) : %s', n, left(s, 90)); end if;
    exception when others then null; end;
  end loop;

  -- RPC SECURITY DEFINER: A (locataire) nao obtem nada de B
  select count(*) into n from public.search_locataires('zz.t1.b@habitafrance.test'); if n <> 0 then failures := failures || text 'T1d search_locataires devolve B a um locataire'; end if;
  select count(*) into n from public.search_locataires('Zz'); if n <> 0 then failures := failures || text 'T1d2 search_locataires por nome'; end if;
  begin perform public.email_exists('zz.t1.b@habitafrance.test'); failures := failures || text 'T1e email_exists respondeu a um locataire';
  exception when others then null; end;
  begin perform public.phone_exists('0600000000'); failures := failures || text 'T1e2 phone_exists respondeu a um locataire';
  exception when others then null; end;
  select count(*) into n from public.bail_parties_adresses(v_edl); if n <> 0 then failures := failures || text 'T1f bail_parties_adresses vazou'; end if;
  select count(*) into n from public.bailleur_payment_methods(v_edl); if n <> 0 then failures := failures || text 'T1g bailleur_payment_methods vazou'; end if;
  select count(*) into n from public.demande_counterpart_profiles(array[v_dem]); if n <> 0 then failures := failures || text 'T1h demande_counterpart_profiles vazou'; end if;
  if public.can_read_locataire_document(b) then failures := failures || text 'T1i can_read_locataire_document(B) true para A'; end if;
  if public.can_access_edl(v_edl) then failures := failures || text 'T1j can_access_edl true para A'; end if;
  reset role;

  -- conferencia final (como postgres): nada de B foi alterado
  if (select full_name from public."Users_Client" where id = b) <> 'Zz zz.t1.b@habitafrance.test' then failures := failures || text 'T1k Users_Client de B alterado'; end if;
  if (select count(*) from public."Messages" where demande_id = v_dem) <> 1 then failures := failures || text 'T1l mensagens do fio alteradas'; end if;
  if (select count(*) from public."Documents_Locataire" where owner_id = b) <> 1 then failures := failures || text 'T1m documentos de B alterados'; end if;
  if (select actif from public."Documents_Locataire" where owner_id = b) is not true then failures := failures || text 'T1n documento de B desativado'; end if;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t1 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t1 : OK (T1a-T1n)';
end $t$;
rollback;
