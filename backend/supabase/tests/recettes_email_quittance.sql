-- Test rejouable : anti-spam de l'e-mail quittance (W4-3, send-quittance).
-- Migration testée : 20261117000800_recettes_email_quittance.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/recettes_email_quittance.sql
-- Transaction annulée (ROLLBACK) : aucune donnée conservée. Compte QA requis :
--   camille.dubois.qa (proprietaire), lucas.martin.qa (locataire).
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_rec bigint;
  ok boolean; failures text[] := '{}';
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  if v_camille is null or v_lucas is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu, date_paiement, mode_paiement)
    values (v_camille, v_lucas, 450, '2026-12-01', 'recu', 450, '2026-12-02', 'virement')
    returning id into v_rec;

  -- Service role : seule habilitée à appeler les fonctions
  set local role service_role;

  ok := public.claim_quittance_email(v_rec, 'quittance');
  if not ok then failures := failures || 'T1 FAIL : 1er envoi refusé'; end if;

  ok := public.claim_quittance_email(v_rec, 'quittance');
  if ok then failures := failures || 'T2 FAIL : 2e envoi < 24 h autorisé (spam)'; end if;

  ok := public.claim_quittance_email(v_rec, 'depot');
  if not ok then failures := failures || 'T3 FAIL : autre type de document refusé'; end if;

  perform public.release_quittance_email(v_rec, 'quittance');
  ok := public.claim_quittance_email(v_rec, 'quittance');
  if not ok then failures := failures || 'T4 FAIL : nouvel essai après release refusé'; end if;

  reset role;
  -- Dernier envoi vieux de 25 h → à nouveau autorisé
  update public."Recettes_Email_Quittance"
     set last_sent_at = now() - interval '25 hours'
   where recette_id = v_rec and doc_type = 'quittance';
  set local role service_role;
  ok := public.claim_quittance_email(v_rec, 'quittance');
  if not ok then failures := failures || 'T5 FAIL : envoi > 24 h refusé'; end if;

  -- Type inconnu → contrainte CHECK
  begin
    perform public.claim_quittance_email(v_rec, 'pirate');
    failures := failures || 'T6 FAIL : doc_type inconnu accepté';
  exception when check_violation then null; end;

  reset role;

  -- Camille (authenticated) ne peut ni appeler les fonctions ni lire la table
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.claim_quittance_email(v_rec, 'quittance');
    failures := failures || 'T7 FAIL : authenticated a pu appeler claim_quittance_email';
  exception when insufficient_privilege then null; end;
  begin
    perform 1 from public."Recettes_Email_Quittance" limit 1;
    failures := failures || 'T8 FAIL : authenticated a pu lire la table';
  exception when insufficient_privilege then null; end;
  reset role;

  -- anon non plus
  set local role anon;
  begin
    perform public.claim_quittance_email(v_rec, 'quittance');
    failures := failures || 'T9 FAIL : anon a pu appeler claim_quittance_email';
  exception when insufficient_privilege then null; end;
  reset role;

  -- Suppression de la ligne → cascade
  delete from public."Recettes" where id = v_rec;
  if exists (select 1 from public."Recettes_Email_Quittance" where recette_id = v_rec) then
    failures := failures || 'T10 FAIL : cascade absente';
  end if;

  if array_length(failures, 1) is null then
    raise notice 'recettes_email_quittance : TOUS LES TESTS PASSENT (T1..T10)';
  else
    raise exception E'ÉCHECS :\n%', array_to_string(failures, E'\n');
  end if;
end $$;

rollback;
