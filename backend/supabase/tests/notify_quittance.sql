-- Test rejouable : notification « quittance disponible » (ticket W4-3, Leantime #99).
-- Migration testée : 20261116060000_notify_quittance_disponible.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/notify_quittance.sql
-- Transaction annulée (ROLLBACK) : aucune donnée conservée. Comptes QA requis :
--   camille.dubois.qa (proprietaire), lucas.martin.qa et sofia.bernard.qa
--   (locataires) ; lucas a un EDL d'entrée (utilisé pour le cas « preneur »).
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid;
  v_edl bigint;
  v_loyer bigint; v_depot bigint; v_part bigint; v_attente bigint;
  v_remb bigint; v_autre bigint; v_commune bigint;
  n int; c int; t text; b text;
  failures text[] := '{}';
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sofia   from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  if v_camille is null or v_lucas is null or v_sofia is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;
  select id into v_edl from public.etat_de_lieux
   where locataire_id = v_lucas and type_edl = 'entree' and coalesce(actif, true) order by id limit 1;
  if v_edl is null then raise exception 'EDL de lucas introuvable'; end if;

  -- Fixtures (postgres, hors RLS)
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu, date_paiement, mode_paiement)
    values (v_camille, v_lucas, 450, '2026-12-01', 'recu', 450, '2026-12-02', 'virement') returning id into v_loyer;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu, notes)
    values (v_camille, v_lucas, 450, '2026-12-01', 'recu', 450, 'Dépôt de garantie (caution) [test W4-3]') returning id into v_depot;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu)
    values (v_camille, v_lucas, 450, '2027-01-01', 'a_recevoir', 200) returning id into v_part;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, '2027-02-01', 'a_recevoir') returning id into v_attente;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, sens, notes)
    values (v_camille, v_lucas, 450, '2027-03-01', 'recu', 'payer', 'Remboursement de la caution') returning id into v_remb;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, notes)
    values (v_camille, v_lucas, 80, '2027-03-01', 'recu', 'Décompte de vétusté') returning id into v_autre;
  -- Ligne SANS locataire_id rattachée à l'EDL de lucas + un preneur = sofia (repli preneurs)
  insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id, montant, date_echeance, statut, montant_recu)
    values (v_camille, null, v_edl, 450, '2027-04-01', 'recu', 450) returning id into v_commune;
  insert into public.etat_de_lieux_preneurs(etat_de_lieux_id, locataire_id, nom, adresse, ordre)
    values (v_edl, v_sofia, 'Sofia Bernard', '', 99);

  ------------------------------------------------------------ CAMILLE (propriétaire)
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1 : loyer soldé → 1 notification, destinataire = lucas (dérivé de la ligne)
  n := public.notify_quittance_disponible(v_loyer);
  if n <> 1 then failures := failures || format('T1a FAIL %s notification(s) (attendu 1)', n); end if;
  reset role;
  select count(*), max(title), max(body) into c, t, b from public."Notifications"
   where recette_id = v_loyer and recipient_id = v_lucas and type = 'quittance_disponible';
  if c <> 1 then failures := failures || format('T1b FAIL %s ligne(s) pour lucas', c); end if;
  if t <> 'Votre quittance de décembre 2026 est disponible' then
    failures := failures || format('T1c FAIL titre : %s', t);
  end if;
  select count(*) into c from public."Notifications" where recette_id = v_loyer and recipient_id <> v_lucas;
  if c <> 0 then failures := failures || 'T1d FAIL notification adressée à un tiers'; end if;
  select count(*) into c from public."Notifications" where recette_id = v_loyer and etat_de_lieux_id is not null;
  if c <> 0 then failures := failures || 'T1e FAIL etat_de_lieux_id renseigné (ouvrirait le pop-up du bail)'; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T2 : idempotence (non lue) puis nouvelle notification une fois lue
  n := public.notify_quittance_disponible(v_loyer);
  if n <> 0 then failures := failures || format('T2a FAIL doublon créé (%s)', n); end if;
  reset role;
  update public."Notifications" set is_read = true where recette_id = v_loyer;
  set local role authenticated;
  n := public.notify_quittance_disponible(v_loyer);
  if n <> 1 then failures := failures || format('T2b FAIL pas de nouvelle notification après lecture (%s)', n); end if;

  -- T3 : dépôt → titre « reçu de dépôt » ; partiel → « reçu de paiement »
  n := public.notify_quittance_disponible(v_depot);
  n := n + public.notify_quittance_disponible(v_part);
  reset role;
  select title into t from public."Notifications" where recette_id = v_depot;
  if t <> 'Votre reçu de dépôt de garantie est disponible' then failures := failures || format('T3a FAIL %s', t); end if;
  select title into t from public."Notifications" where recette_id = v_part;
  if t <> 'Votre reçu de paiement de janvier 2027 est disponible' then failures := failures || format('T3b FAIL %s', t); end if;
  set local role authenticated;

  -- T4 : refus (rien d'encaissé / remboursement / autre nature / ligne inconnue)
  begin perform public.notify_quittance_disponible(v_attente);
    failures := failures || 'T4a FAIL ligne sans paiement acceptée';
  exception when others then null; end;
  begin perform public.notify_quittance_disponible(v_remb);
    failures := failures || 'T4b FAIL remboursement accepté';
  exception when others then null; end;
  begin perform public.notify_quittance_disponible(v_autre);
    failures := failures || 'T4c FAIL décompte de vétusté accepté';
  exception when others then null; end;
  begin perform public.notify_quittance_disponible(-1);
    failures := failures || 'T4d FAIL ligne inconnue acceptée';
  exception when others then null; end;

  -- T5 : repli preneurs (ligne sans locataire_id) → sofia, pas lucas
  n := public.notify_quittance_disponible(v_commune);
  if n <> 1 then failures := failures || format('T5a FAIL %s notification(s) (attendu 1 : preneur sofia)', n); end if;
  reset role;
  select count(*) into c from public."Notifications" where recette_id = v_commune and recipient_id = v_sofia;
  if c <> 1 then failures := failures || 'T5b FAIL sofia (preneur) non notifiée'; end if;
  select count(*) into c from public."Notifications" where recette_id = v_commune and recipient_id = v_lucas;
  if c <> 0 then failures := failures || 'T5c FAIL lucas notifié alors qu''il n''est pas preneur de la ligne'; end if;

  ------------------------------------------------------------ TIERS REFUSÉS
  -- T6 : le locataire concerné ne peut pas se notifier lui-même
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.notify_quittance_disponible(v_loyer);
    failures := failures || 'T6a FAIL le locataire a déclenché la notification';
  exception when others then null; end;
  reset role;

  -- T7 : un autre locataire non plus
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.notify_quittance_disponible(v_loyer);
    failures := failures || 'T7a FAIL un tiers a déclenché la notification';
  exception when others then null; end;
  reset role;

  -- T8 : anonyme : EXECUTE révoqué
  set local role anon;
  begin perform public.notify_quittance_disponible(v_loyer);
    failures := failures || 'T8 FAIL anon peut exécuter la RPC';
  exception when insufficient_privilege then null; end;
  reset role;

  -- T9 : lecture RLS — sofia ne voit pas la notification de lucas
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Notifications" where recette_id = v_loyer;
  if c <> 0 then failures := failures || 'T9 FAIL un tiers lit la notification de lucas'; end if;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS notify_quittance :\n%', array_to_string(failures, E'\n');
  end if;
  raise notice 'OK — notify_quittance : 9 groupes de contrôles passés';
end $$;

rollback;
