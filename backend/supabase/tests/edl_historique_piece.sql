-- Test rejouable : historique par pièce (F4).
-- Migration testée : 20261117000500_edl_historique_piece.sql
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/edl_historique_piece.sql
-- Tout est annulé (ROLLBACK). Comptes QA : camille (propriétaire), lucas/sofia (locataires).
begin;

do $$
declare
  v_camille uuid; v_lucas uuid; v_super uuid;
  v_imm bigint; v_fin bigint; v_open bigint; v_piece bigint; v_hist bigint;
  c int; failures text[] := '{}';
  r record;
begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  select id into v_super   from public."Users_Client" where email = 'superadmin@habitafrance.local';
  select e.immeuble_id, e.id into v_imm, v_fin from public.etat_de_lieux e
   where e.proprietaire_id = v_camille and e.situation = 'finalise' and e.partie = 'privative'
   order by e.id limit 1;
  select id into v_open from public.etat_de_lieux
   where immeuble_id = v_imm and situation <> 'finalise' limit 1;
  select id into v_piece from public."Pieces" where immeuble_id = v_imm limit 1;
  if v_imm is null then raise exception 'données QA introuvables'; end if;

  -- Donnée d'essai : une obs de pièce (avec photo) + une ligne avec état sur l'EDL finalisé
  -- (écriture en postgres, hors RLS ; annulé au ROLLBACK).
  if v_piece is not null then
    insert into public.etat_de_lieux_observations(etat_de_lieux_id, piece_id, wall_key, description, photos, author_role)
    values (v_fin, v_piece, 'fond', 'test', '["doc:x"]', 'locataire');
    insert into public.etat_de_lieux_observations(etat_de_lieux_id, piece_id, description, is_addition)
    values (v_fin, v_piece, 'addition', true);
  end if;

  -- T1 : le propriétaire voit les EDL finalisés actifs, pas les non finalisés
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public.edl_candidats_historique(v_imm);
  if c = 0 then failures := failures || 'T1a FAIL aucun candidat'; end if;
  if v_open is not null and exists (select 1 from public.edl_candidats_historique(v_imm) where edl_id = v_open) then
    failures := failures || 'T1b FAIL EDL non finalisé listé'; end if;
  if exists (select 1 from public.edl_candidats_historique(v_imm, v_fin) where edl_id = v_fin) then
    failures := failures || 'T1c FAIL exclusion ignorée'; end if;
  if v_piece is not null then
    select * into r from public.edl_candidats_historique(v_imm) where edl_id = v_fin;
    if not (v_piece = any(r.obs_piece_ids)) then failures := failures || 'T1d FAIL obs de pièce non couverte'; end if;
  end if;
  reset role;

  -- T2 : EDL inactif exclu (soft-delete)
  update public.etat_de_lieux set actif = false where id = v_fin;
  perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if exists (select 1 from public.edl_candidats_historique(v_imm) where edl_id = v_fin) then
    failures := failures || 'T2 FAIL EDL inactif listé'; end if;
  reset role;
  update public.etat_de_lieux set actif = true where id = v_fin;

  -- T3 : un locataire (non propriétaire de l'immeuble) est refusé
  perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform * from public.edl_candidats_historique(v_imm);
    failures := failures || 'T3a FAIL locataire accepté';
  exception when insufficient_privilege then null; end;
  reset role;

  -- T4 : anon refusé (pas d'EXECUTE)
  set local role anon;
  begin perform * from public.edl_candidats_historique(v_imm);
    failures := failures || 'T4 FAIL anon accepté';
  exception when insufficient_privilege then null; end;
  reset role;

  -- T5 : table de provenance — propriétaire écrit, locataire ne peut pas écrire ; contrainte cible
  if v_piece is not null and v_open is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.etat_de_lieux_historique(etat_de_lieux_id, piece_id, source_edl_id, source_date)
      values (v_open, v_piece, v_fin, current_date) returning id into v_hist;
    begin
      insert into public.etat_de_lieux_historique(etat_de_lieux_id, piece_id, source_edl_id)
        values (v_open, v_piece, v_fin);
      failures := failures || 'T5a FAIL doublon accepté';
    exception when unique_violation then null; end;
    reset role;
    begin
      insert into public.etat_de_lieux_historique(etat_de_lieux_id, source_edl_id) values (v_open, v_fin);
      failures := failures || 'T5b FAIL cible vide acceptée';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims', json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      update public.etat_de_lieux_historique set statut = 'inchange' where id = v_hist;
      get diagnostics c = row_count;
      if c <> 0 then failures := failures || 'T5c FAIL locataire a modifié'; end if;
    exception when others then null; end;
    reset role;
  end if;

  if array_length(failures, 1) is null then
    raise notice 'edl_historique_piece : TOUS LES TESTS OK';
  else
    raise exception 'ÉCHECS : %', array_to_string(failures, ' | ');
  end if;
end $$;

rollback;
