-- Test rejouable : adresse postale sur public."Users_Client" (ticket W2-2, #81).
-- Invariants :
--   T1  un utilisateur modifie SA propre adresse (adresse/code_postal/ville) ;
--   T2  il ne peut PAS modifier celle d'un autre (0 ligne touchée) — ni un
--       locataire, ni le bailleur lié ;
--   T3  un locataire ne lit PAS l'adresse d'un autre locataire (même colocataire
--       du même bailleur) ;
--   T4  le propriétaire lié par contrat (EDL) lit l'adresse de ses locataires ;
--   T5  le locataire lit l'adresse de SON bailleur (nécessaire au bail) ;
--   T6  le super admin lit tout ;
--   T7  le trigger guard_users_client_columns reste actif (adresse + `active`
--       dans le même UPDATE → refusé) ;
--   T8  la contrainte de longueur refuse une adresse > 300 caractères ;
--   T9  l'adresse n'apparaît pas dans demande_counterpart_profiles ;
--   T10 RPC bail_parties_adresses : sur un bail LOCATION (EDL commune sans
--       locataire_id), chaque preneur reçoit bailleur + preneurs ; sur un bail
--       INDIVIDUEL, un locataire reçoit bailleur + lui-même, JAMAIS le colocataire ;
--       un tiers sans accès et l'anonyme n'obtiennent rien.
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/users_client_adresse.sql
-- Transaction annulée (ROLLBACK) : aucune donnée conservée. Comptes QA requis :
--   camille.dubois.qa (proprietaire, bailleur d'EDL de lucas ET sofia),
--   lucas.martin.qa / sofia.bernard.qa (locataires), qa-admin (super_admin).
begin;

do $$
declare
  v_cam uuid; v_luc uuid; v_sof uuid; v_adm uuid;
  v_loc bigint; v_imm bigint; v_edl_ind bigint;
  c int;
  r text;
  failures text[] := '{}';
begin
  select id into v_cam from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_luc from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sof from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  select id into v_adm from public."Users_Client" where email = 'qa-admin@habitafrance.local';
  if v_cam is null or v_luc is null or v_sof is null or v_adm is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;

  -- Précondition : camille est bien liée à lucas et sofia par un EDL.
  select count(*) into c from public.etat_de_lieux
   where proprietaire_id = v_cam and locataire_id in (v_luc, v_sof);
  if c < 2 then
    raise exception 'Fixture manquante : camille doit avoir un EDL avec lucas ET sofia (trouvé %)', c;
  end if;

  -- Fixtures (postgres, hors RLS).
  update public."Users_Client" set adresse = null, code_postal = null, ville = null
   where id in (v_cam, v_luc, v_sof, v_adm);
  update public."Users_Client"
     set adresse = '1 rue des Tests 75001 Paris', code_postal = '75001', ville = 'Paris'
   where id = v_sof;
  update public."Users_Client"
     set adresse = '10 avenue du Bailleur 14000 Caen', code_postal = '14000', ville = 'Caen'
   where id = v_cam;

  -- Fixture T10 : EDL commune d'un bail LOCATION (locataire_id NULL), 2 preneurs.
  select immeuble_id, id into v_imm, v_edl_ind
    from public.etat_de_lieux where locataire_id = v_luc limit 1;
  insert into public.etat_de_lieux(proprietaire_id, immeuble_id, type_bail, type_edl, partie, date_etat_lieux)
    values (v_cam, v_imm, 'location', 'entree', 'commune', current_date)
    returning id into v_loc;
  insert into public.etat_de_lieux_preneurs(etat_de_lieux_id, locataire_id, nom, ordre)
    values (v_loc, v_luc, 'Lucas', 0), (v_loc, v_sof, 'Sofia', 1);

  ------------------------------------------------------------------ LUCAS
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1 : sa propre adresse.
  update public."Users_Client"
     set adresse = '5 place Lucas 14000 Caen', code_postal = '14000', ville = 'Caen'
   where id = v_luc;
  get diagnostics c = row_count;
  if c <> 1 then failures := failures || format('T1 FAIL lucas ne modifie pas sa propre adresse (%s ligne)', c); end if;
  select adresse into r from public."Users_Client" where id = v_luc;
  if r is distinct from '5 place Lucas 14000 Caen' then failures := failures || 'T1 FAIL adresse de lucas non enregistrée'; end if;

  -- T2 : celle d'un autre (sofia, colocataire du même bailleur).
  update public."Users_Client" set adresse = 'PIRATE' where id = v_sof;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || format('T2 FAIL lucas modifie l''adresse de sofia (%s ligne)', c); end if;
  update public."Users_Client" set adresse = 'PIRATE' where id = v_cam;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || format('T2 FAIL lucas modifie l''adresse de camille (%s ligne)', c); end if;

  -- T3 : lecture de l'adresse d'un autre locataire.
  select count(*) into c from public."Users_Client" where id = v_sof;
  if c <> 0 then failures := failures || format('T3 FAIL lucas voit la ligne (donc l''adresse) de sofia (%s)', c); end if;

  -- T5 : lecture de l'adresse de son bailleur.
  select adresse into r from public."Users_Client" where id = v_cam;
  if r is distinct from '10 avenue du Bailleur 14000 Caen' then
    failures := failures || format('T5 FAIL lucas ne lit pas l''adresse de son bailleur (%L)', r);
  end if;

  -- T7 : le garde-fou des colonnes privilégiées tient toujours.
  begin
    update public."Users_Client" set adresse = 'x', active = not active where id = v_luc;
    failures := failures || 'T7 FAIL adresse + active modifiés ensemble sans erreur';
  exception when insufficient_privilege then
    null; -- attendu (42501)
  end;

  -- T8 : contrainte de longueur.
  begin
    update public."Users_Client" set adresse = repeat('a', 301) where id = v_luc;
    failures := failures || 'T8 FAIL adresse de 301 caractères acceptée';
  exception when check_violation then
    null; -- attendu
  end;

  -- T9 : la RPC de messagerie ne renvoie pas d'adresse (colonnes explicites).
  select count(*) into c
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'demande_counterpart_profiles'
     and pg_get_function_result(p.oid) ~* 'adresse|code_postal|ville';
  if c <> 0 then failures := failures || 'T9 FAIL demande_counterpart_profiles expose l''adresse'; end if;

  -- T10a : bail LOCATION — lucas (preneur, aucun locataire_id sur l'EDL).
  select count(*) into c from public.bail_parties_adresses(v_loc);
  if c <> 3 then failures := failures || format('T10a FAIL bail location : %s parties (attendu 3)', c); end if;
  select adresse into r from public.bail_parties_adresses(v_loc) where user_id = v_cam;
  if r is distinct from '10 avenue du Bailleur 14000 Caen' then
    failures := failures || format('T10a FAIL preneur ne reçoit pas l''adresse du bailleur (%L)', r);
  end if;

  -- T10b : bail INDIVIDUEL (privatif de lucas) — pas de colocataire.
  select count(*) into c from public.bail_parties_adresses(v_edl_ind) where user_id = v_sof;
  if c <> 0 then failures := failures || 'T10b FAIL bail individuel : l''adresse du colocataire est renvoyée'; end if;
  select count(*) into c from public.bail_parties_adresses(v_edl_ind) where user_id in (v_cam, v_luc);
  if c <> 2 then failures := failures || format('T10b FAIL bail individuel : bailleur+locataire attendus (%s)', c); end if;

  reset role;

  -- T10c : un tiers authentifié sans accès à l'EDL.
  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public.bail_parties_adresses(v_loc);
  if c <> 0 then failures := failures || format('T10c FAIL tiers sans accès reçoit %s ligne(s)', c); end if;
  reset role;

  -- T10d : l'anonyme n'a pas le droit d'exécuter la RPC.
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  begin
    perform * from public.bail_parties_adresses(v_loc);
    failures := failures || 'T10d FAIL anon peut exécuter bail_parties_adresses';
  exception when insufficient_privilege then
    null;
  end;
  reset role;

  ------------------------------------------------------------------ CAMILLE
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_cam, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T4 : elle lit l'adresse de ses locataires liés.
  select adresse into r from public."Users_Client" where id = v_sof;
  if r is distinct from '1 rue des Tests 75001 Paris' then
    failures := failures || format('T4 FAIL camille ne lit pas l''adresse de sofia (%L)', r);
  end if;
  select adresse into r from public."Users_Client" where id = v_luc;
  if r is distinct from '5 place Lucas 14000 Caen' then
    failures := failures || format('T4 FAIL camille ne lit pas l''adresse de lucas (%L)', r);
  end if;

  -- T2 : elle ne modifie pas celle d'un locataire.
  update public."Users_Client" set adresse = 'PIRATE' where id = v_sof;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || format('T2 FAIL camille modifie l''adresse de sofia (%s ligne)', c); end if;

  -- T1 : la sienne.
  update public."Users_Client" set ville = 'Caen (modifiée)' where id = v_cam;
  get diagnostics c = row_count;
  if c <> 1 then failures := failures || 'T1 FAIL camille ne modifie pas sa propre ville'; end if;

  reset role;

  ------------------------------------------------------------------ ADMIN
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T6 : le super admin lit les adresses.
  select count(*) into c from public."Users_Client"
   where id in (v_luc, v_sof, v_cam) and adresse is not null;
  if c <> 3 then failures := failures || format('T6 FAIL super admin voit %s adresses (attendu 3)', c); end if;

  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'ECHEC users_client_adresse :\n%', array_to_string(failures, E'\n');
  end if;
  raise notice 'OK users_client_adresse : T1..T10 passent';
end;
$$;

rollback;
