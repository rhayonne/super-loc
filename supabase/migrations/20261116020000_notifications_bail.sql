-- =============================================================================
-- Ticket W3-3 (Leantime #88) — Notifications du BAIL + demande de contact
-- =============================================================================
-- PROBLÈMES (3 passes E2E) :
--  1. Personne n'était prévenu quand l'autre partie signait le bail, ni quand
--     le bail était signé des deux côtés et que les échéances étaient créées.
--  2. « Nouvelle demande de contact » n'indiquait ni le locataire ni son message,
--     et le clic ne pouvait pas ouvrir la bonne discussion (aucun lien demande).
--
-- CONTENU
--   A. `Notifications.demande_id` (nullable, FK cascade) : lien vers le fil.
--   B. `notify_edl_proprietaire` / `notify_edl_locataire` : allowlist étendue à
--      `bail_a_signer` et `bail_signe`, avec règles CÔTÉ SERVEUR (pas confiance
--      au client) :
--        • bail_a_signer : au moins une partie a signé ET le destinataire n'a
--          PAS encore signé ; pas de doublon tant que la précédente est non lue ;
--        • bail_signe    : uniquement si les DEUX parties ont signé ; idem.
--      Signatures de fonction INCHANGÉES (bigint / integer) → pas d'overload.
--   C. `notify_bail_echeances_creees(edl, depot, loyers)` (interne) + appel dans
--      `generate_bail_echeances_core` quand des lignes sont insérées : notification
--      `echeances_creees` au propriétaire ET au(x) locataire(s), idempotente
--      (une seule par destinataire et par EDL). Le CALCUL du core est inchangé.
--   D. `notify_nouvelle_demande` : nom du locataire dans le titre + extrait
--      (≤ 120 car.) du 1er message dans le corps ; `demande_id` posé.
--
-- Aucune notification rétroactive (pas de backfill). La section « rattrapage »
-- de la migration 20261116010000 n'est volontairement PAS rejouée ici.
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261116020000_notifications_bail.sql
-- =============================================================================

-- ── A. Lien notification → demande de contact ───────────────────────────────
alter table public."Notifications"
  add column if not exists demande_id bigint
  references public."Demandes_Contact"(id) on delete cascade;

-- ── B1. notify_edl_proprietaire : destinataire = propriétaire de l'EDL ───────
create or replace function public.notify_edl_proprietaire(
  p_edl_id bigint, p_type text, p_title text, p_body text default null
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
  v_sig_p text;
  v_sig_l text;
begin
  if not public.can_access_edl(p_edl_id) then
    raise exception 'not allowed';
  end if;
  if p_type not in ('edl_accepte', 'edl_addition', 'bail_garant_requis',
                    'bail_a_signer', 'bail_signe') then
    raise exception 'type de notification non autorisé';
  end if;
  if length(coalesce(p_title, '')) > 200 or length(coalesce(p_body, '')) > 2000 then
    raise exception 'notification trop longue';
  end if;
  select proprietaire_id, bail_proprietaire_signature_url, bail_locataire_signature_url
    into v_owner, v_sig_p, v_sig_l
    from public.etat_de_lieux where id = p_edl_id;
  if v_owner is null then
    raise exception 'edl not found';
  end if;

  -- Règles du bail (serveur) : le destinataire ici est le BAILLEUR.
  if p_type = 'bail_a_signer' then
    -- Rien à demander si le bailleur a déjà signé, ou si personne n'a signé.
    if v_sig_p is not null or v_sig_l is null then return; end if;
  elsif p_type = 'bail_signe' then
    if v_sig_p is null or v_sig_l is null then return; end if;
  end if;
  if p_type in ('bail_a_signer', 'bail_signe') and exists (
    select 1 from public."Notifications"
     where etat_de_lieux_id = p_edl_id and type = p_type
       and recipient_id = v_owner and not is_read) then
    return;  -- une notification identique est déjà en attente
  end if;

  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id)
  values (v_owner, v_owner, p_type, p_title, p_body, p_edl_id, (select auth.uid()));
end;
$$;

-- ── B2. notify_edl_locataire : destinataire(s) = locataire(s) de l'EDL ───────
create or replace function public.notify_edl_locataire(
  p_edl_id integer, p_type text, p_title text, p_body text default null
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_edl record;
  v_uid uuid;
begin
  if not public.can_access_edl(p_edl_id) then
    raise exception 'accès refusé à l''EDL %', p_edl_id;
  end if;
  if p_type not in ('edl_a_signer', 'bail_remplissage', 'bail_garant_requis',
                    'vetuste_a_recevoir', 'bail_a_signer', 'bail_signe') then
    raise exception 'type de notification non autorisé';
  end if;
  if length(coalesce(p_title, '')) > 200 or length(coalesce(p_body, '')) > 2000 then
    raise exception 'notification trop longue';
  end if;

  select id, proprietaire_id, locataire_id, partie, entreprise_id,
         bail_proprietaire_signature_url as sig_p,
         bail_locataire_signature_url    as sig_l
    into v_edl
    from public."etat_de_lieux"
   where id = p_edl_id;

  if v_edl.id is null then
    return;
  end if;

  -- Réservé au côté bailleur.
  if not (v_edl.proprietaire_id = auth.uid()
          or (v_edl.entreprise_id is not null
              and v_edl.entreprise_id = public.current_user_entreprise_id())
          or public.is_super_admin()) then
    raise exception 'accès refusé : réservé au bailleur';
  end if;

  -- Règles du bail (serveur) : le destinataire ici est le LOCATAIRE.
  if p_type = 'bail_a_signer' then
    if v_edl.sig_l is not null or v_edl.sig_p is null then return; end if;
  elsif p_type = 'bail_signe' then
    if v_edl.sig_p is null or v_edl.sig_l is null then return; end if;
  end if;

  if v_edl.partie = 'commune' then
    for v_uid in
      select distinct locataire_id
        from public."etat_de_lieux_preneurs"
       where etat_de_lieux_id = p_edl_id and locataire_id is not null
    loop
      if p_type in ('bail_a_signer', 'bail_signe') and exists (
        select 1 from public."Notifications"
         where etat_de_lieux_id = p_edl_id and type = p_type
           and recipient_id = v_uid and not is_read) then
        continue;
      end if;
      insert into public."Notifications"
        (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
      values
        (v_edl.proprietaire_id, v_uid, p_type, p_title, p_body, p_edl_id, v_uid, false);
    end loop;
  elsif v_edl.locataire_id is not null then
    if p_type in ('bail_a_signer', 'bail_signe') and exists (
      select 1 from public."Notifications"
       where etat_de_lieux_id = p_edl_id and type = p_type
         and recipient_id = v_edl.locataire_id and not is_read) then
      return;
    end if;
    insert into public."Notifications"
      (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
    values
      (v_edl.proprietaire_id, v_edl.locataire_id, p_type, p_title, p_body, p_edl_id, v_edl.locataire_id, false);
  end if;
end;
$$;

-- ── C1. Notification « échéances créées » (interne, idempotente) ─────────────
-- Destinataires dérivés de l'EDL : propriétaire + locataire (privatif) ou
-- preneurs (commune). Une seule notification `echeances_creees` par
-- (EDL, destinataire), même si la génération est rappelée.
create or replace function public.notify_bail_echeances_creees(
  p_edl_id bigint, p_depot boolean, p_loyers integer
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  e       record;
  v_body  text;
  v_what  text;
  v_uid   uuid;
begin
  select id, proprietaire_id, locataire_id, partie into e
    from public.etat_de_lieux where id = p_edl_id;
  if not found or e.proprietaire_id is null then return; end if;

  v_what := case
    when p_loyers = 1 then '1 loyer créé'
    else p_loyers || ' loyers créés' end;
  v_body := 'Bail signé par les deux parties : ' ||
    case
      when p_depot and p_loyers > 0 then
        'dépôt de garantie + ' || v_what
      when p_depot then 'dépôt de garantie créé'
      else v_what
    end || ' — voir Finances';

  -- Propriétaire.
  if not exists (select 1 from public."Notifications"
                  where etat_de_lieux_id = p_edl_id and type = 'echeances_creees'
                    and recipient_id = e.proprietaire_id) then
    insert into public."Notifications"
      (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
    values
      (e.proprietaire_id, e.proprietaire_id, 'echeances_creees',
       'Échéances du bail créées', v_body, p_edl_id, e.locataire_id, false);
  end if;

  -- Locataire(s) : privatif → locataire_id ; commune → preneurs.
  for v_uid in
    select x.uid from (
      select e.locataire_id as uid
       where e.partie is distinct from 'commune' and e.locataire_id is not null
      union
      select p.locataire_id
        from public.etat_de_lieux_preneurs p
       where e.partie = 'commune' and p.etat_de_lieux_id = p_edl_id
         and p.locataire_id is not null
    ) x
  loop
    if not exists (select 1 from public."Notifications"
                    where etat_de_lieux_id = p_edl_id and type = 'echeances_creees'
                      and recipient_id = v_uid) then
      insert into public."Notifications"
        (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
      values
        (e.proprietaire_id, v_uid, 'echeances_creees',
         'Échéances du bail créées', v_body, p_edl_id, v_uid, false);
    end if;
  end loop;
end;
$$;

revoke all on function public.notify_bail_echeances_creees(bigint, boolean, integer)
  from public, anon, authenticated;

-- ── C2. Cœur de génération : calcul INCHANGÉ + notification ─────────────────
-- (diff avec 20261116010000 : v_depot_ins / v_loyers + bloc `notify_bail_…`
--  protégé par son propre BEGIN…EXCEPTION ; le jsonb retourné gagne `depot`
--  et `loyers`, clés supplémentaires sans effet sur les appelants existants.)
create or replace function public.generate_bail_echeances_core(p_edl_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e          record;
  v_montant  numeric;
  v_depot    numeric;
  v_months   integer;
  v_first    date;
  v_cap      date;
  v_inserted integer := 0;
  v_depot_ins boolean := false;
  v_loyers   integer := 0;
  n          integer;
begin
  -- Sérialise les générations concurrentes d'un même EDL (trigger de signature
  -- vs rattrapage par RPC). Verrou relâché en fin de transaction ; en READ
  -- COMMITTED, les lectures suivantes voient les lignes déjà commitées.
  perform pg_advisory_xact_lock(hashtext('bail_echeances'), p_edl_id::int);

  select id, proprietaire_id, locataire_id, immeuble_id, chambre_id, type_edl,
         montant, date_debut_bail, date_fin_bail, duree_bail_mois, actif,
         bail_proprietaire_signature_url, bail_locataire_signature_url,
         bail_fin_effective
    into e
    from public.etat_de_lieux
   where id = p_edl_id;

  if not found or coalesce(e.actif, true) = false or e.proprietaire_id is null then
    return jsonb_build_object('result', 'edl_not_found', 'inserted', 0);
  end if;
  if e.type_edl is distinct from 'entree' then
    return jsonb_build_object('result', 'not_entree', 'inserted', 0);
  end if;
  if e.bail_proprietaire_signature_url is null
     or e.bail_locataire_signature_url is null then
    return jsonb_build_object('result', 'bail_not_fully_signed', 'inserted', 0);
  end if;
  if e.date_debut_bail is null then
    return jsonb_build_object('result', 'missing_date_debut', 'inserted', 0);
  end if;

  -- Loyer mensuel : montant de l'EDL (rarement renseigné), sinon loyer de la
  -- chambre, sinon loyer de l'immeuble (bail location).
  v_montant := case when coalesce(e.montant, 0) > 0 then e.montant end;
  if v_montant is null and e.chambre_id is not null then
    select case when prix_loyer > 0 then prix_loyer end into v_montant
      from public."Chambres" where id = e.chambre_id;
  end if;
  if v_montant is null and e.immeuble_id is not null then
    select case when prix_loyer > 0 then prix_loyer end into v_montant
      from public."Immeubles" where id = e.immeuble_id;
  end if;
  if v_montant is null or v_montant <= 0 then
    return jsonb_build_object('result', 'missing_loyer', 'inserted', 0);
  end if;

  v_months := public.bail_months_count(
    e.date_debut_bail, e.date_fin_bail, e.duree_bail_mois);
  if v_months <= 0 then
    return jsonb_build_object('result', 'missing_duree', 'inserted', 0);
  end if;

  v_first := date_trunc('month', e.date_debut_bail)::date;
  -- Bail résilié : rien au-delà du mois de fin effective.
  v_cap := case when e.bail_fin_effective is not null
                then date_trunc('month', e.bail_fin_effective)::date
                else 'infinity'::date end;

  -- Dépôt de garantie = loyer × nb de mois de dépôt (chambre, sinon immeuble).
  if e.chambre_id is not null then
    select case when depot_garantie_mois > 0 then depot_garantie_mois end into v_depot
      from public."Chambres" where id = e.chambre_id;
  end if;
  if v_depot is null and e.immeuble_id is not null then
    select case when depot_garantie_mois > 0 then depot_garantie_mois end into v_depot
      from public."Immeubles" where id = e.immeuble_id;
  end if;

  if v_depot is not null and v_depot > 0 and v_first <= v_cap
     and not exists (
       select 1 from public."Recettes" r
        where r.etat_de_lieux_id = p_edl_id
          and r.sens = 'recevoir'
          and r.notes like 'Dépôt de garantie%') then
    insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id,
        immeuble_id, chambre_id, montant, date_echeance, statut, sens, notes)
    values (e.proprietaire_id, e.locataire_id, p_edl_id, e.immeuble_id,
        e.chambre_id, round(v_montant * v_depot, 2), v_first, 'a_recevoir',
        'recevoir', 'Dépôt de garantie (caution)');
    get diagnostics n = row_count;
    v_inserted := v_inserted + n;
    v_depot_ins := (n > 0);
  end if;

  -- Un loyer par mois du bail (1er du mois), uniquement les dates manquantes.
  insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id,
      immeuble_id, chambre_id, montant, date_echeance, statut, sens)
  select e.proprietaire_id, e.locataire_id, p_edl_id, e.immeuble_id,
         e.chambre_id, v_montant, d.dt, 'a_recevoir', 'recevoir'
    from (select (v_first + make_interval(months => i))::date as dt
            from generate_series(0, v_months - 1) as i) d
   where d.dt <= v_cap
     and not exists (
       select 1 from public."Recettes" r
        where r.etat_de_lieux_id = p_edl_id
          and r.sens = 'recevoir'
          and r.date_echeance = d.dt
          and (r.notes is null or r.notes not like 'Dépôt de garantie%'));
  get diagnostics n = row_count;
  v_inserted := v_inserted + n;
  v_loyers := n;

  -- W3-3 : prévenir les deux parties (une seule fois, idempotent). Bloc isolé :
  -- un échec de notification ne doit JAMAIS annuler les échéances insérées.
  if v_inserted > 0 then
    begin
      perform public.notify_bail_echeances_creees(p_edl_id, v_depot_ins, v_loyers);
    exception when others then
      raise warning 'notify_bail_echeances_creees(%) a échoué : %', p_edl_id, sqlerrm;
    end;
  end if;

  return jsonb_build_object(
    'result', case when v_inserted > 0 then 'generated' else 'already_exists' end,
    'inserted', v_inserted,
    'depot', v_depot_ins,
    'loyers', v_loyers);
end;
$$;

revoke all on function public.generate_bail_echeances_core(bigint)
  from public, anon, authenticated;

-- ── D. notify_nouvelle_demande : nom du locataire + extrait du 1er message ───
-- Le TITRE est du texte brut (Text Flutter) : on retire seulement les
-- caractères de contrôle et on tronque. Le CORPS est rendu en Markdown : on
-- échappe les caractères actifs (nom, extrait, chambre, immeuble), comme
-- `notify_super_admins_nouveau_proprietaire`, sinon un message comme
-- « [cliquez](http://malveillant) » deviendrait un lien dans la boîte du bailleur.
create or replace function public.notify_nouvelle_demande(p_demande_id bigint)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
  v_locataire uuid;
  v_chambre text;
  v_immeuble text;
  v_nom text;
  v_msg text;
  v_title text;
  v_body text;
  v_esc constant text := '([][\\`*_(){}#+.!>~<|-])';
begin
  select i.owner_id, d.locataire_id, c.room_name, i.name
    into v_owner, v_locataire, v_chambre, v_immeuble
    from "Demandes_Contact" d
    left join "Immeubles" i on i.id = d.immeuble_id
    left join "Chambres" c on c.id = d.chambre_id
   where d.id = p_demande_id;

  if v_owner is null then
    raise exception 'demande not found';
  end if;
  if v_locataire is distinct from auth.uid() then
    raise exception 'not allowed';
  end if;

  select nullif(btrim(regexp_replace(left(coalesce(u.full_name, ''), 80),
                                     '[[:cntrl:]]+', ' ', 'g')), '')
    into v_nom
    from "Users_Client" u where u.id = v_locataire;

  -- Premier message du fil (envoyé AVANT l'appel par createWithMessage). Absent
  -- (demande sans message) → pas d'extrait.
  select btrim(regexp_replace(m.body, '\s+', ' ', 'g'))
    into v_msg
    from "Messages" m
   where m.demande_id = p_demande_id and m.sender_id = v_locataire
   order by m.created_at, m.id
   limit 1;
  if v_msg is not null and v_msg <> '' then
    if length(v_msg) > 120 then
      v_msg := btrim(left(v_msg, 119)) || '…';
    end if;
  else
    v_msg := null;
  end if;

  v_title := case when v_nom is null then 'Nouvelle demande de contact'
                  else 'Nouvelle demande de contact — ' || v_nom end;

  v_body := coalesce(
    nullif(concat_ws(' — ',
      regexp_replace(coalesce(v_chambre, ''), v_esc, E'\\\\\\1', 'g'),
      regexp_replace(coalesce(v_immeuble, ''), v_esc, E'\\\\\\1', 'g')), ''),
    'Un locataire souhaite entrer en contact.'
  );
  if v_msg is not null then
    v_body := v_body || E'\n\n« '
      || regexp_replace(v_msg, v_esc, E'\\\\\\1', 'g') || ' »';
  end if;

  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, locataire_id, demande_id)
  values
    (v_owner, v_owner, 'nouvelle_demande', v_title, v_body, v_locataire, p_demande_id);
end;
$$;

revoke execute on function public.notify_nouvelle_demande(bigint) from public, anon;
grant execute on function public.notify_nouvelle_demande(bigint) to authenticated;
