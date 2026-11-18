-- =============================================================================
-- F2 — Candidature simplifiée : partage du dossier (coffre) à la candidature
-- =============================================================================
-- DÉCISION DE CONFIDENTIALITÉ : le partage est un CONSENTEMENT EXPLICITE, PAR
-- CANDIDATURE (demande de contact) ET PAR DOCUMENT, révocable à tout moment, et
-- limité au propriétaire de l'immeuble de CETTE demande. Aucune lecture large :
--   * le propriétaire lit UNIQUEMENT les documents listés dans
--     `Candidature_Documents` et non révoqués ;
--   * tant que la demande est active : `statut <> 'ignore'` (refus = coupure
--     immédiate) et qu'au moins une ligne non révoquée existe (« retirer » =
--     révoquer toutes les lignes de la demande) ;
--   * un document remplacé/supprimé (`actif = false`) n'est plus lisible ;
--   * super admin / membres d'entreprise : AUCUNE lecture (seul `Immeubles.owner_id`
--     ouvre l'accès) ; anon : rien ;
--   * à la signature de l'EDL d'entrée, la règle F1 existante
--     (`can_read_locataire_document`) prend le relais — non modifiée.
-- Les politiques F1 ne sont pas touchées : on AJOUTE des politiques SELECT.
--
-- « Demande retirée » : `Demandes_Contact` n'a pas de colonne dédiée (et pas de
-- UPDATE locataire). Retirer sa candidature = révoquer toutes ses lignes.
--
-- Appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 \
--     -v ON_ERROR_STOP=1 < supabase/migrations/20261117000600_candidature_dossier.sql
-- =============================================================================

-- ─── A. Table des consentements ──────────────────────────────────────────────
create table if not exists public."Candidature_Documents" (
  id          bigint generated always as identity primary key,
  demande_id  bigint not null references public."Demandes_Contact"(id) on delete cascade,
  document_id bigint not null references public."Documents_Locataire"(id) on delete cascade,
  shared_at   timestamptz not null default now(),
  revoked_at  timestamptz,
  constraint candidature_documents_unique unique (demande_id, document_id)
);
create index if not exists candidature_documents_demande_idx
  on public."Candidature_Documents"(demande_id);
create index if not exists candidature_documents_document_idx
  on public."Candidature_Documents"(document_id) where revoked_at is null;

-- ─── B. Garde : le locataire ne partage QUE ses documents, sur SA demande ────
create or replace function public.candidature_documents_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_loc uuid; v_doc_owner uuid; v_actif boolean;
begin
  -- service role / GoTrue / cron : pas de contrôle (jamais des données client).
  if auth.uid() is null then return new; end if;

  if tg_op = 'INSERT' then
    select locataire_id into v_loc from public."Demandes_Contact" where id = new.demande_id;
    if v_loc is distinct from auth.uid() then
      raise exception 'Cette candidature ne vous appartient pas.' using errcode = '42501';
    end if;
    select owner_id, actif into v_doc_owner, v_actif
      from public."Documents_Locataire" where id = new.document_id;
    if v_doc_owner is distinct from v_loc or not coalesce(v_actif, false) then
      raise exception 'Document introuvable ou non partageable.' using errcode = '42501';
    end if;
    new.shared_at := now();
    new.revoked_at := null;
    return new;
  end if;

  -- UPDATE : seul `revoked_at` bouge. Re-consentir (revoked_at → null) remet
  -- `shared_at` à jour, mais seulement pour un document encore actif.
  if new.demande_id is distinct from old.demande_id
     or new.document_id is distinct from old.document_id
     or new.id is distinct from old.id then
    raise exception 'Lien de partage immuable.' using errcode = '42501';
  end if;
  if new.revoked_at is null and old.revoked_at is not null then
    select actif into v_actif from public."Documents_Locataire" where id = new.document_id;
    if not coalesce(v_actif, false) then
      raise exception 'Document introuvable ou non partageable.' using errcode = '42501';
    end if;
    new.shared_at := now();
  elsif new.revoked_at is not null then
    new.revoked_at := coalesce(old.revoked_at, now());  -- horodatage serveur
    new.shared_at := old.shared_at;
  else
    new.shared_at := old.shared_at;
  end if;
  return new;
end $$;
revoke all on function public.candidature_documents_guard() from public, anon, authenticated;

drop trigger if exists trg_candidature_documents_guard on public."Candidature_Documents";
create trigger trg_candidature_documents_guard
  before insert or update on public."Candidature_Documents"
  for each row execute function public.candidature_documents_guard();

