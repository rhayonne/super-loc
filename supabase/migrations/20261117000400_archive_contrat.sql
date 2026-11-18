-- =============================================================================
-- F11 — Archive IMMUABLE du contrat finalisé (consultable par les deux parties)
-- =============================================================================
-- Un contrat est « finalisé » quand l'EDL de SORTIE passe à `finalise` (le
-- locataire quitte la chambre). À cet instant, dans la MÊME transaction que le
-- `UPDATE` du `finaliser(...)`, un trigger fige un instantané du contrat dans
-- `Contrat_Archives`, puis gèle les EDL (entrée + sortie) qui le composent.
--
-- DÉCISIONS (voir le rapport) :
--   * Instantané JSON + PDF générés À LA DEMANDE (cachet « Archive — document
--     figé »), pas de PDF uploadé au moment de la sortie : la génération est
--     côté client (Dart) et un upload n'est pas atomique avec la finalisation
--     (échec à mi-chemin = archive sans documents). La source des PDF (EDL
--     entrée/sortie, bail) est elle-même GELÉE en base → le PDF régénéré est
--     identique au contenu archivé.
--   * Archivage à la finalisation de la sortie (pas à l'acceptation ni à la
--     résiliation) ; les étapes de clôture qui SUIVENT restent possibles :
--       1. acceptation/signature du locataire sur la sortie ;
--       2. `resilierBail` / `annulerResiliation` (colonnes de préavis/congé
--          de l'EDL d'entrée) ;
--       3. décompte de vétusté, récettes, caution (autres tables, non gelées :
--          ils sont des « références résolues à la lecture », pas copiés).
--   * Bail individuel : on archive le PRIVATIF (sortie) ; le collectif
--     (parties communes) est PARTAGÉ avec les colocataires encore sous contrat :
--     il n'est JAMAIS gelé. Bail location : EDL commune de sortie, une archive
--     par preneur (contrat unique, plusieurs titulaires).
--   * Pas de clés étrangères sur `Contrat_Archives` : un CASCADE/SET NULL
--     frapperait le trigger d'immuabilité (suppression d'un immeuble ou d'un
--     compte = erreur obscure). Le snapshot est la source de vérité.
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 \
--     -v ON_ERROR_STOP=1 < supabase/migrations/20261117000400_archive_contrat.sql
-- =============================================================================

-- ─── A. Table ────────────────────────────────────────────────────────────────
create table if not exists public."Contrat_Archives" (
  id              bigint generated always as identity primary key,
  edl_entree_id   bigint,
  edl_sortie_id   bigint not null,
  proprietaire_id uuid   not null,
  locataire_id    uuid,
  immeuble_id     bigint,
  chambre_id      bigint,
  snapshot        jsonb  not null,
  documents       jsonb  not null,
  archived_at     timestamptz not null default now()
);

comment on table public."Contrat_Archives" is
  'Archive IMMUABLE d''un contrat finalisé (EDL de sortie finalisé). Pas de FK (le snapshot est la source de vérité). Lecture : le locataire et le propriétaire du contrat uniquement.';

