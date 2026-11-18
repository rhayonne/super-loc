-- =============================================================================
-- F1 — Coffre-fort de documents du locataire (saisie une fois, réutilisation)
-- =============================================================================
-- RÈGLES (voulues par le produit)
--   (b) un locataire ne voit / ne liste / n'utilise JAMAIS les documents d'un
--       autre locataire (ni ceux de ses garants) : RLS « propriétaire du coffre »
--       sur la table ET sur storage.objects (`coffre/<locataire_id>/...`).
--   (c) le bailleur DE SA CHAMBRE reçoit une lecture seule (jamais d'écriture).
--       Pas de super admin, pas de membre d'entreprise : lecture du contenu
--       réservée au bailleur lié (`etat_de_lieux.proprietaire_id`).
--   (d) l'accès suit le CYCLE DE VIE DU CONTRAT : il s'arrête dès qu'un EDL de
--       sortie FINALISÉ existe pour l'entrée qui le fondait. Un nouveau contrat
--       (nouvelle entrée) rouvre l'accès. Aucune durée de conservation inventée.
--
-- CHOIX DU LIEN (`can_read_locataire_document`) — le plus étroit :
--   * on n'utilise PAS `can_access_edl` : elle ouvre aussi au super admin et à
--     toute l'entreprise du bailleur ;
--   * bail INDIVIDUEL : uniquement `etat_de_lieux.locataire_id` (le privatif de
--     SA chambre). Le locataire est aussi « preneur » du collectif, mais ce
--     collectif n'a pas de sortie finalisée quand UN colocataire part → passer
--     par le preneur ferait survivre l'accès à son départ ;
--   * bail LOCATION : `locataire_id` peut être nul → seul lien = preneur de
--     l'EDL `commune` de ce bail ;
--   * EDL d'entrée actif, du bailleur appelant ;
--   * ⚠ ANTI-MOISSON : `locataire_id`/preneurs sont écrits par le BAILLEUR. Sans
--     garde, créer un EDL au nom d'un e-mail connu ouvrirait tout le coffre. On
--     exige donc un acte du LOCATAIRE non falsifiable par le bailleur : une ligne
--     `signature_audit` (écrite par l'edge function, service role, sans
--     politique INSERT) où `role='locataire'` et `signer_id` = ce locataire.
--     => l'accès s'ouvre quand le locataire SIGNE l'EDL d'entrée (ou le bail).
--     Le partage avant signature (candidature) est le sujet de F2.
--
-- STOCKAGE : bucket privé `documents`, chemins `coffre/<locataire_id>/<ts>.<ext>`.
--   Le bucket n'acceptait que des images : `application/pdf` y est ajouté
--   (vaut pour tout le bucket, y compris les EDL).
--
-- Appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 \
--     -v ON_ERROR_STOP=1 < supabase/migrations/20261117000300_coffre_documents.sql
-- =============================================================================

-- ─── A. Types de documents (référence) ───────────────────────────────────────
create table if not exists public."Document_Types_Reference" (
  code      text primary key,
  label     text not null,
  categorie text not null check (categorie in ('locataire', 'garant')),
  multiple  boolean not null default false,  -- plusieurs fichiers autorisés (ex. 3 bulletins)
  ordre     integer not null default 0,
  is_active boolean not null default true
);

alter table public."Document_Types_Reference" enable row level security;
revoke all on public."Document_Types_Reference" from anon;
grant select on public."Document_Types_Reference" to authenticated;
grant insert, update, delete on public."Document_Types_Reference" to authenticated;

drop policy if exists document_types_select on public."Document_Types_Reference";
create policy document_types_select on public."Document_Types_Reference"
  for select to authenticated using (true);
drop policy if exists document_types_admin on public."Document_Types_Reference";
create policy document_types_admin on public."Document_Types_Reference"
  for all to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());

insert into public."Document_Types_Reference"(code, label, categorie, multiple, ordre) values
  ('piece_identite',          'Pièce d''identité',                 'locataire', false, 10),
  ('justificatif_domicile',   'Justificatif de domicile',          'locataire', false, 20),
  ('justificatif_revenus',    'Justificatifs de revenus',          'locataire', true,  30),
  ('avis_imposition',         'Avis d''imposition',                'locataire', false, 40),
  ('contrat_travail',         'Contrat de travail',                'locataire', false, 50),
  ('rib',                     'RIB',                               'locataire', false, 60),
  ('attestation_assurance',   'Attestation d''assurance habitation','locataire', false, 70),
  ('garant_piece_identite',   'Pièce d''identité du garant',       'garant',    false, 110),
  ('garant_justificatif_domicile', 'Justificatif de domicile du garant', 'garant', false, 120),
  ('garant_justificatif_revenus', 'Justificatifs de revenus du garant', 'garant', true, 130),
  ('garant_avis_imposition',  'Avis d''imposition du garant',      'garant',    false, 140),
  ('garant_contrat_travail',  'Contrat de travail du garant',      'garant',    false, 150)
on conflict (code) do nothing;