-- ─── C. Lien d'accès le plus étroit ──────────────────────────────────────────
-- `Immeubles.owner_id` uniquement : ni super admin, ni entreprise.
create or replace function public.can_read_candidature_document(p_document_id bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null
     and p_document_id is not null
     and exists (
       select 1
         from public."Candidature_Documents" cd
         join public."Demandes_Contact" d on d.id = cd.demande_id
         join public."Immeubles" i on i.id = d.immeuble_id
         join public."Documents_Locataire" doc on doc.id = cd.document_id
        where cd.document_id = p_document_id
          and cd.revoked_at is null
          and d.statut <> 'ignore'
          and i.owner_id = auth.uid()
          and doc.actif
          and doc.owner_id = d.locataire_id
     );
$$;
revoke all on function public.can_read_candidature_document(bigint) from public, anon;
grant execute on function public.can_read_candidature_document(bigint) to authenticated;

-- Variante par demande (RLS de la table de consentements, côté propriétaire).
create or replace function public.can_read_candidature_demande(p_demande_id bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null
     and exists (
       select 1 from public."Demandes_Contact" d
         join public."Immeubles" i on i.id = d.immeuble_id
        where d.id = p_demande_id
          and d.statut <> 'ignore'
          and i.owner_id = auth.uid());
$$;
revoke all on function public.can_read_candidature_demande(bigint) from public, anon;
grant execute on function public.can_read_candidature_demande(bigint) to authenticated;

-- ─── D. RLS de la table ──────────────────────────────────────────────────────
alter table public."Candidature_Documents" enable row level security;
revoke all on public."Candidature_Documents" from anon, authenticated;
grant select, insert, update on public."Candidature_Documents" to authenticated;

-- Locataire : lit / crée / révoque SES lignes (la garde vérifie le reste).
drop policy if exists candidature_documents_locataire_select on public."Candidature_Documents";
create policy candidature_documents_locataire_select on public."Candidature_Documents"
  for select to authenticated
  using (exists (select 1 from public."Demandes_Contact" d
                  where d.id = demande_id and d.locataire_id = (select auth.uid())));

drop policy if exists candidature_documents_locataire_insert on public."Candidature_Documents";
create policy candidature_documents_locataire_insert on public."Candidature_Documents"
  for insert to authenticated
  with check (exists (select 1 from public."Demandes_Contact" d
                       where d.id = demande_id and d.locataire_id = (select auth.uid())));

drop policy if exists candidature_documents_locataire_update on public."Candidature_Documents";
create policy candidature_documents_locataire_update on public."Candidature_Documents"
  for update to authenticated
  using (exists (select 1 from public."Demandes_Contact" d
                  where d.id = demande_id and d.locataire_id = (select auth.uid())))
  with check (exists (select 1 from public."Demandes_Contact" d
                       where d.id = demande_id and d.locataire_id = (select auth.uid())));

-- Propriétaire de l'immeuble : LECTURE des lignes non révoquées d'une demande
-- active. Jamais d'écriture.
drop policy if exists candidature_documents_proprietaire_select on public."Candidature_Documents";
create policy candidature_documents_proprietaire_select on public."Candidature_Documents"
  for select to authenticated
  using (revoked_at is null and public.can_read_candidature_demande(demande_id));

-- ─── E. Lecture des documents partagés (politiques AJOUTÉES, F1 intacte) ────
drop policy if exists documents_locataire_candidature_select on public."Documents_Locataire";
create policy documents_locataire_candidature_select on public."Documents_Locataire"
  for select to authenticated
  using (actif and public.can_read_candidature_document(id));

drop policy if exists documents_coffre_candidature_select on storage.objects;
create policy documents_coffre_candidature_select on storage.objects
  for select to authenticated
  using (bucket_id = 'documents'
     and (storage.foldername(name))[1] = 'coffre'
     and exists (select 1 from public."Documents_Locataire" d
                  where d.storage_path = storage.objects.name
                    and d.actif
                    and public.can_read_candidature_document(d.id)));

-- ─── F. Notification : mention « dossier partagé » (nombre seulement) ────────
-- Corps identique à 20261116020000 ; seule la ligne finale est ajoutée. Aucun
-- type/nom de document n'est écrit dans la notification.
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
  v_nb int;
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

  -- Candidature avec dossier : seulement le NOMBRE de documents partagés.
  select count(*) into v_nb from "Candidature_Documents"
   where demande_id = p_demande_id and revoked_at is null;
  if v_nb > 0 then
    v_body := v_body || E'\n\nDossier partagé : ' || v_nb
      || case when v_nb > 1 then ' documents' else ' document' end;
  end if;

  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, locataire_id, demande_id)
  values
    (v_owner, v_owner, 'nouvelle_demande', v_title, v_body, v_locataire, p_demande_id);
end;
$$;

revoke execute on function public.notify_nouvelle_demande(bigint) from public, anon;
grant execute on function public.notify_nouvelle_demande(bigint) to authenticated;