-- Idempotence : une archive par (sortie, locataire) ; locataire NULL = une seule.
create unique index if not exists contrat_archives_sortie_locataire_uidx
  on public."Contrat_Archives"(edl_sortie_id,
     coalesce(locataire_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists contrat_archives_entree_idx on public."Contrat_Archives"(edl_entree_id);
create index if not exists contrat_archives_locataire_idx on public."Contrat_Archives"(locataire_id);
create index if not exists contrat_archives_proprietaire_idx on public."Contrat_Archives"(proprietaire_id);

alter table public."Contrat_Archives" enable row level security;

-- SELECT : les deux parties du contrat, rien d'autre (ni entreprise, ni super
-- admin — question produit ouverte, voir le rapport). Aucune policy d'écriture :
-- seule la fonction SECURITY DEFINER du trigger insère.
drop policy if exists contrat_archives_parties_select on public."Contrat_Archives";
create policy contrat_archives_parties_select on public."Contrat_Archives"
  for select to authenticated
  using (
    locataire_id    = (select auth.uid())
    or proprietaire_id = (select auth.uid())
  );

revoke all on public."Contrat_Archives" from public, anon, authenticated, service_role;
grant select on public."Contrat_Archives" to authenticated;
-- service_role : lecture seule aussi (pas d'écriture hors fonction de maintenance).
grant select on public."Contrat_Archives" to service_role;

-- ─── B. Immuabilité de la table ──────────────────────────────────────────────
-- Aucune exception pour auth.uid() IS NULL, service_role ni super admin. Seule
-- issue : `archive_maintenance_delete()` (fonction explicite, voir plus bas),
-- qui pose un GUC local ET n'est exécutable que par le propriétaire de la base.
create or replace function public.contrat_archives_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_setting('app.archive_maintenance', true) = 'on'
     and current_user = 'postgres' then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  raise exception 'Archive de contrat non modifiable (% refusé).', tg_op
    using errcode = '42501';
end;
$$;

drop trigger if exists trg_contrat_archives_immutable on public."Contrat_Archives";
create trigger trg_contrat_archives_immutable
  before update or delete on public."Contrat_Archives"
  for each row execute function public.contrat_archives_immutable();

drop trigger if exists trg_contrat_archives_no_truncate on public."Contrat_Archives";
create trigger trg_contrat_archives_no_truncate
  before truncate on public."Contrat_Archives"
  for each statement execute function public.contrat_archives_immutable();

-- Fonction de maintenance EXPLICITE (RGPD : effacement légal, erreur de test…).
-- Non exécutable par anon/authenticated/service_role : à lancer en SQL direct
-- (rôle postgres), avec une raison tracée.
create or replace function public.archive_maintenance_delete(p_id bigint, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'Raison obligatoire.';
  end if;
  perform set_config('app.archive_maintenance', 'on', true);
  delete from public."Contrat_Archives" where id = p_id;
  raise notice 'Archive % supprimée (maintenance) : %', p_id, p_reason;
  perform set_config('app.archive_maintenance', 'off', true);
end;
$$;
revoke all on function public.archive_maintenance_delete(bigint, text)
  from public, anon, authenticated, service_role;

-- ─── C. Prédicat « EDL d'un contrat archivé » ───────────────────────────────
create or replace function public.edl_est_archive(p_edl_id bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public."Contrat_Archives" a
     where a.edl_sortie_id = p_edl_id or a.edl_entree_id = p_edl_id
  );
$$;
revoke all on function public.edl_est_archive(bigint) from public, anon;
grant execute on function public.edl_est_archive(bigint) to authenticated, service_role;

-- Fenêtre d'additions/avenant : fermée pour un contrat archivé.
create or replace function public.edl_additions_open(p_edl_id integer)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.etat_de_lieux e
     where e.id = p_edl_id
       and e.situation = 'finalise'
       and not public.edl_est_archive(e.id)
       and (e.date_finalisation is null
            or now() < (e.date_finalisation::timestamptz
                        + make_interval(days => coalesce(e.avenant_window_days, 30))))
  );
$$;

-- ─── D. Création atomique de l'archive ──────────────────────────────────────
create or replace function public.create_contrat_archive()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_entree   public.etat_de_lieux;
  v_imm      public."Immeubles";
  v_ch       public."Chambres";
  v_prop     text;
  v_garants  jsonb;
  v_preneurs jsonb;
  v_snap     jsonb;
  v_docs     jsonb;
  v_locs     uuid[];
  v_loc      uuid;
begin
  -- Individuel : seul le PRIVATIF est archivé (le collectif est partagé).
  -- Location : l'EDL commune est l'unique EDL du contrat.
  if not (
       (new.partie = 'privative')
    or (new.partie = 'commune' and new.type_bail = 'location')
  ) then
    return new;
  end if;

  if new.edl_entree_id is not null then
    select * into v_entree from public.etat_de_lieux where id = new.edl_entree_id;
  end if;
  select * into v_imm from public."Immeubles" where id = new.immeuble_id;
  if new.chambre_id is not null then
    select * into v_ch from public."Chambres" where id = new.chambre_id;
  end if;
  select full_name into v_prop from public."Users_Client" where id = new.proprietaire_id;

  -- Locataires du contrat : preneurs (location) + locataire direct (privatif).
  select coalesce(array_agg(distinct x), array[]::uuid[]) into v_locs from (
    select new.locataire_id as x where new.locataire_id is not null
    union
    select pr.locataire_id from public.etat_de_lieux_preneurs pr
     where pr.etat_de_lieux_id in (new.id, coalesce(new.edl_entree_id, new.id))
       and pr.locataire_id is not null
       and new.partie = 'commune'
  ) s;

  select coalesce(jsonb_agg(jsonb_build_object(
           'locataire_id', pr.locataire_id, 'nom', pr.nom) order by pr.ordre), '[]'::jsonb)
    into v_preneurs
    from public.etat_de_lieux_preneurs pr
   where pr.etat_de_lieux_id = coalesce(new.edl_entree_id, new.id);

  -- Garants rattachés à l'EDL d'entrée (le bail) — nom/type seulement : pas
  -- d'IBAN, ni revenus, ni coordonnées.
  select coalesce(jsonb_agg(jsonb_build_object(
           'nom', g.nom, 'prenom', g.prenom,
           'type_garant', g.type_garant, 'type_caution', g.type_caution)), '[]'::jsonb)
    into v_garants
    from public.etat_de_lieux_garants eg
    join public."Garants" g on g.id = eg.garant_id
   where eg.etat_de_lieux_id = coalesce(new.edl_entree_id, new.id);

  v_snap := jsonb_build_object(
    'version', 1,
    'type_bail', new.type_bail,
    'proprietaire', jsonb_build_object('id', new.proprietaire_id, 'nom', v_prop),
    'preneurs', v_preneurs,
    'garants', v_garants,
    'bail_avec_garant', coalesce(v_entree.bail_avec_garant, new.bail_avec_garant),
    'immeuble', jsonb_build_object(
        'id', v_imm.id, 'nom', v_imm.name, 'adresse', v_imm.address,
        'ville', v_imm.city, 'code_postal', v_imm.code_postal,
        'meuble', v_imm.location_meuble),
    'chambre', case when v_ch.id is null then null else jsonb_build_object(
        'id', v_ch.id, 'nom', v_ch.room_name, 'm2', v_ch.m2) end,
    'loyer', coalesce(v_ch.prix_loyer, v_imm.prix_loyer),
    'depot_garantie_mois', coalesce(v_ch.depot_garantie_mois, v_imm.depot_garantie_mois),
    'duree_bail_mois', coalesce(v_entree.duree_bail_mois, v_ch.duree_bail_mois, v_imm.duree_bail_mois),
    'caution_mode', v_entree.caution_mode,
    'dates', jsonb_build_object(
        'entree_edl',  v_entree.date_etat_lieux,
        'debut_bail',  v_entree.date_debut_bail,
        'fin_bail',    v_entree.date_fin_bail,
        'sortie_edl',  new.date_etat_lieux,
        'bail_signe_locataire_at',    v_entree.bail_locataire_signed_at,
        'bail_signe_proprietaire_at', v_entree.bail_proprietaire_signed_at,
        'sortie_signee_proprietaire_at', new.proprietaire_signed_at),
    'archived_from', 'edl_sortie_finalise'
  );

  v_docs := jsonb_build_object(
    'edl_entree_id', new.edl_entree_id,
    'edl_sortie_id', new.id,
    'edl_collectif_entree_id', v_entree.edl_collectif_id,
    'edl_collectif_sortie_id', new.edl_collectif_id,
    'bail', jsonb_build_object('edl_id', new.edl_entree_id,
        'signe', (v_entree.bail_locataire_signed_at is not null
                  and v_entree.bail_proprietaire_signed_at is not null)),
    -- Références RÉSOLUES À LA LECTURE (tables non gelées : elles évoluent
    -- après la sortie — vétusté, quittances, résiliation, caution).
    'resolus_a_la_lecture', jsonb_build_array(
        'vetuste_decompte', 'recettes', 'acte_resiliation')
  );

  -- Aucun locataire connu : une seule archive (locataire NULL) pour que le gel
  -- et la lecture propriétaire fonctionnent quand même.
  if coalesce(array_length(v_locs, 1), 0) = 0 then
    v_locs := array[null::uuid];
  end if;

  foreach v_loc in array v_locs loop
    insert into public."Contrat_Archives"(
      edl_entree_id, edl_sortie_id, proprietaire_id, locataire_id,
      immeuble_id, chambre_id, snapshot, documents)
    values (
      new.edl_entree_id, new.id, new.proprietaire_id, v_loc,
      new.immeuble_id, new.chambre_id, v_snap, v_docs)
    on conflict do nothing;
  end loop;

  return new;
end;
$$;

drop trigger if exists trg_create_contrat_archive on public.etat_de_lieux;
create trigger trg_create_contrat_archive
  after update of situation on public.etat_de_lieux
  for each row
  when (old.situation is distinct from 'finalise'
        and new.situation = 'finalise'
        and new.type_edl = 'sortie')
  execute function public.create_contrat_archive();

-- ─── E. Gel des EDL d'un contrat archivé ────────────────────────────────────
-- Colonnes encore modifiables APRÈS archivage (étapes de clôture) :
--   acceptation/signature locataire de la sortie, relance de signature,
--   résiliation (congé/préavis/fin effective/motif).
-- + chambre_id/entreprise_id → NULL (FK ON DELETE SET NULL).
create or replace function public.guard_archived_edl()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_allowed text[] := array[
    'locataire_accepte', 'date_finalisation',
    'locataire_signed_at', 'locataire_signature_url',
    'last_signature_request_at',
    'preavis_mois', 'bail_conge_date', 'bail_fin_effective',
    'bail_resilie_motif', 'bail_resilie_at'
  ];
  v_changed text[];
begin
  if not public.edl_est_archive(old.id) then
    return case tg_op when 'DELETE' then old else new end;
  end if;

  if current_setting('app.archive_maintenance', true) = 'on'
     and current_user = 'postgres' then
    return case tg_op when 'DELETE' then old else new end;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'EDL appartenant à un contrat archivé : suppression impossible.'
      using errcode = '42501';
  end if;

  select coalesce(array_agg(n.key), array[]::text[])
    into v_changed
    from jsonb_each(to_jsonb(new)) n
   where n.value is distinct from (to_jsonb(old) -> n.key)
     and not (n.key = 'chambre_id'    and new.chambre_id    is null)
     and not (n.key = 'entreprise_id' and new.entreprise_id is null);

  if not (v_changed <@ v_allowed) then
    raise exception 'EDL appartenant à un contrat archivé : modification refusée (champs : %).',
      array_to_string(array(select unnest(v_changed) except select unnest(v_allowed)), ', ')
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- `zz` : s'exécute APRÈS les autres triggers BEFORE UPDATE (voit le NEW final).
drop trigger if exists trg_zz_guard_archived_edl on public.etat_de_lieux;
create trigger trg_zz_guard_archived_edl
  before update or delete on public.etat_de_lieux
  for each row execute function public.guard_archived_edl();

-- Tables filles : une policy RESTRICTIVE (s'ajoute en ET à toutes les autres,
-- super admin compris) interdit l'écriture sur un EDL archivé. SELECT inchangé.
do $$
declare
  t text;
  cmd text;
begin
  foreach t in array array['etat_de_lieux_sections','etat_de_lieux_releves',
                           'etat_de_lieux_cles','etat_de_lieux_preneurs',
                           'etat_de_lieux_garants'] loop
    foreach cmd in array array['insert','update','delete'] loop
      execute format('drop policy if exists archive_gel_%s on public.%I', cmd, t);
    end loop;
    execute format($f$create policy archive_gel_insert on public.%I as restrictive for insert to authenticated
                      with check (not public.edl_est_archive(etat_de_lieux_id))$f$, t);
    execute format($f$create policy archive_gel_update on public.%I as restrictive for update to authenticated
                      using (not public.edl_est_archive(etat_de_lieux_id))
                      with check (not public.edl_est_archive(etat_de_lieux_id))$f$, t);
    execute format($f$create policy archive_gel_delete on public.%I as restrictive for delete to authenticated
                      using (not public.edl_est_archive(etat_de_lieux_id))$f$, t);
  end loop;
end $$;

-- Lignes : via la section.
drop policy if exists archive_gel_insert on public.etat_de_lieux_lignes;
drop policy if exists archive_gel_update on public.etat_de_lieux_lignes;
drop policy if exists archive_gel_delete on public.etat_de_lieux_lignes;
create policy archive_gel_insert on public.etat_de_lieux_lignes as restrictive for insert to authenticated
  with check (not exists (select 1 from public.etat_de_lieux_sections s
     where s.id = section_id and public.edl_est_archive(s.etat_de_lieux_id)));
create policy archive_gel_update on public.etat_de_lieux_lignes as restrictive for update to authenticated
  using (not exists (select 1 from public.etat_de_lieux_sections s
     where s.id = section_id and public.edl_est_archive(s.etat_de_lieux_id)))
  with check (not exists (select 1 from public.etat_de_lieux_sections s
     where s.id = section_id and public.edl_est_archive(s.etat_de_lieux_id)));
create policy archive_gel_delete on public.etat_de_lieux_lignes as restrictive for delete to authenticated
  using (not exists (select 1 from public.etat_de_lieux_sections s
     where s.id = section_id and public.edl_est_archive(s.etat_de_lieux_id)));

-- Observations : déjà bloquées après `finalise` (sauf additions → fermées plus
-- haut via edl_additions_open) ; le super admin (policy ALL) reste couvert par :
drop policy if exists archive_gel_insert on public.etat_de_lieux_observations;
drop policy if exists archive_gel_update on public.etat_de_lieux_observations;
drop policy if exists archive_gel_delete on public.etat_de_lieux_observations;
create policy archive_gel_insert on public.etat_de_lieux_observations as restrictive for insert to authenticated
  with check (not public.edl_est_archive(etat_de_lieux_id));
create policy archive_gel_update on public.etat_de_lieux_observations as restrictive for update to authenticated
  using (not public.edl_est_archive(etat_de_lieux_id))
  with check (not public.edl_est_archive(etat_de_lieux_id));
create policy archive_gel_delete on public.etat_de_lieux_observations as restrictive for delete to authenticated
  using (not public.edl_est_archive(etat_de_lieux_id));
