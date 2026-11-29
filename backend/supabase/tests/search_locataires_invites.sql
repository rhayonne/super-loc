-- Test SQL : search_locataires (recherche de locataires invités, 18/11/2026)
-- Migration : 20261118000100_search_locataires_invites.sql
-- Tout est annulé (ROLLBACK). Base LOCALE, comptes QA : Camille (proprietaire),
-- « Propriétaire Test » (autre proprietaire), Lucas (locataire), qa-admin (super_admin).
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 < backend/supabase/tests/search_locataires_invites.sql
begin;

do $$
declare
  v_cam   uuid := (select id from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local');
  v_autre uuid := (select id from public."Users_Client" where email = 'proprietaire@habitafrance.local');
  v_luc   uuid := (select id from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local');
  v_adm   uuid := (select id from public."Users_Client" where email = 'qa-admin@habitafrance.local');
  v_inv   uuid := gen_random_uuid();   -- invité par Camille, non activé
  v_act   uuid := gen_random_uuid();   -- invité par Camille, ACTIVÉ
  v_ext   uuid := gen_random_uuid();   -- locataire libre (personne ne l'a invité)
  failures text[] := '{}';
  n int; r record;
  v_msg text;
begin
  if v_cam is null or v_autre is null or v_luc is null or v_adm is null then
    raise exception 'comptes QA absents : camille %, autre %, lucas %, qa-admin %', v_cam, v_autre, v_luc, v_adm;
  end if;

  -- Comptes de test (le trigger handle_new_auth_user crée Users_Client). Pas de téléphone.
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values
    (v_inv, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.theo.invite@habitafrance.local',
     '{"full_name":"Théo Zéphyr","type_code":"locataire","needs_completion":true}'::jsonb, now(), now()),
    (v_act, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.noemie.active@habitafrance.local',
     '{"full_name":"Noémie Zéphyr","type_code":"locataire","needs_completion":false}'::jsonb, now(), now()),
    (v_ext, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'zz.zoe.libre@habitafrance.local',
     '{"full_name":"Zoé Zéphyr","type_code":"locataire"}'::jsonb, now(), now());
  update public."Users_Client" set invited_by_proprietaire_id = v_cam where id in (v_inv, v_act);

  -- T0 : privilèges
  if has_function_privilege('anon', 'public.search_locataires(text)', 'execute') then
    failures := failures || text 'T0a anon a EXECUTE sur search_locataires'; end if;
  if not has_function_privilege('authenticated', 'public.search_locataires(text)', 'execute') then
    failures := failures || text 'T0b authenticated sans EXECUTE'; end if;
  if has_function_privilege('anon', 'public.search_normalize(text)', 'execute')
     or has_function_privilege('authenticated', 'public.search_normalize(text)', 'execute') then
    failures := failures || text 'T0c search_normalize exposée à l''API'; end if;

  ---------------------------------------------------------------------------
  -- Camille (a invité Théo et Noémie)
  perform set_config('request.jwt.claims', json_build_object('sub', v_cam, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1 : nom partiel / accents / casse / e-mail partiel / mots dans le désordre
  for r in select * from (values
      ('Thé'), ('the'), ('THEO'), ('Théo'), ('zephyr théo'), ('théo zéphyr'), ('zz.theo.inv')
  ) as t(q) loop
    select count(*) into n from public.search_locataires(r.q) s where s.id = v_inv;
    if n <> 1 then failures := failures || format('T1 « %s » ne trouve pas l''invité (n=%s)', r.q, n); end if;
  end loop;

  -- T2 : l'indicateur « invité non activé » : vrai pour Théo, faux pour Noémie (activée)
  if not coalesce((select s.invitation_en_attente from public.search_locataires('Théo') s where s.id = v_inv), false) then
    failures := failures || text 'T2a invitation_en_attente devrait être vrai pour un invité non activé'; end if;
  if coalesce((select s.invitation_en_attente from public.search_locataires('Noémie') s where s.id = v_act), true) then
    failures := failures || text 'T2b invitation_en_attente devrait être faux pour un invité activé'; end if;
  -- ... et Noémie reste trouvable (par nom, sans accent)
  select count(*) into n from public.search_locataires('noemie') s where s.id = v_act;
  if n <> 1 then failures := failures || format('T2c invité activé introuvable (n=%s)', n); end if;

  -- T3 : un locataire que Camille n'a PAS invité reste introuvable par nom / e-mail partiel…
  select count(*) into n from public.search_locataires('Zoé') s where s.id = v_ext;
  if n <> 0 then failures := failures || text 'T3a locataire non lié trouvé par nom'; end if;
  select count(*) into n from public.search_locataires('zz.zoe') s where s.id = v_ext;
  if n <> 0 then failures := failures || text 'T3b locataire non lié trouvé par e-mail partiel'; end if;
  -- … mais se trouve par e-mail exact, sans révéler d'état d'activation
  select count(*) into n from public.search_locataires('ZZ.Zoe.Libre@habitafrance.local') s where s.id = v_ext;
  if n <> 1 then failures := failures || text 'T3c e-mail exact ne trouve pas le locataire'; end if;
  if (select s.invitation_en_attente from public.search_locataires('zz.zoe.libre@habitafrance.local') s where s.id = v_ext) is distinct from false then
    failures := failures || text 'T3d invitation_en_attente doit être faux pour un non-invité'; end if;

  -- T4 : trop court (< 3) → rien (sauf e-mail exact)
  select count(*) into n from public.search_locataires('Th') s where s.id = v_inv;
  if n <> 0 then failures := failures || text 'T4 requête de 2 caractères ne doit rien trouver'; end if;

  -- T5 : jokers LIKE ne fuient pas
  select count(*) into n from public.search_locataires('%%%') s where s.id = v_ext;
  if n <> 0 then failures := failures || text 'T5 « %%% » ne doit rien révéler de non lié'; end if;
  if (select count(*) from public.search_locataires('___')) <> 0 then
    failures := failures || text 'T5b « ___ » ne doit rien trouver'; end if;

  -- T6 : seuls des locataires sont renvoyés
  if exists (select 1 from public.search_locataires('') s
              join public."Users_Client" u on u.id = s.id
              join public."User_Types_Reference" t on t.id = u.type_user_id
             where t.code <> 'locataire') then
    failures := failures || text 'T6 un non-locataire est renvoyé'; end if;
  reset role;

  ---------------------------------------------------------------------------
  -- Un AUTRE proprietaire : pas par nom, oui par e-mail exact (flag faux)
  perform set_config('request.jwt.claims', json_build_object('sub', v_autre, 'role', 'authenticated')::text, true);
  set local role authenticated;
  for r in select * from (values ('Thé'), ('Théo'), ('the'), ('zéphyr'), ('zz.theo.inv')) as t(q) loop
    select count(*) into n from public.search_locataires(r.q) s where s.id in (v_inv, v_act);
    if n <> 0 then failures := failures || format('T7a autre proprietaire trouve l''invité de Camille par « %s »', r.q); end if;
  end loop;
  select count(*) into n from public.search_locataires('zz.theo.invite@habitafrance.local') s where s.id = v_inv;
  if n <> 1 then failures := failures || text 'T7b autre proprietaire: e-mail exact devrait trouver'; end if;
  if (select s.invitation_en_attente from public.search_locataires('zz.theo.invite@habitafrance.local') s where s.id = v_inv) is distinct from false then
    failures := failures || text 'T7c fuite : l''état d''activation d''un invité d''un autre bailleur est révélé'; end if;
  reset role;

  ---------------------------------------------------------------------------
  -- Super admin : recherche libre, désormais aussi sans accent
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.search_locataires('theo') s where s.id = v_inv;
  if n <> 1 then failures := failures || text 'T8 super admin ne trouve pas par nom sans accent'; end if;
  reset role;

  ---------------------------------------------------------------------------
  -- Locataire connecté → aucune ligne (garde de rôle)
  perform set_config('request.jwt.claims', json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.search_locataires('Théo') s;
  if n <> 0 then failures := failures || format('T9a locataire obtient %s lignes (nom)', n); end if;
  select count(*) into n from public.search_locataires('zz.theo.invite@habitafrance.local') s;
  if n <> 0 then failures := failures || format('T9b locataire obtient %s lignes (e-mail exact)', n); end if;
  reset role;

  ---------------------------------------------------------------------------
  -- Appelant désactivé → aucune ligne
  update public."Users_Client" set active = false where id = v_cam;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cam, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.search_locataires('Théo') s;
  if n <> 0 then failures := failures || text 'T10 un proprietaire désactivé obtient des résultats'; end if;
  reset role;

  ---------------------------------------------------------------------------
  -- anon : refusé
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform * from public.search_locataires('Théo');
    failures := failures || text 'T11 anon a pu appeler search_locataires';
  exception when insufficient_privilege then
    null;
  end;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'search_locataires_invites : % échec(s)\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'search_locataires_invites : OK (T0..T11)';
end $$;

rollback;
