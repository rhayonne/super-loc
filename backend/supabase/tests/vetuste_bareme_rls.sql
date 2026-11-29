-- Test rejouable : RLS de `vetuste_bareme` (ticket W3-10, Leantime #95).
-- Migration testée : 20261117000200_vetuste_bareme_lecture_locataire.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/vetuste_bareme_rls.sql
-- Tout est exécuté dans une transaction annulée (ROLLBACK).
-- Comptes QA requis : camille.dubois.qa (proprietaire), lucas.martin.qa
-- (locataire lié à camille par un EDL d'entrée actif), qa-admin (super admin —
-- sert ici de « bailleur B » SANS aucun lien avec lucas).
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_admin uuid;
  v_row bigint; v_other bigint; v_imm bigint;
  n int; v numeric;
  failures text[] := '{}';
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_admin   from public."Users_Client" where email = 'qa-admin@habitafrance.local';
  if v_camille is null or v_lucas is null or v_admin is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;
  if not exists (select 1 from public.etat_de_lieux
                  where proprietaire_id = v_camille and locataire_id = v_lucas and coalesce(actif, true)) then
    raise exception 'EDL actif camille↔lucas introuvable';
  end if;
  if exists (select 1 from public.etat_de_lieux where proprietaire_id = v_admin) then
    raise exception 'qa-admin possède un EDL : il ne peut plus servir de bailleur sans lien';
  end if;
  select id into v_imm from public."Immeubles" where owner_id = v_camille order by id limit 1;

  -- Fixtures (postgres, hors RLS) : barème de Camille + barème d'un bailleur B.
  delete from public.vetuste_bareme where owner_id in (v_camille, v_admin, v_lucas);
  insert into public.vetuste_bareme(owner_id, categorie) values (v_camille, 'Mobilier') returning id into v_row;
  insert into public.vetuste_bareme(owner_id, categorie) values (v_camille, 'Literie');
  insert into public.vetuste_bareme(owner_id, categorie) values (v_admin, 'Mobilier') returning id into v_other;

  -- T0 : privilèges
  if has_table_privilege('anon', 'public.vetuste_bareme', 'select')
     or has_table_privilege('anon', 'public.vetuste_bareme', 'insert')
     or has_table_privilege('anon', 'public.vetuste_bareme', 'update')
     or has_table_privilege('anon', 'public.vetuste_bareme', 'delete') then
    failures := failures || text 'T0a FAIL anon a un privilège sur vetuste_bareme'; end if;
  if has_function_privilege('anon', 'public.can_read_vetuste_bareme(uuid)', 'execute') then
    failures := failures || text 'T0b FAIL anon peut exécuter can_read_vetuste_bareme'; end if;
  if not has_function_privilege('authenticated', 'public.can_read_vetuste_bareme(uuid)', 'execute') then
    failures := failures || text 'T0c FAIL authenticated sans EXECUTE'; end if;

  ------------------------------------------------------------ PROPRIÉTAIRE
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- T1 : lit le sien, pas celui d'un autre bailleur
  select count(*) into n from public.vetuste_bareme where owner_id = v_camille;
  if n <> 2 then failures := failures || format('T1a FAIL propriétaire lit %s lignes (2 attendues)', n); end if;
  select count(*) into n from public.vetuste_bareme where owner_id = v_admin;
  if n <> 0 then failures := failures || format('T1b FAIL propriétaire lit le barème d''un autre : %s', n); end if;
  -- T2 : écrit le sien (insert / update / delete)
  begin
    insert into public.vetuste_bareme(owner_id, categorie) values (v_camille, 'Autre');
  exception when others then
    failures := failures || format('T2a FAIL insert propriétaire : %s', sqlerrm);
  end;
  update public.vetuste_bareme set duree_vie_annees = 15 where id = v_row;
  get diagnostics n = row_count;
  if n <> 1 then failures := failures || format('T2b FAIL update propriétaire : %s ligne', n); end if;
  delete from public.vetuste_bareme where owner_id = v_camille and categorie = 'Autre';
  get diagnostics n = row_count;
  if n <> 1 then failures := failures || format('T2c FAIL delete propriétaire : %s ligne', n); end if;
  -- T3 : ne peut pas écrire pour un autre
  begin
    insert into public.vetuste_bareme(owner_id, categorie) values (v_admin, 'Literie');
    failures := failures || text 'T3a FAIL propriétaire insère pour un autre bailleur';
  exception when insufficient_privilege then null;
  end;
  update public.vetuste_bareme set duree_vie_annees = 99 where id = v_other;
  get diagnostics n = row_count;
  if n <> 0 then failures := failures || text 'T3b FAIL propriétaire modifie le barème d''un autre'; end if;

  ------------------------------------------------------------ LOCATAIRE LIÉ
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  -- T4 : lit le barème de SON bailleur, valeurs à jour
  select count(*) into n from public.vetuste_bareme where owner_id = v_camille;
  if n <> 2 then failures := failures || format('T4a FAIL locataire lié lit %s lignes (2 attendues)', n); end if;
  select duree_vie_annees into v from public.vetuste_bareme where id = v_row;
  if v is distinct from 15 then failures := failures || format('T4b FAIL valeur lue %s', v); end if;
  -- T5 : n'écrit PAS (insert chez le bailleur, insert pour lui-même, update, delete)
  begin
    insert into public.vetuste_bareme(owner_id, categorie) values (v_camille, 'Cuisine');
    failures := failures || text 'T5a FAIL locataire insère dans le barème du bailleur';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.vetuste_bareme(owner_id, categorie) values (v_lucas, 'Cuisine');
    failures := failures || text 'T5b FAIL locataire se sème un barème';
  exception when insufficient_privilege then null;
  end;
  update public.vetuste_bareme set duree_vie_annees = 1 where id = v_row;
  get diagnostics n = row_count;
  if n <> 0 then failures := failures || text 'T5c FAIL locataire modifie le barème'; end if;
  delete from public.vetuste_bareme where id = v_row;
  get diagnostics n = row_count;
  if n <> 0 then failures := failures || text 'T5d FAIL locataire supprime le barème'; end if;
  -- T6 : locataire SANS lien avec le bailleur B → ne lit rien, sans erreur
  select count(*) into n from public.vetuste_bareme where owner_id = v_admin;
  if n <> 0 then failures := failures || format('T6a FAIL locataire sans lien lit %s lignes', n); end if;
  select count(*) into n from public.vetuste_bareme;
  if n <> 2 then failures := failures || format('T6b FAIL lecture nue : %s lignes (2 attendues)', n); end if;
  if public.can_read_vetuste_bareme(v_admin) then
    failures := failures || text 'T6c FAIL can_read_vetuste_bareme(bailleur B) vrai'; end if;
  if public.can_read_vetuste_bareme(null) then
    failures := failures || text 'T6d FAIL can_read_vetuste_bareme(null) vrai'; end if;

  -- T7 : un décompte du bailleur B adressé à Lucas ouvre la lecture de CE barème
  reset role;
  perform set_config('request.jwt.claims', '', true);
  insert into public.vetuste_decompte(owner_id, immeuble_id, locataire_id, titre)
    values (v_admin, v_imm, v_lucas, 'test W3-10');
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.vetuste_bareme where owner_id = v_admin;
  if n <> 1 then failures := failures || format('T7 FAIL lecture via décompte : %s ligne', n); end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  delete from public.vetuste_decompte where owner_id = v_admin and titre = 'test W3-10';

  -- T8 : EDL désactivés (soft-delete) → le lien tombe, plus de lecture
  update public.etat_de_lieux set actif = false where proprietaire_id = v_camille;
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.vetuste_bareme where owner_id = v_camille;
  if n <> 0 then failures := failures || format('T8 FAIL lecture malgré EDL inactifs : %s', n); end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.etat_de_lieux set actif = true where proprietaire_id = v_camille;

  ------------------------------------------------------------ ANON
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  begin
    select count(*) into n from public.vetuste_bareme;
    if n <> 0 then failures := failures || format('T9a FAIL anon lit %s lignes', n); end if;
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.vetuste_bareme(owner_id, categorie) values (v_camille, 'Décoration');
    failures := failures || text 'T9b FAIL anon insère';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.vetuste_bareme set duree_vie_annees = 2;
    get diagnostics n = row_count;
    if n <> 0 then failures := failures || text 'T9c FAIL anon modifie'; end if;
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.vetuste_bareme;
    get diagnostics n = row_count;
    if n <> 0 then failures := failures || text 'T9d FAIL anon supprime'; end if;
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T10 : rien n'a été altéré par les tentatives refusées
  select count(*) into n from public.vetuste_bareme where owner_id = v_camille;
  select duree_vie_annees into v from public.vetuste_bareme where id = v_row;
  if n <> 2 or v is distinct from 15 then
    failures := failures || format('T10 FAIL état final : %s lignes, durée %s', n, v); end if;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS :\n%', array_to_string(failures, E'\n');
  end if;
  raise notice 'vetuste_bareme_rls : T0..T10 OK';
end;
$$;

rollback;