-- ─── B. Documents du coffre ──────────────────────────────────────────────────
create table if not exists public."Documents_Locataire" (
  id           bigint generated always as identity primary key,
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  type_code    text not null references public."Document_Types_Reference"(code),
  garant_id    integer references public."Garants"(id) on delete cascade,
  nom_fichier  text not null check (char_length(nom_fichier) between 1 and 255),
  storage_path text not null unique,
  mime         text not null check (mime in ('application/pdf', 'image/jpeg', 'image/png')),
  taille       integer not null check (taille > 0 and taille <= 10485760),  -- 10 Mo
  actif        boolean not null default true,   -- false = remplacé (en attente de nettoyage)
  created_at   timestamptz not null default now(),
  -- le fichier doit vivre dans le dossier de SON propriétaire (jamais celui d'un autre)
  constraint documents_locataire_path_chk
    check (storage_path like 'coffre/' || owner_id::text || '/%')
);

create index if not exists documents_locataire_owner_idx
  on public."Documents_Locataire"(owner_id, type_code) where actif;
create index if not exists documents_locataire_garant_idx
  on public."Documents_Locataire"(garant_id) where garant_id is not null;

-- Cohérence type/garant + remplacement atomique des types « un seul fichier ».
create or replace function public.documents_locataire_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cat text; v_multiple boolean; v_active boolean; v_garant_owner uuid;
begin
  select categorie, multiple, is_active into v_cat, v_multiple, v_active
    from public."Document_Types_Reference" where code = new.type_code;
  if v_cat is null or not v_active then
    raise exception 'Type de document inconnu ou désactivé.' using errcode = '23514';
  end if;
  if v_cat = 'garant' then
    if new.garant_id is null then
      raise exception 'Un document de garant doit être rattaché à un garant.' using errcode = '23514';
    end if;
    select locataire_id into v_garant_owner from public."Garants" where id = new.garant_id;
    if v_garant_owner is distinct from new.owner_id then
      raise exception 'Ce garant n''appartient pas à ce locataire.' using errcode = '42501';
    end if;
  elsif new.garant_id is not null then
    raise exception 'Ce type de document ne se rattache pas à un garant.' using errcode = '23514';
  end if;

  if tg_op = 'INSERT' and new.actif and not v_multiple then
    update public."Documents_Locataire"
       set actif = false
     where owner_id = new.owner_id and type_code = new.type_code
       and garant_id is not distinct from new.garant_id and actif;
  end if;
  return new;
end $$;
revoke all on function public.documents_locataire_guard() from public, anon, authenticated;

drop trigger if exists trg_documents_locataire_guard on public."Documents_Locataire";
create trigger trg_documents_locataire_guard
  before insert or update of type_code, garant_id, owner_id on public."Documents_Locataire"
  for each row execute function public.documents_locataire_guard();

-- ─── C. Lien contractuel étroit (voir en-tête) ───────────────────────────────
create or replace function public.can_read_locataire_document(p_locataire_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null
     and p_locataire_id is not null
     and exists (
       select 1
         from public.etat_de_lieux e
        where e.proprietaire_id = auth.uid()
          and e.type_edl = 'entree'
          and coalesce(e.actif, true)
          and ( e.locataire_id = p_locataire_id
             or ( e.type_bail = 'location' and e.partie = 'commune'
                  and exists (select 1 from public.etat_de_lieux_preneurs p
                               where p.etat_de_lieux_id = e.id
                                 and p.locataire_id = p_locataire_id)))
          -- acte du locataire, non falsifiable par le bailleur
          and exists (select 1 from public.signature_audit a
                       where a.etat_de_lieux_id = e.id
                         and a.role = 'locataire'
                         and a.signer_id = p_locataire_id)
          -- fin de contrat : sortie finalisée liée à CETTE entrée
          and not exists (select 1 from public.etat_de_lieux s
                           where s.edl_entree_id = e.id
                             and s.type_edl = 'sortie'
                             and s.situation = 'finalise'
                             and coalesce(s.actif, true))
     );
$$;
revoke all on function public.can_read_locataire_document(uuid) from public, anon;
grant execute on function public.can_read_locataire_document(uuid) to authenticated;

-- ─── D. RLS de la table ──────────────────────────────────────────────────────
alter table public."Documents_Locataire" enable row level security;
revoke all on public."Documents_Locataire" from anon;
grant select, insert, update, delete on public."Documents_Locataire" to authenticated;

drop policy if exists documents_locataire_owner on public."Documents_Locataire";
create policy documents_locataire_owner on public."Documents_Locataire"
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

-- Bailleur lié : LECTURE seule, documents actifs uniquement.
drop policy if exists documents_locataire_proprietaire_select on public."Documents_Locataire";
create policy documents_locataire_proprietaire_select on public."Documents_Locataire"
  for select to authenticated
  using (actif and public.can_read_locataire_document(owner_id));

-- ─── E. Storage : bucket privé `documents`, dossier `coffre/<uid>/` ──────────
update storage.buckets
   set allowed_mime_types = array['image/jpeg', 'image/jpg', 'image/png', 'image/gif',
                                  'image/webp', 'application/pdf']
 where id = 'documents';

drop policy if exists documents_coffre_owner on storage.objects;
create policy documents_coffre_owner on storage.objects
  for all to authenticated
  using (bucket_id = 'documents'
     and (storage.foldername(name))[1] = 'coffre'
     and (storage.foldername(name))[2] = (select auth.uid())::text)
  with check (bucket_id = 'documents'
     and (storage.foldername(name))[1] = 'coffre'
     and (storage.foldername(name))[2] = (select auth.uid())::text);

-- Bailleur lié : seulement les fichiers d'un document ACTIF visible pour lui
-- (un document remplacé/inactif n'est plus lisible).
drop policy if exists documents_coffre_proprietaire_select on storage.objects;
create policy documents_coffre_proprietaire_select on storage.objects
  for select to authenticated
  using (bucket_id = 'documents'
     and (storage.foldername(name))[1] = 'coffre'
     and exists (select 1 from public."Documents_Locataire" d
                  where d.storage_path = storage.objects.name
                    and d.actif
                    and public.can_read_locataire_document(d.owner_id)));
