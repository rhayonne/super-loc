-- =============================================================================
-- F4 — Historique par pièce/chambre rechargé dans le nouvel EDL
-- =============================================================================
-- À la création d'un EDL d'entrée, chaque pièce / chambre de l'immeuble reprend
-- son DERNIER ÉTAT CONNU (lignes avec état d'usure/fonctionnement, observations
-- + photos) depuis l'EDL finalisé le plus récent qui la couvre — de façon
-- INDÉPENDANTE par pièce (la cuisine peut venir d'un EDL, le séjour d'un autre).
-- Les EDL sources ne sont JAMAIS modifiés (lecture seule).
--
-- Cette migration apporte :
--   A. `etat_de_lieux_historique` : provenance par pièce/chambre (badge
--      « Dernier état connu — EDL du … », « Inchangée », « Réinitialiser »).
--   B. `edl_candidats_historique(immeuble, exclude)` : UNE requête qui liste les
--      EDL candidats + ce que chacun couvre. Le choix de la source par pièce se
--      fait côté Dart (fonction pure testée) ; la copie se fait côté client
--      sous RLS du propriétaire.
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 \
--     -v ON_ERROR_STOP=1 < supabase/migrations/20261117000500_edl_historique_piece.sql
-- =============================================================================

-- ─── A. Provenance ───────────────────────────────────────────────────────────
create table if not exists public.etat_de_lieux_historique (
  id               bigint generated always as identity primary key,
  etat_de_lieux_id bigint not null references public.etat_de_lieux(id) on delete cascade,
  piece_id         bigint references public."Pieces"(id) on delete cascade,
  chambre_id       bigint references public."Chambres"(id) on delete cascade,
  -- EDL dont l'état a été repris. Pas de FK : l'historique doit survivre à la
  -- suppression (admin) d'un EDL source ; seule la date affichée compte.
  source_edl_id    bigint,
  source_date      date,
  -- repris = état rechargé, à relire · inchange = confirmé « Inchangée » en 1 clic
  -- vierge = l'utilisateur a réinitialisé (repart de zéro)
  statut           text not null default 'repris'
                   check (statut in ('repris','inchange','vierge')),
  -- Observations insérées par la reprise (pour pouvoir « Réinitialiser »).
  copied_obs_ids   bigint[] not null default '{}',
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint edl_historique_cible check ((piece_id is null) <> (chambre_id is null))
);

comment on table public.etat_de_lieux_historique is
  'Provenance du dernier état connu repris dans un EDL, par pièce OU chambre (F4). Ne contient aucune donnée personnelle : seulement l''id/la date de l''EDL source.';

create unique index if not exists edl_historique_piece_uidx
  on public.etat_de_lieux_historique(etat_de_lieux_id, piece_id) where piece_id is not null;
create unique index if not exists edl_historique_chambre_uidx
  on public.etat_de_lieux_historique(etat_de_lieux_id, chambre_id) where chambre_id is not null;

alter table public.etat_de_lieux_historique enable row level security;

drop policy if exists edl_historique_select on public.etat_de_lieux_historique;
create policy edl_historique_select on public.etat_de_lieux_historique
  for select to authenticated using (public.can_access_edl(etat_de_lieux_id));

drop policy if exists edl_historique_write on public.etat_de_lieux_historique;
create policy edl_historique_write on public.etat_de_lieux_historique
  for all to authenticated
  using (public.can_write_edl(etat_de_lieux_id))
  with check (public.can_write_edl(etat_de_lieux_id));

-- Gel des EDL archivés (même modèle que les tables filles, F11).
drop policy if exists archive_gel_insert on public.etat_de_lieux_historique;
drop policy if exists archive_gel_update on public.etat_de_lieux_historique;
drop policy if exists archive_gel_delete on public.etat_de_lieux_historique;
create policy archive_gel_insert on public.etat_de_lieux_historique as restrictive for insert to authenticated
  with check (not public.edl_est_archive(etat_de_lieux_id));
create policy archive_gel_update on public.etat_de_lieux_historique as restrictive for update to authenticated
  using (not public.edl_est_archive(etat_de_lieux_id))
  with check (not public.edl_est_archive(etat_de_lieux_id));
create policy archive_gel_delete on public.etat_de_lieux_historique as restrictive for delete to authenticated
  using (not public.edl_est_archive(etat_de_lieux_id));

revoke all on public.etat_de_lieux_historique from public, anon;
grant select, insert, update, delete on public.etat_de_lieux_historique to authenticated;

-- ─── B. Candidats ────────────────────────────────────────────────────────────
-- Métadonnées SEULEMENT (ids, dates, noms de sections, ids de pièces/chambres
-- couvertes) : aucun nom/identité de locataire, aucune photo. Réservée au
-- propriétaire de l'immeuble (ou super admin).
create or replace function public.edl_candidats_historique(
  p_immeuble_id bigint,
  p_exclude_edl bigint default null
)
returns table (
  edl_id            bigint,
  type_edl          text,
  partie            text,
  chambre_id        bigint,
  date_etat_lieux   date,
  date_finalisation date,
  section_noms      text[],
  obs_piece_ids     bigint[],
  obs_chambre_ids   bigint[]
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'authentification requise' using errcode = '28000';
  end if;
  if not (
    exists (select 1 from public."Immeubles" i
             where i.id = p_immeuble_id and i.owner_id = auth.uid())
    or public.is_super_admin()
  ) then
    raise exception 'accès refusé' using errcode = '42501';
  end if;

  return query
  select e.id::bigint,
         e.type_edl::text,
         e.partie::text,
         e.chambre_id::bigint,
         e.date_etat_lieux::date,
         e.date_finalisation::date,
         coalesce((
           select array_agg(distinct s.nom)
             from public.etat_de_lieux_sections s
            where s.etat_de_lieux_id = e.id
              and (s.commentaire_global is not null
                   or exists (select 1 from public.etat_de_lieux_lignes l
                               where l.section_id = s.id
                                 and (l.etat_usure is not null or l.fonctionnement is not null
                                      or l.commentaires is not null)))
         ), '{}'::text[]),
         coalesce((
           select array_agg(distinct o.piece_id::bigint)
             from public.etat_de_lieux_observations o
            where o.etat_de_lieux_id = e.id and o.piece_id is not null and not o.is_addition
              and (coalesce(o.description, '') <> '' or o.photos <> '[]'::jsonb)
         ), '{}'::bigint[]),
         coalesce((
           select array_agg(distinct coalesce(o.chambre_id, e.chambre_id)::bigint)
             from public.etat_de_lieux_observations o
            where o.etat_de_lieux_id = e.id and not o.is_addition
              and o.piece_id is null
              and coalesce(o.chambre_id, e.chambre_id) is not null
              and (coalesce(o.description, '') <> '' or o.photos <> '[]'::jsonb)
         ), '{}'::bigint[])
    from public.etat_de_lieux e
   where e.immeuble_id = p_immeuble_id
     and e.situation = 'finalise'
     and e.actif is not false
     and (p_exclude_edl is null or e.id <> p_exclude_edl)
   order by e.date_etat_lieux desc, e.id desc
   limit 40;
end;
$$;

revoke all on function public.edl_candidats_historique(bigint, bigint) from public, anon;
grant execute on function public.edl_candidats_historique(bigint, bigint) to authenticated;
