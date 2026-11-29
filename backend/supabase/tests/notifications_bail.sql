-- Test rejouable : notifications du BAIL + demande de contact (ticket W3-3,
-- Leantime #88). Migration testée : 20261116020000_notifications_bail.sql.
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/notifications_bail.sql
-- Tout est exécuté dans une transaction annulée (ROLLBACK) : aucune donnée
-- n'est conservée. Comptes/données QA requis (@habitafrance.local) :
--   camille.dubois.qa (proprietaire) · lucas.martin.qa (locataire de l'EDL 4,
--   Demandes_Contact 2) · sofia.bernard.qa (locataire de l'EDL 5, sans accès à
--   l'EDL 4). EDL 4 = privatif d'entrée, bail déjà signé des 2 côtés : le test
--   remet les signatures à zéro DANS la transaction pour rejouer le scénario.
--
-- Vérifie :
--  - bail_a_signer : seulement si l'AUTRE partie n'a pas signé (règle serveur),
--    pas de doublon tant que la précédente est non lue ;
--  - bail_signe : seulement si les 2 ont signé ;
--  - echeances_creees : exactement 1 par destinataire (propriétaire + locataire)
--    à la signature finale, aucun doublon en rappelant le cœur, corps correct ;
--  - un tiers (Sofia) ne lit ni ne crée ces notifications ;
--  - notify_nouvelle_demande : nom dans le titre, extrait ≤ 120 car. échappé
--    (anti-injection Markdown), demande_id posé ; un tiers ne peut pas l'appeler.
begin;

do $$
declare
  v_cam uuid; v_luc uuid; v_sof uuid;
  c int; r jsonb; n_rec int; n_loy int; body_p text; body_l text;
  v_title text; v_body text; v_did bigint; msg_len int;
  failures text[] := '{}';
  k int := 0;
begin
  select id into v_cam from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_luc from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sof from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  if v_cam is null or v_luc is null or v_sof is null then
    raise exception 'Comptes QA introuvables';
  end if;
  if not exists (select 1 from public.etat_de_lieux where id = 4 and proprietaire_id = v_cam and locataire_id = v_luc) then
    raise exception 'EDL 4 (Camille/Lucas) introuvable';
  end if;

  -- ── État de départ : bail non signé, aucune échéance, aucune notification ──
  delete from public."Recettes" where etat_de_lieux_id = 4;
  delete from public."Notifications" where etat_de_lieux_id = 4;
  update public.etat_de_lieux
     set bail_proprietaire_signature_url = null, bail_proprietaire_signed_at = null,
         bail_locataire_signature_url = null,    bail_locataire_signed_at = null
   where id = 4;

  ---------------------------------------------------------------- CAMILLE signe en premier
  perform set_config('request.jwt.claims', json_build_object('sub', v_cam, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- Avant toute signature : « à signer » ne doit rien créer (personne n'a signé).
  perform public.notify_edl_locataire(4, 'bail_a_signer', 'Bail à signer', 'x');
  reset role;
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4 and type = 'bail_a_signer';
  if c <> 0 then failures := failures || format('T1 FAIL bail_a_signer créé alors que personne n''a signé (%s)', c); end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_cam, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.etat_de_lieux
     set bail_proprietaire_signature_url = 'sig-cam', bail_proprietaire_signed_at = now()
   where id = 4;
  perform public.notify_edl_locataire(4, 'bail_a_signer', 'Bail à signer', 'Camille a signé.');
  perform public.notify_edl_locataire(4, 'bail_a_signer', 'Bail à signer', 'Camille a signé.'); -- rejeu
  perform public.notify_edl_proprietaire(4, 'bail_a_signer', 'Bail à signer', 'x');            -- Camille a signé : rien
  perform public.notify_edl_locataire(4, 'bail_signe', 'Bail signé', 'x');                     -- pas les 2 : rien
  reset role;

  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'bail_a_signer' and recipient_id = v_luc;
  if c <> 1 then failures := failures || format('T2 FAIL Lucas a %s bail_a_signer (attendu 1, rejeu dédoublonné)', c); end if;
  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 4 and recipient_id = v_cam and type in ('bail_a_signer','bail_signe');
  if c <> 0 then failures := failures || format('T3 FAIL Camille a reçu %s notif bail alors qu''elle a signé', c); end if;
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4 and type = 'bail_signe';
  if c <> 0 then failures := failures || 'T4 FAIL bail_signe créé alors que les 2 n''ont pas signé'; end if;
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4 and type = 'echeances_creees';
  if c <> 0 then failures := failures || 'T5 FAIL echeances_creees avant la signature finale'; end if;

  ---------------------------------------------------------------- LUCAS signe en dernier
  perform set_config('request.jwt.claims', json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.etat_de_lieux
     set bail_locataire_signature_url = 'sig-luc', bail_locataire_signed_at = now()
   where id = 4;
  -- Lucas ne peut pas « demander » à Camille de signer (elle a déjà signé)…
  perform public.notify_edl_proprietaire(4, 'bail_a_signer', 'Bail à signer', 'x');
  -- … ni utiliser la RPC réservée au bailleur.
  begin
    perform public.notify_edl_locataire(4, 'bail_signe', 'Bail signé', 'x');
    failures := failures || 'T6 FAIL le locataire a pu appeler notify_edl_locataire';
  exception when others then null;
  end;
  reset role;

  select count(*) into n_rec from public."Recettes" where etat_de_lieux_id = 4;
  select count(*) into n_loy from public."Recettes"
   where etat_de_lieux_id = 4 and (notes is null or notes not like 'Dépôt de garantie%');
  if n_rec = 0 then failures := failures || 'T7 FAIL le trigger n''a pas généré d''échéances'; end if;

  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'echeances_creees';
  if c <> 2 then failures := failures || format('T8 FAIL %s echeances_creees (attendu 2 : propriétaire + locataire)', c); end if;
  select body into body_p from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'echeances_creees' and recipient_id = v_cam;
  select body into body_l from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'echeances_creees' and recipient_id = v_luc;
  if body_p is null or body_l is null then
    failures := failures || 'T9 FAIL destinataires echeances_creees (propriétaire ET locataire attendus)';
  elsif body_p <> body_l
     or body_p not like 'Bail signé par les deux parties : %' || n_loy || ' loyer%créé%— voir Finances' then
    failures := failures || format('T9 FAIL corps echeances_creees inattendu : %s (loyers=%s)', body_p, n_loy);
  end if;
  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'bail_a_signer' and recipient_id = v_cam;
  if c <> 0 then failures := failures || 'T10 FAIL bail_a_signer envoyé à Camille qui avait déjà signé'; end if;

  -- Rappel du cœur : aucune ligne manquante → rien de nouveau.
  r := public.generate_bail_echeances_core(4);
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4 and type = 'echeances_creees';
  if (r->>'inserted')::int <> 0 or c <> 2 then
    failures := failures || format('T11 FAIL rappel du cœur : inserted=%s, echeances_creees=%s (attendu 0 / 2)', r->>'inserted', c);
  end if;
  -- Une ligne supprimée puis regénérée : 1 insérée, toujours aucun doublon.
  delete from public."Recettes"
   where id = (select id from public."Recettes" where etat_de_lieux_id = 4
                and (notes is null or notes not like 'Dépôt de garantie%') order by date_echeance desc limit 1);
  r := public.generate_bail_echeances_core(4);
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4 and type = 'echeances_creees';
  if (r->>'inserted')::int <> 1 or c <> 2 then
    failures := failures || format('T12 FAIL regénération partielle : inserted=%s, echeances_creees=%s (attendu 1 / 2)', r->>'inserted', c);
  end if;

  ---------------------------------------------------------------- bail_signe (repli côté client)
  perform set_config('request.jwt.claims', json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.notify_edl_proprietaire(4, 'bail_signe', 'Bail signé', 'Lucas a signé.');
  perform public.notify_edl_proprietaire(4, 'bail_signe', 'Bail signé', 'Lucas a signé.'); -- rejeu
  reset role;
  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 4 and type = 'bail_signe' and recipient_id = v_cam;
  if c <> 1 then failures := failures || format('T13 FAIL bail_signe pour Camille = %s (attendu 1)', c); end if;

  ---------------------------------------------------------------- SOFIA (tiers)
  perform set_config('request.jwt.claims', json_build_object('sub', v_sof, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 4;
  if c <> 0 then failures := failures || format('T14 FAIL Sofia lit %s notif(s) de l''EDL 4', c); end if;
  begin
    perform public.notify_edl_proprietaire(4, 'bail_a_signer', 't', 't');
    failures := failures || 'T15 FAIL Sofia a pu notifier via notify_edl_proprietaire';
  exception when others then null; end;
  begin
    perform public.notify_edl_locataire(4, 'bail_signe', 't', 't');
    failures := failures || 'T16 FAIL Sofia a pu notifier via notify_edl_locataire';
  exception when others then null; end;
  begin
    insert into public."Notifications"(proprietaire_id, recipient_id, type, title, etat_de_lieux_id)
      values (v_sof, v_cam, 'echeances_creees', 'forge', 4);
    failures := failures || 'T17 FAIL INSERT direct autorisé';
  exception when insufficient_privilege then null; end;
  begin
    perform public.notify_bail_echeances_creees(4, true, 12);
    failures := failures || 'T18 FAIL Sofia exécute notify_bail_echeances_creees';
  exception when insufficient_privilege then null; end;
  r := public.generate_bail_echeances(4);
  if r->>'result' <> 'not_owner' then failures := failures || format('T19 FAIL generate_bail_echeances pour Sofia = %s', r->>'result'); end if;
  reset role;

  ---------------------------------------------------------------- bail location (EDL commune 3 + preneurs)
  delete from public."Notifications" where etat_de_lieux_id = 3;
  -- Indépendant des preneurs déjà présents en base QA (ex. un 3e preneur jetable,
  -- qui faisait compter 4 notifications au lieu de 3) : on repart d'une liste
  -- connue, DANS la transaction (annulée au ROLLBACK).
  delete from public.etat_de_lieux_preneurs where etat_de_lieux_id = 3;
  insert into public.etat_de_lieux_preneurs(etat_de_lieux_id, locataire_id, nom, adresse, ordre)
    values (3, v_sof, 'Sofia Bernard', '-', 0), (3, v_luc, 'Lucas Martin', '-', 1);
  perform public.notify_bail_echeances_creees(3, true, 12);
  perform public.notify_bail_echeances_creees(3, true, 12);   -- rejeu : aucun doublon
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 3 and type = 'echeances_creees';
  if c <> 3 then failures := failures || format('T27 FAIL commune : %s echeances_creees (attendu 3 = propriétaire + 2 preneurs)', c); end if;
  select count(*) into c from public."Notifications"
   where etat_de_lieux_id = 3 and type = 'echeances_creees' and recipient_id in (v_cam, v_sof, v_luc);
  if c <> 3 then failures := failures || format('T28 FAIL commune : destinataires inattendus (%s/3)', c); end if;
  -- Un tiers (non preneur, non propriétaire) ne lit rien de l'EDL 3 : on prend un autre compte.
  perform set_config('request.jwt.claims', json_build_object('sub', (select id from public."Users_Client" where email = 'locataire@habitafrance.local'), 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Notifications" where etat_de_lieux_id = 3;
  reset role;
  if c <> 0 then failures := failures || format('T29 FAIL un tiers lit %s notif(s) de l''EDL 3', c); end if;

  ---------------------------------------------------------------- notify_nouvelle_demande
  select id into v_did from public."Demandes_Contact" where id = 2 and locataire_id = v_luc;
  if v_did is null then raise exception 'Demande 2 (Lucas) introuvable'; end if;
  delete from public."Notifications" where type = 'nouvelle_demande' and demande_id = 2;
  delete from public."Messages" where demande_id = 2;
  insert into public."Messages"(demande_id, sender_id, recipient_id, body)
    values (2, v_luc, v_cam,
      '[Cliquez ici](http://malveillant.example) Bonjour,' || E'\n' ||
      'je suis très intéressé par cette chambre ' || repeat('et je serais disponible pour une visite ', 6));

  perform set_config('request.jwt.claims', json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.notify_nouvelle_demande(2);
  begin   -- un tiers ne peut pas déclencher la notification d'une demande qui n'est pas la sienne
    perform set_config('request.jwt.claims', json_build_object('sub', v_sof, 'role', 'authenticated')::text, true);
    perform public.notify_nouvelle_demande(2);
    failures := failures || 'T20 FAIL Sofia a pu notifier la demande de Lucas';
  exception when others then null; end;
  reset role;

  select title, body into v_title, v_body from public."Notifications"
   where type = 'nouvelle_demande' and demande_id = 2 and recipient_id = v_cam;
  if v_title is null then
    failures := failures || 'T21 FAIL aucune notification nouvelle_demande avec demande_id';
  else
    if v_title <> 'Nouvelle demande de contact — Lucas Martin' then
      failures := failures || format('T22 FAIL titre = %s', v_title);
    end if;
    if v_body not like '%Bonjour%' or position('« ' in v_body) = 0 then
      failures := failures || format('T23 FAIL extrait absent : %s', v_body);
    end if;
    if position('[Cliquez ici](' in v_body) > 0
       or position('\[Cliquez ici\]\(http://malveillant' in v_body) = 0 then
      failures := failures || format('T24 FAIL Markdown non échappé : %s', v_body);
    end if;
    msg_len := length(substring(v_body from '« (.*) »'));
    if msg_len is null or msg_len > 160 then   -- 120 car. + échappements
      failures := failures || format('T25 FAIL extrait trop long (%s)', msg_len);
    end if;
    if position(E'\n' in substring(v_body from '« (.*) »')) > 0 then
      failures := failures || 'T26 FAIL saut de ligne dans l''extrait';
    end if;
  end if;

  if array_length(failures, 1) is not null then
    raise exception E'ECHEC (%) :\n  %', array_length(failures,1), array_to_string(failures, E'\n  ');
  end if;
  raise notice 'PASS : 29/29 verifications notifications bail + nouvelle demande (loyers=% total=%)', n_loy, n_rec;
end $$;

rollback;
