-- Test rejouable : génération des échéances d'un bail (ticket W0-4, Leantime #74).
-- Migration testée : 20261116010000_generer_echeances_bail.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/echeances_bail.sql
-- Tout est exécuté dans une transaction annulée (ROLLBACK) : aucune donnée
-- n'est conservée. Prérequis (données QA locales) : lucas.martin.qa (locataire)
-- a un EDL d'entrée au bail signé des deux côtés (bail individuel, 12 mois, loyer
-- chambre) ; sofia.bernard.qa (locataire) n'est NI locataire NI preneur de cet
-- EDL ; camille.dubois.qa est la propriétaire ; qa-admin est super admin.
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid; v_admin uuid;
  v_edl bigint;       -- EDL de lucas
  v_edl_sofia bigint; -- EDL de sofia (contrôle : le wrapper ne la laisse pas à lucas)
  r jsonb; n int; n2 int; m numeric;
  failures text[] := '{}';

begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sofia   from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  select id into v_admin   from public."Users_Client" where email = 'qa-admin@habitafrance.local';
  if v_camille is null or v_lucas is null or v_sofia is null or v_admin is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;
  select id into v_edl from public.etat_de_lieux
   where locataire_id = v_lucas and type_edl = 'entree' and coalesce(actif, true)
     and bail_proprietaire_signature_url is not null
     and bail_locataire_signature_url is not null
   order by id limit 1;
  select id into v_edl_sofia from public.etat_de_lieux
   where locataire_id = v_sofia and type_edl = 'entree' and coalesce(actif, true)
     and bail_proprietaire_signature_url is not null
     and bail_locataire_signature_url is not null
   order by id limit 1;
  if v_edl is null or v_edl_sofia is null then
    raise exception 'EDL QA signés introuvables (lucas=%, sofia=%)', v_edl, v_edl_sofia;
  end if;

  -- ── T0 : règle du nombre de mois (miroir de computeBailMonths) ──────────────
  if public.bail_months_count('2026-12-01', '2027-11-30', null) <> 12 then failures := failures || 'T0a 01/12/26→30/11/27 ≠ 12'; end if;
  if public.bail_months_count('2026-03-15', '2027-03-14', null) <> 12 then failures := failures || 'T0b 15/03/26→14/03/27 ≠ 12'; end if;
  if public.bail_months_count('2026-12-01', '2027-12-01', null) <> 13 then failures := failures || 'T0c 01/12/26→01/12/27 ≠ 13'; end if;
  if public.bail_months_count('2026-12-01', '2026-12-01', null) <> 1  then failures := failures || 'T0d fin=début ≠ 1'; end if;
  if public.bail_months_count('2026-01-31', '2026-01-31', null) <> 1  then failures := failures || 'T0e 31/01 fin=début ≠ 1'; end if;
  if public.bail_months_count('2026-12-01', '2027-11-30', 6)    <> 6  then failures := failures || 'T0f durée prioritaire'; end if;
  if public.bail_months_count('2026-12-01', null, null)         <> 0  then failures := failures || 'T0g ni durée ni fin ≠ 0'; end if;
  if public.bail_months_count('2026-12-01', '2026-11-01', null) <> 0  then failures := failures || 'T0h fin<début ≠ 0'; end if;

  -- ── T1 : idempotence (le rattrapage de la migration a déjà tout généré) ──────
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  r := public.generate_bail_echeances_core(v_edl);
  select count(*) into n2 from public."Recettes" where etat_de_lieux_id = v_edl;
  if r->>'result' <> 'already_exists' or (r->>'inserted')::int <> 0 or n2 <> n then
    failures := failures || format('T1 idempotence : %s (avant %s, après %s)', r, n, n2);
  end if;

  -- ── T2 : un trou est comblé SANS toucher aux lignes existantes/payées ───────
  update public."Recettes" set statut = 'recu', date_paiement = '2026-12-02', montant = 999
   where etat_de_lieux_id = v_edl and date_echeance = '2027-01-01' and notes is null;
  delete from public."Recettes" where etat_de_lieux_id = v_edl and date_echeance = '2027-05-01';
  r := public.generate_bail_echeances_core(v_edl);
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  select montant into m from public."Recettes"
   where etat_de_lieux_id = v_edl and date_echeance = '2027-01-01' and notes is null;
  if r->>'result' <> 'generated' or (r->>'inserted')::int <> 1 or n <> 13 or m <> 999 then
    failures := failures || format('T2 comblement : %s, n=%s, montant payé=%s', r, n, m);
  end if;

  -- ── T3 : le VRAI scénario du bug — le LOCATAIRE signe en dernier ─────────────
  -- (sous rôle authenticated, auth.uid() = lucas : la RLS interdit l'INSERT direct
  -- dans Recettes, seul le trigger SECURITY DEFINER peut générer)
  delete from public."Recettes" where etat_de_lieux_id = v_edl;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id, montant, date_echeance)
      values (v_camille, v_lucas, v_edl, 1, '2030-01-01');
    failures := failures || 'T3a le locataire a pu INSERT directement dans Recettes (RLS cassée)';
  exception when insufficient_privilege or others then
    null; -- attendu : refusé par RLS / garde
  end;
  update public.etat_de_lieux
     set bail_locataire_signature_url = bail_locataire_signature_url
   where id = v_edl;
  reset role;
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  if n <> 13 then failures := failures || format('T3b trigger (locataire en dernier) : %s lignes au lieu de 13', n); end if;
  select count(*) into n from public."Recettes"
   where etat_de_lieux_id = v_edl and notes like 'Dépôt de garantie%' and montant = 420;
  if n <> 1 then failures := failures || 'T3c dépôt attendu : 1 ligne de 420'; end if;

  -- « toucher » à nouveau la signature : aucun doublon
  update public.etat_de_lieux
     set bail_locataire_signature_url = bail_locataire_signature_url,
         bail_proprietaire_signature_url = bail_proprietaire_signature_url
   where id = v_edl;
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  if n <> 13 then failures := failures || format('T3d doublons après re-touche : %s', n); end if;

  -- ── T4 : garde du wrapper ────────────────────────────────────────────────────
  -- locataire de l'EDL, propriétaire, super admin : autorisés
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.generate_bail_echeances(v_edl);
  if r->>'result' <> 'already_exists' then failures := failures || format('T4a locataire : %s', r); end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  r := public.generate_bail_echeances(v_edl);
  if r->>'result' <> 'already_exists' then failures := failures || format('T4b propriétaire : %s', r); end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  r := public.generate_bail_echeances(v_edl);
  if r->>'result' <> 'already_exists' then failures := failures || format('T4c super admin : %s', r); end if;

  -- un AUTRE utilisateur (sofia, ni locataire ni preneur de l'EDL de lucas) : refusé
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  r := public.generate_bail_echeances(v_edl);
  if r->>'result' <> 'not_owner' then failures := failures || format('T4d autre locataire devrait être refusé : %s', r); end if;
  -- … et lucas ne peut pas agir sur l'EDL de sofia
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  r := public.generate_bail_echeances(v_edl_sofia);
  if r->>'result' <> 'not_owner' then failures := failures || format('T4e lucas sur EDL de sofia : %s', r); end if;
  -- EDL inexistant : indistinguable d'un EDL étranger
  r := public.generate_bail_echeances(999999999);
  if r->>'result' <> 'not_owner' then failures := failures || format('T4f EDL inexistant : %s', r); end if;
  -- sans session (auth.uid() null)
  perform set_config('request.jwt.claims', '', true);
  r := public.generate_bail_echeances(v_edl);
  if r->>'result' <> 'not_owner' then failures := failures || format('T4g sans session : %s', r); end if;
  reset role;

  -- ── T5 : privilèges ──────────────────────────────────────────────────────────
  if has_function_privilege('authenticated', 'public.generate_bail_echeances_core(bigint)', 'execute')
     or has_function_privilege('anon', 'public.generate_bail_echeances_core(bigint)', 'execute') then
    failures := failures || 'T5a le core est exécutable via l''API';
  end if;
  if has_function_privilege('anon', 'public.generate_bail_echeances(bigint)', 'execute')
     or not has_function_privilege('authenticated', 'public.generate_bail_echeances(bigint)', 'execute') then
    failures := failures || 'T5b ACL du wrapper (authenticated seul)';
  end if;
  if has_function_privilege('authenticated', 'public.trg_generate_bail_echeances()', 'execute')
     or has_function_privilege('anon', 'public.trg_generate_bail_echeances()', 'execute') then
    failures := failures || 'T5c la fonction du trigger est exécutable via l''API';
  end if;

  -- ── T6 : bail résilié — les échéances supprimées ne reviennent PAS ───────────
  update public.etat_de_lieux
     set bail_conge_date = '2027-02-15', bail_fin_effective = '2027-02-15'
   where id = v_edl;
  delete from public."Recettes" where etat_de_lieux_id = v_edl and date_echeance >= '2027-03-01';
  r := public.generate_bail_echeances_core(v_edl);
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  if (r->>'inserted')::int <> 0 or n <> 4 then   -- dépôt + déc., janv., févr.
    failures := failures || format('T6 résilié : %s, n=%s (attendu 0 inséré, 4 lignes)', r, n);
  end if;
  -- un trou AVANT la fin effective reste comblé
  delete from public."Recettes" where etat_de_lieux_id = v_edl and date_echeance = '2027-01-01' and notes is null;
  r := public.generate_bail_echeances_core(v_edl);
  if (r->>'inserted')::int <> 1 then failures := failures || format('T6b trou avant fin effective : %s', r); end if;
  update public.etat_de_lieux set bail_conge_date = null, bail_fin_effective = null where id = v_edl;

  -- ── T7 : bail non signé des deux côtés → rien généré ─────────────────────────
  delete from public."Recettes" where etat_de_lieux_id = v_edl;
  update public.etat_de_lieux set bail_locataire_signature_url = null where id = v_edl;
  r := public.generate_bail_echeances_core(v_edl);
  select count(*) into n from public."Recettes" where etat_de_lieux_id = v_edl;
  if r->>'result' <> 'bail_not_fully_signed' or n <> 0 then
    failures := failures || format('T7 non signé : %s, n=%s', r, n);
  end if;

  -- ── T8 : erreurs de données ─────────────────────────────────────────────────
  update public.etat_de_lieux set bail_locataire_signature_url = 'doc:test' where id = v_edl;  -- (trigger → génère)
  delete from public."Recettes" where etat_de_lieux_id = v_edl;
  update public.etat_de_lieux set date_debut_bail = null where id = v_edl;
  r := public.generate_bail_echeances_core(v_edl);
  if r->>'result' <> 'missing_date_debut' then failures := failures || format('T8a : %s', r); end if;
  update public.etat_de_lieux set date_debut_bail = '2026-12-01', duree_bail_mois = null, date_fin_bail = null where id = v_edl;
  r := public.generate_bail_echeances_core(v_edl);
  if r->>'result' <> 'missing_duree' then failures := failures || format('T8b : %s', r); end if;
  update public.etat_de_lieux set type_edl = 'sortie' where id = v_edl;
  r := public.generate_bail_echeances_core(v_edl);
  if r->>'result' <> 'not_entree' then failures := failures || format('T8c : %s', r); end if;
  r := public.generate_bail_echeances_core(999999999);
  if r->>'result' <> 'edl_not_found' then failures := failures || format('T8d : %s', r); end if;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS (%):\n%', array_length(failures, 1), array_to_string(failures, E'\n');
  end if;
  raise notice 'OK — tous les tests de échéances_bail passent (T0..T8)';
end;
$$;

rollback;
