-- Test rejouable : RPC bailleur_payment_methods (ticket W2-3, Leantime #82).
-- Migration testée : 20261116040000_bailleur_payment_methods.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/bailleur_payment_methods.sql
-- Tout est exécuté dans une transaction annulée (ROLLBACK).
-- Prérequis (données QA locales) : camille.dubois.qa = propriétaire ; lucas.martin.qa
-- = locataire de l'EDL d'entrée finalisé n°4 ; sofia.bernard.qa = locataire de
-- l'EDL n°5 (et NI locataire NI preneur du n°4) ; l'EDL n°3 (commune) n'est pas
-- finalisé.
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid; v_admin uuid;
  v_edl_lucas bigint; v_edl_sofia bigint; v_edl_open bigint;
  n int; r record;
  failures text[] := '{}';

  -- Se place dans la peau d'un utilisateur (role authenticated + claims JWT).
  -- (inline : `set local role` n'est pas permis dans une fonction SQL, mais l'est ici)
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sofia   from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  select id into v_admin   from public."Users_Client" where email = 'qa-admin@habitafrance.local';
  select id into v_edl_lucas from public.etat_de_lieux
   where locataire_id = v_lucas and type_edl = 'entree' and situation = 'finalise' and coalesce(actif, true) order by id limit 1;
  select id into v_edl_sofia from public.etat_de_lieux
   where locataire_id = v_sofia and type_edl = 'entree' and situation = 'finalise' and coalesce(actif, true) order by id limit 1;
  select id into v_edl_open from public.etat_de_lieux
   where proprietaire_id = v_camille and situation <> 'finalise' and type_edl = 'entree'
     and exists (select 1 from public.etat_de_lieux_preneurs p
                  where p.etat_de_lieux_id = etat_de_lieux.id and p.locataire_id = v_sofia)
   order by id limit 1;
  if v_camille is null or v_lucas is null or v_sofia is null or v_edl_lucas is null
     or v_edl_sofia is null or v_edl_open is null then
    raise exception 'Données QA introuvables (lucas edl=%, sofia edl=%, ouvert=%)', v_edl_lucas, v_edl_sofia, v_edl_open;
  end if;

  -- Coordonnées de test de Camille (rollback à la fin) : toutes renseignées.
  insert into public."User_Payment_Methods"
    (user_id, titulaire_compte, iban, bic, telephone_wero, wero_actif, email_paypal, paypal_actif)
  values (v_camille, 'Camille Dubois', 'FR7630006000011234567890189', 'AGRIFRPP',
          '+33612345678', true, 'camille@paypal.test', false)
  on conflict (user_id) do update set
    titulaire_compte = excluded.titulaire_compte, iban = excluded.iban, bic = excluded.bic,
    telephone_wero = excluded.telephone_wero, wero_actif = excluded.wero_actif,
    email_paypal = excluded.email_paypal, paypal_actif = excluded.paypal_actif;

  -- T0 : droits d'exécution
  if has_function_privilege('anon', 'public.bailleur_payment_methods(bigint)', 'execute') then
    failures := failures || 'T0a anon a EXECUTE'; end if;
  if not has_function_privilege('authenticated', 'public.bailleur_payment_methods(bigint)', 'execute') then
    failures := failures || 'T0b authenticated sans EXECUTE'; end if;

  -- T1 : Lucas lit via son EDL finalisé ; contenu exact (PayPal inactif → null)
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  select * into r from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 1 then failures := failures || format('T1a Lucas EDL %s : %s lignes', v_edl_lucas, n);
  else
    if r.iban <> 'FR7630006000011234567890189' or r.titulaire_compte <> 'Camille Dubois' or r.bic <> 'AGRIFRPP' then
      failures := failures || format('T1b contenu bancaire : %s', r); end if;
    if r.telephone_wero <> '+33612345678' or r.wero_actif is not true then failures := failures || 'T1c wero'; end if;
    if r.email_paypal is not null or r.paypal_actif is not false then failures := failures || format('T1d paypal inactif doit être null : %s', r); end if;
  end if;

  -- T2 : Sofia via l'EDL de Lucas → 0 ligne, sans erreur
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 0 then failures := failures || format('T2 Sofia lit l''EDL de Lucas : %s lignes', n); end if;
  -- T3 : Sofia via son EDL → lit
  select count(*) into n from public.bailleur_payment_methods(v_edl_sofia);
  if n <> 1 then failures := failures || format('T3 Sofia EDL %s : %s lignes', v_edl_sofia, n); end if;

  -- T4 : EDL non finalisé, EDL inexistant → 0 ligne sans erreur (Camille propriétaire)
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  select count(*) into n from public.bailleur_payment_methods(v_edl_open);
  if n <> 0 then failures := failures || format('T4a EDL non finalisé : %s lignes', n); end if;
  select count(*) into n from public.bailleur_payment_methods(999999999);
  if n <> 0 then failures := failures || 'T4b EDL inexistant'; end if;
  -- T5 : la propriétaire lit les siennes via un EDL finalisé
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 1 then failures := failures || format('T5 propriétaire : %s lignes', n); end if;

  -- T6 : super admin non lié → 0 ligne (la table reste « propriétaire seul »)
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 0 then failures := failures || format('T6 super admin : %s lignes', n); end if;

  -- T7 : la table reste illisible directement pour Lucas (et Sofia)
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  select count(*) into n from public."User_Payment_Methods" where user_id = v_camille;
  if n <> 0 then failures := failures || format('T7 Lucas lit User_Payment_Methods : %s lignes', n); end if;

  -- T8 : anon → refus (permission denied) ou 0 ligne
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  begin
    select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
    if n <> 0 then failures := failures || format('T8 anon : %s lignes', n); end if;
  exception when insufficient_privilege then
    null; -- refus attendu
  end;
  reset role;

  -- T9 : bail terminé (bail_fin_effective passée) → 0 ligne pour Lucas
  perform set_config('request.jwt.claims', '', true);  -- auth.uid() nul : service role, hors triggers de garde
  update public.etat_de_lieux set bail_fin_effective = current_date - 1 where id = v_edl_lucas;
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 0 then failures := failures || format('T9 bail terminé : %s lignes', n); end if;
  -- ... mais la propriétaire continue de lire (réimpression d'un bail résilié)
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 1 then failures := failures || format('T9a propriétaire, bail terminé : %s lignes', n); end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.etat_de_lieux set bail_fin_effective = null where id = v_edl_lucas;

  -- T9b : preneur d'un EDL commune (EDL ouvert → 0 ligne ; une fois finalisé → lit)
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.bailleur_payment_methods(v_edl_open);
  if n <> 0 then failures := failures || format('T9b preneur, EDL non finalisé : %s lignes', n); end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.etat_de_lieux set situation = 'finalise' where id = v_edl_open;
  perform set_config('request.jwt.claims', json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.bailleur_payment_methods(v_edl_open);
  if n <> 1 then failures := failures || format('T9c preneur, EDL finalisé : %s lignes', n); end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- T10 : bailleur sans rien de renseigné → 0 ligne
  update public."User_Payment_Methods"
     set titulaire_compte = null, iban = null, bic = null, wero_actif = false, paypal_actif = false
   where user_id = v_camille;
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.bailleur_payment_methods(v_edl_lucas);
  if n <> 0 then failures := failures || format('T10 bailleur vide : %s lignes', n); end if;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS (%):\n%', array_length(failures, 1), array_to_string(failures, E'\n');
  end if;
  raise notice 'OK — tous les tests de bailleur_payment_methods passent (T0..T10)';
end;
$$;

rollback;
