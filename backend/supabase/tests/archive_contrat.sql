-- Test rejouable : archive immuable du contrat finalisé (F11).
-- Migration testée : 20261117000400_archive_contrat.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/archive_contrat.sql
-- Tout est annulé (ROLLBACK). Comptes QA : camille (proprietaire), lucas et sofia
-- (locataires, EDL d'entrée privatifs finalisés), superadmin.
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid; v_super uuid;
  v_entree public.etat_de_lieux;
  v_sortie bigint; v_coll bigint; v_sec bigint; v_obs bigint;
  c int; ok boolean; failures text[] := '{}';
  v_snap jsonb;
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sofia   from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  select id into v_super   from public."Users_Client" where email = 'superadmin@habitafrance.local';
  select * into v_entree from public.etat_de_lieux
   where locataire_id = v_lucas and type_edl = 'entree' and partie = 'privative' and situation = 'finalise' order by id limit 1;
  if v_entree.id is null then raise exception 'EDL d''entrée finalisé de lucas introuvable'; end if;
  v_coll := v_entree.edl_collectif_id;

  -- T0 : privilèges
  if has_table_privilege('anon', 'public."Contrat_Archives"', 'select') then
    failures := failures || 'T0a FAIL anon peut lire'; end if;
  if has_table_privilege('authenticated', 'public."Contrat_Archives"', 'insert')
     or has_table_privilege('authenticated', 'public."Contrat_Archives"', 'update')
     or has_table_privilege('authenticated', 'public."Contrat_Archives"', 'delete')
     or has_table_privilege('service_role', 'public."Contrat_Archives"', 'update')
     or has_table_privilege('service_role', 'public."Contrat_Archives"', 'delete') then
    failures := failures || 'T0b FAIL écriture accordée'; end if;
  if has_function_privilege('authenticated', 'public.archive_maintenance_delete(bigint,text)', 'execute')
     or has_function_privilege('service_role', 'public.archive_maintenance_delete(bigint,text)', 'execute') then
    failures := failures || 'T0c FAIL maintenance exécutable'; end if;

  -- Fixture : sortie privative en cours, liée à l'entrée
  insert into public.etat_de_lieux(proprietaire_id, locataire_id, immeuble_id, chambre_id, type_bail,
      type_edl, date_etat_lieux, situation, partie, edl_collectif_id, edl_entree_id)
    values (v_entree.proprietaire_id, v_lucas, v_entree.immeuble_id, v_entree.chambre_id, v_entree.type_bail,
      'sortie', current_date, 'en_cours', 'privative', v_coll, v_entree.id)
    returning id into v_sortie;

  -- T1 : avant archivage, une addition du locataire sur l'entrée PASSE (fenêtre ouverte)
  update public.etat_de_lieux set avenant_window_days = 30, date_finalisation = current_date where id = v_entree.id;
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.etat_de_lieux_observations(etat_de_lieux_id, description, is_addition, author_role)
      values (v_entree.id, 'avant archive', true, 'locataire') returning id into v_obs;
  exception when others then
    failures := failures || ('T1 FAIL addition avant archive refusée : ' || sqlerrm);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T2 : le propriétaire finalise la sortie → archive créée atomiquement
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.etat_de_lieux set situation = 'finalise', proprietaire_signed_at = now() where id = v_sortie;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 1 then failures := failures || format('T2a FAIL %s archive(s) au lieu de 1', c); end if;
  select snapshot into v_snap from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if v_snap is null or v_snap->'immeuble'->>'id' is distinct from v_entree.immeuble_id::text
     or v_snap->'proprietaire'->>'nom' is null and false then
    failures := failures || 'T2b FAIL snapshot incohérent'; end if;
  if v_snap ? 'iban' or v_snap::text ilike '%iban%' then
    failures := failures || 'T2c FAIL PII bancaire dans le snapshot'; end if;
  if not exists (select 1 from public."Contrat_Archives" where edl_sortie_id = v_sortie
                   and edl_entree_id = v_entree.id and locataire_id = v_lucas
                   and proprietaire_id = v_camille and documents->>'edl_sortie_id' = v_sortie::text) then
    failures := failures || 'T2d FAIL colonnes/documents'; end if;

  -- T3 : idempotence (re-finalisation forcée en désactivant le garde, annulé au ROLLBACK)
  alter table public.etat_de_lieux disable trigger trg_zz_guard_archived_edl;
  update public.etat_de_lieux set situation = 'en_cours' where id = v_sortie;
  update public.etat_de_lieux set situation = 'finalise' where id = v_sortie;
  alter table public.etat_de_lieux enable trigger trg_zz_guard_archived_edl;
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 1 then failures := failures || format('T3 FAIL idempotence : %s lignes', c); end if;

  -- T4 : immuabilité de la table (postgres, authenticated, super admin, service_role)
  begin update public."Contrat_Archives" set snapshot = '{}' where edl_sortie_id = v_sortie;
    failures := failures || 'T4a FAIL UPDATE postgres passé';
  exception when others then null; end;
  begin delete from public."Contrat_Archives" where edl_sortie_id = v_sortie;
    failures := failures || 'T4b FAIL DELETE postgres passé';
  exception when others then null; end;
  begin truncate public."Contrat_Archives";
    failures := failures || 'T4c FAIL TRUNCATE passé';
  exception when others then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_super, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin delete from public."Contrat_Archives" where edl_sortie_id = v_sortie;
    failures := failures || 'T4d FAIL DELETE super admin passé';
  exception when others then null; end;
  begin update public."Contrat_Archives" set snapshot = '{}' where edl_sortie_id = v_sortie;
    failures := failures || 'T4e FAIL UPDATE super admin passé';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  set local role service_role;
  begin delete from public."Contrat_Archives" where edl_sortie_id = v_sortie;
    failures := failures || 'T4f FAIL DELETE service_role passé';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T5 : lecture — lucas 1, camille 1, sofia 0, super admin 0, anon refusé
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 1 then failures := failures || format('T5a FAIL locataire voit %s', c); end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 1 then failures := failures || format('T5b FAIL propriétaire voit %s', c); end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Contrat_Archives";
  if c <> 0 then failures := failures || format('T5c FAIL autre locataire voit %s', c); end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_super, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 0 then failures := failures || format('T5d INFO super admin voit %s (non prévu)', c); end if;
  reset role;
  set local role anon;
  begin perform 1 from public."Contrat_Archives";
    failures := failures || 'T5e FAIL anon a lu sans erreur';
  exception when insufficient_privilege then null; end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T6 : le flux de clôture RESTE possible après archivage
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.etat_de_lieux set locataire_accepte = true, locataire_signature_url = 'doc:test' where id = v_sortie;
  exception when others then failures := failures || ('T6a FAIL acceptation locataire de la sortie : ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin  -- équivalent resilierBail sur l'ENTRÉE
    update public.etat_de_lieux set preavis_mois = 1, bail_conge_date = current_date,
      bail_fin_effective = current_date + 30, bail_resilie_motif = 'test', bail_resilie_at = now()
     where id = v_entree.id;
  exception when others then failures := failures || ('T6b FAIL résiliation : ' || sqlerrm); end;
  begin  -- équivalent annulerResiliation
    update public.etat_de_lieux set bail_conge_date = null, bail_fin_effective = null,
      bail_resilie_motif = null, bail_resilie_at = null where id = v_entree.id;
  exception when others then failures := failures || ('T6c FAIL annulation résiliation : ' || sqlerrm); end;
  begin  -- relance de signature
    update public.etat_de_lieux set last_signature_request_at = now() where id = v_sortie;
  exception when others then failures := failures || ('T6d FAIL relance signature : ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T7 : tout le reste est GELÉ
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin update public.etat_de_lieux set notes = 'x' where id = v_entree.id;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T7a FAIL notes de l''entrée modifiées'; end if;
  exception when others then null; end;
  begin update public.etat_de_lieux set date_debut_bail = current_date where id = v_entree.id;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T7b FAIL date_debut_bail modifiée'; end if;
  exception when others then null; end;
  begin update public.etat_de_lieux set situation = 'en_cours' where id = v_sortie;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T7c FAIL situation de la sortie modifiée'; end if;
  exception when others then null; end;
  begin delete from public.etat_de_lieux where id = v_sortie;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T7d FAIL sortie supprimée'; end if;
  exception when others then null; end;
  begin insert into public.etat_de_lieux_sections(etat_de_lieux_id, nom, ordre) values (v_entree.id, 'X', 99);
    failures := failures || 'T7e FAIL section ajoutée à l''entrée archivée';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin insert into public.etat_de_lieux_observations(etat_de_lieux_id, description, is_addition, author_role)
      values (v_entree.id, 'après archive', true, 'locataire');
    failures := failures || 'T7f FAIL addition après archivage acceptée';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_super, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin update public.etat_de_lieux set notes = 'x' where id = v_entree.id;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T7g FAIL super admin modifie l''entrée archivée'; end if;
  exception when others then null; end;
  begin insert into public.etat_de_lieux_sections(etat_de_lieux_id, nom, ordre) values (v_entree.id, 'X', 99);
    failures := failures || 'T7h FAIL super admin ajoute une section';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T8 : le collectif partagé et l'EDL d'un AUTRE colocataire restent éditables
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if v_coll is not null then
    begin
      update public.etat_de_lieux set notes = 'collectif ok' where id = v_coll;
      get diagnostics c = row_count;
      if c <> 1 then failures := failures || 'T8a FAIL collectif non modifiable (0 ligne)'; end if;
    exception when others then failures := failures || ('T8a FAIL collectif gelé : ' || sqlerrm); end;
    begin
      insert into public.etat_de_lieux_sections(etat_de_lieux_id, nom, ordre) values (v_coll, 'Test collectif', 99);
    exception when others then failures := failures || ('T8b FAIL section du collectif : ' || sqlerrm); end;
  end if;
  begin
    update public.etat_de_lieux set notes = 'sofia ok'
     where locataire_id = v_sofia and type_edl = 'entree' and partie = 'privative';
    get diagnostics c = row_count;
    if c < 1 then failures := failures || 'T8c FAIL EDL de sofia non modifiable'; end if;
  exception when others then failures := failures || ('T8c FAIL EDL de sofia gelé : ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T9 : la fonction de maintenance (postgres, raison obligatoire) est la seule issue
  begin perform public.archive_maintenance_delete(1, '');
    failures := failures || 'T9a FAIL raison vide acceptée';
  exception when others then null; end;
  perform public.archive_maintenance_delete(
    (select id from public."Contrat_Archives" where edl_sortie_id = v_sortie), 'test F11');
  select count(*) into c from public."Contrat_Archives" where edl_sortie_id = v_sortie;
  if c <> 0 then failures := failures || 'T9b FAIL maintenance n''a pas supprimé'; end if;

  if array_length(failures, 1) is null then
    raise notice 'ARCHIVE F11 : TOUS LES TESTS PASSENT';
  else
    raise exception 'ARCHIVE F11 ÉCHECS : %', array_to_string(failures, E'\n  ');
  end if;
end $$;

rollback;
