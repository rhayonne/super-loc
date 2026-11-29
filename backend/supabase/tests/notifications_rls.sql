-- Test rejouable : RLS de public."Notifications" (ticket W0-1, Leantime #71).
-- Invariant : un utilisateur ne lit / ne modifie / ne supprime QUE les
-- notifications dont il est `recipient_id` — même s'il figure comme
-- `proprietaire_id` (ex. notify_edl_locataire met le bailleur en
-- proprietaire_id) et même s'il est super admin.
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/notifications_rls.sql
-- Tout est exécuté dans une transaction annulée (ROLLBACK) : aucune donnée
-- n'est conservée. Comptes QA requis dans Users_Client :
--   camille.dubois.qa (proprietaire), qa-admin (super_admin),
--   lucas.martin.qa (locataire) — @habitafrance.local.
begin;

do $$
declare
  v_camille uuid; v_admin uuid; v_lucas uuid;
  n_leak bigint;   -- admin destinataire, proprietaire_id = camille
  n_cam  bigint;   -- camille destinataire
  n_luc  bigint;   -- lucas destinataire, proprietaire_id = camille
  n_cam2 bigint;   -- camille destinataire, proprietaire_id = admin
  n_adm  bigint;   -- admin destinataire, proprietaire_id = admin
  fx bigint[];
  c int;
  r int;
  failures text[] := '{}';

begin
  select id into v_camille from public."Users_Client" where email = 'camille.dubois.qa@habitafrance.local';
  select id into v_admin   from public."Users_Client" where email = 'qa-admin@habitafrance.local';
  select id into v_lucas   from public."Users_Client" where email = 'lucas.martin.qa@habitafrance.local';
  if v_camille is null or v_admin is null or v_lucas is null then
    raise exception 'Comptes QA introuvables dans Users_Client';
  end if;

  -- Fixtures (postgres, hors RLS) : les formes qui fuyaient avant correctif.
  insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
    values (v_camille, v_admin,   'test_leak_admin', 'admin <- candidat(camille)') returning id into n_leak;
  insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
    values (v_camille, v_camille, 'test_cam',        'camille <- camille')          returning id into n_cam;
  insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
    values (v_camille, v_lucas,   'test_luc',        'lucas <- bailleur(camille)')  returning id into n_luc;
  insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
    values (v_admin,   v_camille, 'test_cam2',       'camille <- admin')            returning id into n_cam2;
  insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
    values (v_admin,   v_admin,   'test_adm',        'admin <- admin')              returning id into n_adm;
  fx := array[n_leak, n_cam, n_luc, n_cam2, n_adm];

  ---------------------------------------------------------------- CAMILLE
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_camille, 'role', 'authenticated')::text, true);
  set local role authenticated;

  select count(*) into c from public."Notifications" where recipient_id is distinct from v_camille;
  if c <> 0 then failures := failures || format('T1 FAIL camille lit %s notif(s) dont elle n''est pas destinataire', c); end if;

  select count(*) into c from public."Notifications" where id = any(fx);
  if c <> 2 then failures := failures || format('T2 FAIL camille voit %s fixtures (attendu 2: les siennes)', c); end if;

  update public."Notifications" set is_read = true where id = any(fx);
  get diagnostics r = row_count;
  if r <> 2 then failures := failures || format('T3 FAIL camille a modifie %s fixtures (attendu 2)', r); end if;

  delete from public."Notifications" where id = n_leak or id = n_luc;
  get diagnostics r = row_count;
  if r <> 0 then failures := failures || format('T4 FAIL camille a supprime %s notif(s) d''autrui', r); end if;

  begin
    insert into public."Notifications"(proprietaire_id, recipient_id, type, title)
      values (v_camille, v_camille, 'forge', 'insertion directe');
    failures := failures || 'T5 FAIL INSERT direct autorise pour authenticated';
  exception when insufficient_privilege then null;  -- RLS : INSERT interdit (RPC uniquement)
  end;

  reset role;

  ---------------------------------------------------------------- ADMIN
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  set local role authenticated;

  select count(*) into c from public."Notifications" where recipient_id is distinct from v_admin;
  if c <> 0 then failures := failures || format('T6 FAIL super admin lit %s notif(s) d''autrui', c); end if;

  select count(*) into c from public."Notifications" where id in (n_leak, n_adm);
  if c <> 2 then failures := failures || format('T7 FAIL qa-admin voit %s de ses 2 notifs', c); end if;

  update public."Notifications" set is_read = true where id = any(fx);
  get diagnostics r = row_count;
  if r <> 2 then failures := failures || format('T8 FAIL qa-admin a modifie %s fixtures (attendu 2)', r); end if;

  reset role;

  -- Vérif en superuser : seules les notifs des destinataires concernés ont été lues.
  select count(*) into c from public."Notifications"
   where id in (n_cam, n_cam2, n_leak, n_adm) and is_read;
  if c <> 4 then failures := failures || format('T9 FAIL %s/4 notifs marquees lues par leur destinataire', c); end if;
  select count(*) into c from public."Notifications" where id = n_luc and is_read;
  if c <> 0 then failures := failures || 'T10 FAIL la notif de lucas a ete marquee lue par un tiers'; end if;

  ---------------------------------------------------------------- LUCAS
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_lucas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Notifications" where id = any(fx);
  if c <> 1 then failures := failures || format('T11 FAIL lucas voit %s fixtures (attendu 1)', c); end if;
  select count(*) into c from public."Notifications" where recipient_id is distinct from v_lucas;
  if c <> 0 then failures := failures || format('T12 FAIL lucas lit %s notif(s) d''autrui', c); end if;
  reset role;

  ---------------------------------------------------------------- ANON
  perform set_config('request.jwt.claims', json_build_object('role','anon')::text, true);
  set local role anon;
  select count(*) into c from public."Notifications";
  if c <> 0 then failures := failures || format('T13 FAIL anon lit %s notif(s)', c); end if;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'ECHEC (%) :\n  %', array_length(failures,1), array_to_string(failures, E'\n  ');
  end if;
  raise notice 'PASS : 13/13 verifications RLS Notifications (destinataire uniquement)';
end $$;

rollback;
