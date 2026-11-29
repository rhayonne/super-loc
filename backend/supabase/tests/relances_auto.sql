-- Test rejouable : relances / « en retard » automatiques (ticket W4-4, Leantime #100).
-- Migration testée : 20261116070000_relances_automatiques.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/relances_auto.sql
-- Transaction annulée (ROLLBACK) : aucune donnée conservée (le job traite aussi
-- les lignes réelles de la base pendant le test — annulé avec le reste).
-- Comptes QA requis : camille.dubois.qa (proprietaire), lucas.martin.qa et
-- sofia.bernard.qa (locataires) ; lucas a un EDL d'entrée (cas « preneur »).
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid;
  v_edl bigint;
  v_today date := (now() at time zone 'Europe/Paris')::date;
  r_retard bigint; r_bientot bigint; r_loin bigint; r_recu bigint; r_solde0 bigint;
  r_partiel bigint; r_payer bigint; r_preneur bigint; r_jour bigint; r_manuel bigint;
  r_off1 bigint; r_off2 bigint;
  res jsonb; c int; t text; b text; s text; ts timestamptz;
  ids bigint[];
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

  -- T0 : privilèges
  if has_function_privilege('anon', 'public.process_echeances_relances()', 'execute') then
    failures := failures || 'T0a FAIL anon peut exécuter le job'; end if;
  if has_function_privilege('authenticated', 'public.process_echeances_relances()', 'execute') then
    failures := failures || 'T0b FAIL authenticated peut exécuter le job'; end if;
  if not has_function_privilege('service_role', 'public.process_echeances_relances()', 'execute') then
    failures := failures || 'T0c FAIL service_role ne peut pas exécuter le job'; end if;
  if has_table_privilege('anon', 'public."Proprietaire_Settings"', 'select') then
    failures := failures || 'T0d FAIL anon peut lire Proprietaire_Settings'; end if;

  -- Point de départ : camille n'a AUCUNE ligne de réglage (défaut = activé)
  delete from public."Proprietaire_Settings" where owner_id = v_camille;

  -- Fixtures (postgres, hors RLS)
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today - 5, 'a_recevoir') returning id into r_retard;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today + 2, 'a_recevoir') returning id into r_bientot;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today + 10, 'a_recevoir') returning id into r_loin;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu)
    values (v_camille, v_lucas, 450, v_today - 5, 'recu', 450) returning id into r_recu;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu)
    values (v_camille, v_lucas, 450, v_today - 5, 'a_recevoir', 450) returning id into r_solde0;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, montant_recu)
    values (v_camille, v_lucas, 450, v_today - 5, 'a_recevoir', 200) returning id into r_partiel;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, sens, notes)
    values (v_camille, v_lucas, 450, v_today - 5, 'a_recevoir', 'payer', 'Remboursement de la caution') returning id into r_payer;
  insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id, montant, date_echeance, statut)
    values (v_camille, null, v_edl, 450, v_today - 5, 'a_recevoir') returning id into r_preneur;
  insert into public.etat_de_lieux_preneurs(etat_de_lieux_id, locataire_id, nom, adresse, ordre)
    values (v_edl, v_sofia, 'Sofia Bernard', '', 99);
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today, 'a_recevoir') returning id into r_jour;
  -- déjà « en retard » à la main, jamais relancée
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today - 20, 'en_retard') returning id into r_manuel;
  ids := array[r_retard, r_bientot, r_loin, r_recu, r_solde0, r_partiel, r_payer,
               r_preneur, r_jour, r_manuel];

  ------------------------------------------------------------ 1re EXÉCUTION (activé par défaut)
  res := public.process_echeances_relances();

  -- T1 : échéance dépassée → en_retard + 1 notif locataire + 1 notif propriétaire
  select statut, derniere_relance_at into s, ts from public."Recettes" where id = r_retard;
  if s <> 'en_retard' then failures := failures || format('T1a FAIL statut %s', s); end if;
  if ts is null then failures := failures || 'T1b FAIL derniere_relance_at vide'; end if;
  select count(*), max(title), max(body) into c, t, b from public."Notifications"
   where recette_id = r_retard and recipient_id = v_lucas and type = 'echeance_en_retard';
  if c <> 1 then failures := failures || format('T1c FAIL %s notif locataire', c); end if;
  if t <> 'Échéance en retard' then failures := failures || format('T1d FAIL titre %s', t); end if;
  if b not like '%450,00 €%' or b not like '%' || to_char(v_today - 5, 'DD/MM/YYYY') || '%' then
    failures := failures || format('T1e FAIL corps %s', b); end if;
  select count(*) into c from public."Notifications"
   where recette_id = r_retard and recipient_id = v_camille and type = 'echeance_en_retard';
  if c <> 1 then failures := failures || format('T1f FAIL %s notif propriétaire', c); end if;
  select count(*) into c from public."Notifications"
   where recette_id = r_retard and recipient_id not in (v_lucas, v_camille);
  if c <> 0 then failures := failures || 'T1g FAIL notification adressée à un tiers'; end if;
  select count(*) into c from public."Notifications"
   where recette_id = any(ids) and etat_de_lieux_id is not null;
  if c <> 0 then failures := failures || 'T1h FAIL etat_de_lieux_id renseigné'; end if;

  -- T2 : J-3 → rappel au locataire seul, statut inchangé
  select statut, rappel_envoye_at into s, ts from public."Recettes" where id = r_bientot;
  if s <> 'a_recevoir' or ts is null then failures := failures || format('T2a FAIL %s / %s', s, ts); end if;
  select count(*) into c from public."Notifications"
   where recette_id = r_bientot and recipient_id = v_lucas and type = 'echeance_rappel';
  if c <> 1 then failures := failures || format('T2b FAIL %s rappel(s)', c); end if;
  select count(*) into c from public."Notifications"
   where recette_id = r_bientot and recipient_id = v_camille;
  if c <> 0 then failures := failures || 'T2c FAIL propriétaire notifié du rappel'; end if;
  -- échéance du jour : rappel, PAS en retard
  select statut into s from public."Recettes" where id = r_jour;
  select count(*) into c from public."Notifications" where recette_id = r_jour and type = 'echeance_rappel';
  if s <> 'a_recevoir' or c <> 1 then failures := failures || format('T2d FAIL jour J : %s / %s', s, c); end if;

  -- T3 : rien pour J+10, soldée, solde 0, sens payer
  select count(*) into c from public."Notifications"
   where recette_id in (r_loin, r_recu, r_solde0, r_payer);
  if c <> 0 then failures := failures || format('T3a FAIL %s notif sur lignes à ignorer', c); end if;
  select count(*) into c from public."Recettes"
   where id in (r_loin, r_solde0, r_payer) and (statut <> 'a_recevoir'
         or rappel_envoye_at is not null or derniere_relance_at is not null);
  if c <> 0 then failures := failures || 'T3b FAIL ligne à ignorer modifiée'; end if;
  select statut into s from public."Recettes" where id = r_recu;
  if s <> 'recu' then failures := failures || 'T3c FAIL ligne soldée modifiée'; end if;

  -- T4 : paiement partiel → en retard sur le SOLDE (250,00 €)
  select statut into s from public."Recettes" where id = r_partiel;
  select max(body) into b from public."Notifications"
   where recette_id = r_partiel and recipient_id = v_lucas;
  if s <> 'en_retard' or b is null or b not like '%250,00 €%' or b like '%450,00%' then
    failures := failures || format('T4 FAIL partiel : %s / %s', s, b); end if;

  -- T5 : ligne sans locataire_id → preneur (sofia), pas lucas
  select count(*) into c from public."Notifications" where recette_id = r_preneur and recipient_id = v_sofia;
  if c <> 1 then failures := failures || format('T5a FAIL sofia %s', c); end if;
  select count(*) into c from public."Notifications" where recette_id = r_preneur and recipient_id = v_lucas;
  if c <> 0 then failures := failures || 'T5b FAIL lucas notifié (pas preneur de la ligne)'; end if;

  -- T6 : « en retard » manuel jamais relancé → relance locataire seul
  select count(*), max(title) into c, t from public."Notifications"
   where recette_id = r_manuel and recipient_id = v_lucas and type = 'echeance_en_retard';
  if c <> 1 or t <> 'Rappel : échéance en retard' then
    failures := failures || format('T6a FAIL %s / %s', c, t); end if;
  select count(*) into c from public."Notifications" where recette_id = r_manuel and recipient_id = v_camille;
  if c <> 0 then failures := failures || 'T6b FAIL propriétaire notifié d''une relance'; end if;

  ------------------------------------------------------------ 2e EXÉCUTION : aucun doublon
  select count(*) into c from public."Notifications" where recette_id = any(ids);
  res := public.process_echeances_relances();
  if (res->>'notifications')::int <> 0 or (res->>'mises_en_retard')::int <> 0
     or (res->>'rappels')::int <> 0 or (res->>'relances')::int <> 0 then
    failures := failures || format('T7a FAIL 2e exécution non neutre : %s', res); end if;
  if (select count(*) from public."Notifications" where recette_id = any(ids)) <> c then
    failures := failures || 'T7b FAIL doublon de notification'; end if;

  -- T8 : relance au plus tous les 7 jours
  update public."Recettes" set derniere_relance_at = now() - interval '6 days' where id = r_retard;
  res := public.process_echeances_relances();
  if (res->>'relances')::int <> 0 then failures := failures || 'T8a FAIL relance avant 7 jours'; end if;
  --   8 jours, notification précédente encore NON LUE → pas de doublon
  update public."Recettes" set derniere_relance_at = now() - interval '8 days' where id = r_retard;
  res := public.process_echeances_relances();
  select count(*) into c from public."Notifications" where recette_id = r_retard and recipient_id = v_lucas;
  if c <> 1 then failures := failures || format('T8b FAIL doublon non lu (%s)', c); end if;
  --   8 jours, notification LUE → 1 nouvelle relance au locataire, rien au propriétaire
  update public."Notifications" set is_read = true where recette_id = r_retard;
  update public."Recettes" set derniere_relance_at = now() - interval '8 days' where id = r_retard;
  res := public.process_echeances_relances();
  select count(*) into c from public."Notifications"
   where recette_id = r_retard and recipient_id = v_lucas and not is_read
     and title = 'Rappel : échéance en retard';
  if c <> 1 then failures := failures || format('T8c FAIL relance après 8 j (%s)', c); end if;
  select count(*) into c from public."Notifications" where recette_id = r_retard and recipient_id = v_camille;
  if c <> 1 then failures := failures || format('T8d FAIL propriétaire re-notifié (%s)', c); end if;

  ------------------------------------------------------------ RLS du réglage (camille le coupe elle-même)
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public."Proprietaire_Settings"(owner_id, relances_auto) values (v_camille, false)
    on conflict (owner_id) do update set relances_auto = excluded.relances_auto;
  select count(*) into c from public."Proprietaire_Settings";
  if c <> 1 then failures := failures || format('T9a FAIL camille voit %s ligne(s)', c); end if;
  begin perform public.process_echeances_relances();
    failures := failures || 'T9b FAIL un utilisateur connecté a exécuté le job';
  exception when insufficient_privilege then null; end;
  reset role;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Proprietaire_Settings";
  if c <> 0 then failures := failures || 'T9c FAIL lucas lit le réglage de camille'; end if;
  update public."Proprietaire_Settings" set relances_auto = true where owner_id = v_camille;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || 'T9d FAIL lucas a modifié le réglage de camille'; end if;
  begin
    insert into public."Proprietaire_Settings"(owner_id, relances_auto) values (v_camille, true)
      on conflict (owner_id) do update set relances_auto = true;
    failures := failures || 'T9e FAIL lucas a écrit pour camille';
  exception when others then null; end;
  begin
    insert into public."Proprietaire_Settings"(owner_id) values (v_sofia);
    failures := failures || 'T9f FAIL lucas a créé une ligne pour sofia';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  ------------------------------------------------------------ RÉGLAGE COUPÉ : rien
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today - 5, 'a_recevoir') returning id into r_off1;
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut)
    values (v_camille, v_lucas, 450, v_today + 1, 'a_recevoir') returning id into r_off2;
  update public."Recettes" set derniere_relance_at = now() - interval '30 days' where id = r_manuel;
  update public."Notifications" set is_read = true where recette_id = r_manuel;
  select count(*) into c from public."Notifications" where recette_id = r_manuel;

  res := public.process_echeances_relances();

  if (select count(*) from public."Notifications" where recette_id in (r_off1, r_off2)) <> 0 then
    failures := failures || 'T10a FAIL notification envoyée malgré le réglage coupé'; end if;
  if (select count(*) from public."Recettes" where id in (r_off1, r_off2)
        and (statut <> 'a_recevoir' or rappel_envoye_at is not null
             or derniere_relance_at is not null)) <> 0 then
    failures := failures || 'T10b FAIL ligne modifiée malgré le réglage coupé'; end if;
  if (select count(*) from public."Notifications" where recette_id = r_manuel) <> c then
    failures := failures || 'T10c FAIL relance envoyée malgré le réglage coupé'; end if;

  -- T11 : réactivé → la ligne en attente est traitée
  update public."Proprietaire_Settings" set relances_auto = true where owner_id = v_camille;
  if (select updated_at from public."Proprietaire_Settings" where owner_id = v_camille) is null then
    failures := failures || 'T11a FAIL updated_at'; end if;
  res := public.process_echeances_relances();
  select statut into s from public."Recettes" where id = r_off1;
  select count(*) into c from public."Notifications" where recette_id = r_off1;
  if s <> 'en_retard' or c <> 2 then
    failures := failures || format('T11b FAIL après réactivation : %s / %s notif', s, c); end if;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS :\n%', array_to_string(failures, E'\n');
  end if;
  raise notice 'relances_auto : T0..T11 OK';
end;
$$;

rollback;
