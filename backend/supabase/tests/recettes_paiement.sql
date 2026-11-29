-- Test rejouable : détail d'encaissement des Recettes (ticket W4-2, Leantime #98).
-- Migration testée : 20261116050000_recettes_paiement_detail.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/recettes_paiement.sql
-- Transaction annulée (ROLLBACK) : aucune donnée conservée. Comptes QA requis :
--   camille.dubois.qa (proprietaire), lucas.martin.qa et sofia.bernard.qa (locataires).
-- NB : un UPDATE refusé par RLS NE LÈVE PAS d'erreur (0 ligne touchée) -> on
-- vérifie le nombre de lignes ET que les valeurs sont inchangées.
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_sofia uuid;
  v_rec bigint;   -- échéance de lucas (propriétaire = camille)
  r int; c int; s text; m text; mr numeric; dp date;
  failures text[] := '{}';
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_sofia   from public."Users_Client" where email = 'sofia.bernard.qa@habitafrance.local';
  if v_camille is null or v_lucas is null or v_sofia is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;

  -- Fixture (postgres, hors RLS)
  insert into public."Recettes"(owner_id, locataire_id, montant, date_echeance, statut, notes)
    values (v_camille, v_lucas, 450, '2026-12-01', 'a_recevoir', 'Dépôt de garantie (caution) [test W4-2]')
    returning id into v_rec;

  ------------------------------------------------------------ CAMILLE (propriétaire)
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1 : paiement partiel (statut inchangé, montant_recu renseigné, mode + date)
  update public."Recettes"
     set montant_recu = 200, mode_paiement = 'virement', date_paiement = '2026-11-15'
   where id = v_rec;
  get diagnostics r = row_count;
  if r <> 1 then failures := failures || format('T1a FAIL propriétaire a touché %s ligne(s) (attendu 1)', r); end if;
  select statut, mode_paiement, montant_recu, date_paiement into s, m, mr, dp
    from public."Recettes" where id = v_rec;
  if s <> 'a_recevoir' or m <> 'virement' or mr <> 200 or dp <> '2026-11-15' then
    failures := failures || format('T1b FAIL état partiel : %s/%s/%s/%s', s, m, mr, dp);
  end if;

  -- T2 : solde -> recu avec cumul = dû
  update public."Recettes"
     set statut = 'recu', montant_recu = 450, mode_paiement = 'cheque', date_paiement = '2026-11-20'
   where id = v_rec;
  get diagnostics r = row_count;
  if r <> 1 then failures := failures || 'T2 FAIL marquer reçu refusé au propriétaire'; end if;

  -- T3 : mode invalide refusé (23514)
  begin
    update public."Recettes" set mode_paiement = 'bitcoin' where id = v_rec;
    failures := failures || 'T3 FAIL mode_paiement invalide accepté';
  exception when check_violation then null;
  end;

  -- T4 : montant_recu négatif refusé
  begin
    update public."Recettes" set montant_recu = -1 where id = v_rec;
    failures := failures || 'T4 FAIL montant_recu négatif accepté';
  exception when check_violation then null;
  end;

  -- T5 : « recu » avec montant_recu < dû refusé
  begin
    update public."Recettes" set statut = 'recu', montant_recu = 100 where id = v_rec;
    failures := failures || 'T5 FAIL recu avec montant_recu < montant accepté';
  exception when check_violation then null;
  end;

  -- T6 : annulation (restauration de l'état initial) autorisée
  update public."Recettes"
     set statut = 'a_recevoir', montant_recu = null, mode_paiement = null, date_paiement = null
   where id = v_rec;
  get diagnostics r = row_count;
  if r <> 1 then failures := failures || 'T6 FAIL annulation refusée au propriétaire'; end if;

  reset role;

  ------------------------------------------------------------ LUCAS (locataire concerné)
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;

  select count(*) into c from public."Recettes" where id = v_rec;
  if c <> 1 then failures := failures || 'T7 FAIL le locataire ne voit pas sa propre échéance'; end if;

  update public."Recettes"
     set statut = 'recu', montant_recu = 450, mode_paiement = 'virement', date_paiement = '2026-11-16'
   where id = v_rec;
  get diagnostics r = row_count;
  if r <> 0 then failures := failures || format('T8 FAIL le locataire a modifié %s ligne(s) (attendu 0)', r); end if;

  reset role;
  select statut, mode_paiement, montant_recu into s, m, mr from public."Recettes" where id = v_rec;
  if s <> 'a_recevoir' or m is not null or mr is not null then
    failures := failures || format('T8b FAIL valeurs modifiées par le locataire : %s/%s/%s', s, m, mr);
  end if;

  ------------------------------------------------------------ SOFIA (étrangère à la ligne)
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_sofia, 'role', 'authenticated')::text, true);
  set local role authenticated;

  select count(*) into c from public."Recettes" where id = v_rec;
  if c <> 0 then failures := failures || 'T9 FAIL un autre locataire voit l''échéance de lucas'; end if;
  update public."Recettes" set mode_paiement = 'autre' where id = v_rec;
  get diagnostics r = row_count;
  if r <> 0 then failures := failures || 'T10 FAIL un autre locataire a modifié la ligne'; end if;

  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'ÉCHECS recettes_paiement :\n%', array_to_string(failures, E'\n');
  end if;
  raise notice 'OK — recettes_paiement : 10 contrôles passés';
end $$;

rollback;
