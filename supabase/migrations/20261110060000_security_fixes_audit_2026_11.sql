-- =============================================================================
-- Correctifs de sécurité EN ATTENTE — audit 2026-11
-- =============================================================================
-- Voir docs/infra/SECURITY_AUDIT_2026-11.md (identifiants C3, A1…B4).
--
-- Intégré comme migration le 10/11/2026 (testé en local, puis Coolify, puis prod).
--
-- Idempotent : CREATE OR REPLACE / DROP … IF EXISTS partout. Chaque section
-- est indépendante (on peut les appliquer une à une), mais l'ordre conseillé
-- est l'ordre du fichier (gravité décroissante).
--
-- Hors périmètre : l'escalade signup → super_admin (C0), déjà corrigée par la
-- session principale (migration 20261109234934_fix_signup_role_escalation.sql).
--
-- Convention partout : `auth.uid() IS NULL` = appel service_role / GoTrue /
-- pg_cron / SQL direct → laissé passer (les edge functions et le cron en
-- dépendent). `is_super_admin()` → laissé passer.
-- =============================================================================

-- (transaction gérée par l'outil de migration)

-- -----------------------------------------------------------------------------
-- §1 (C3 — CRITIQUE) Users_Client : colonnes privilégiées modifiables par
--     l'utilisateur lui-même
-- -----------------------------------------------------------------------------
-- La policy `users_client_update` (id = auth.uid()) + le GRANT UPDATE sur
-- toutes les colonnes laissent tout compte modifier SA ligne :
--   • entreprise_id → current_user_entreprise_id() ouvre les données d'une
--     autre entreprise (Immeubles, Factures, Fournisseurs/IBAN, Visites, EDL,
--     can_manage_immeuble, can_access_edl, storage des EDL) ;
--   • group_id → hérite des permissions d'un groupe privilégié ;
--   • active → un propriétaire en attente s'auto-active (modèle payant) ;
--   • email / invited_by_proprietaire_id / invitation_* → usurpation, rattachement.
-- `prevent_role_self_escalation` ne protège que `type_user_id`.
--
-- Pas de REVOKE par colonne : les écrans d'administration (UserManagement,
-- Entreprises) écrivent `active`/`group_id`/`entreprise_id` en tant que rôle
-- `authenticated`. On filtre donc par ACTEUR dans un trigger.
--
-- Nom en `trg_a_…` : les triggers BEFORE s'exécutent par ordre alphabétique ;
-- celui-ci doit passer AVANT `trg_set_default_user_group` (qui recalcule
-- group_id quand le type change) pour ne pas bloquer ce recalcul légitime.

create or replace function public.guard_users_client_columns()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid        uuid := auth.uid();
  v_actor      text;
  v_old_code   text;
  v_new_code   text;
  v_group_code text;
begin
  if v_uid is null or public.is_super_admin() then
    return new;
  end if;

  v_actor := public.current_user_role();

  if tg_op = 'INSERT' then
    -- Seule voie : policy users_client_insert (id = auth.uid()) — la ligne est
    -- normalement créée par le trigger auth (handle_new_auth_user). On
    -- neutralise tout champ privilégié fourni par le client.
    select code into v_new_code from "User_Types_Reference" where id = new.type_user_id;
    if v_new_code is distinct from 'locataire' and v_new_code is distinct from 'proprietaire' then
      select id into new.type_user_id from "User_Types_Reference" where code = 'locataire';
      v_new_code := 'locataire';
    end if;
    new.active                     := (v_new_code = 'locataire');
    new.entreprise_id              := null;
    new.group_id                   := null;   -- recalculé par trg_set_default_user_group
    new.invited_by_proprietaire_id := null;
    new.invitation_email_sent      := false;
    new.invitation_sent_at         := null;
    return new;
  end if;

  -- ── UPDATE de SA propre ligne ──────────────────────────────────────────────
  if old.id = v_uid then
    if new.id                         is distinct from old.id
       or new.active                     is distinct from old.active
       or new.group_id                   is distinct from old.group_id
       or new.entreprise_id              is distinct from old.entreprise_id
       or new.email                      is distinct from old.email
       or new.invited_by_proprietaire_id is distinct from old.invited_by_proprietaire_id
       or new.invitation_email_sent      is distinct from old.invitation_email_sent
       or new.invitation_sent_at         is distinct from old.invitation_sent_at
       or new.created_at                 is distinct from old.created_at then
      raise exception 'Modification de champs protégés du compte interdite.'
        using errcode = '42501';
    end if;
    return new;
  end if;

  -- ── UPDATE de la ligne d'un AUTRE (RLS : admin_groupe / admin_systeme) ─────
  select code into v_old_code from "User_Types_Reference" where id = old.type_user_id;
  if v_old_code in ('super_admin', 'admin_systeme') then
    raise exception 'Seul le super admin peut modifier un compte d''administration.'
      using errcode = '42501';
  end if;

  if new.id is distinct from old.id
     or new.email is distinct from old.email
     or new.created_at is distinct from old.created_at
     or new.invited_by_proprietaire_id is distinct from old.invited_by_proprietaire_id then
    raise exception 'Modification de champs protégés du compte interdite.'
      using errcode = '42501';
  end if;

  if new.group_id is distinct from old.group_id and new.group_id is not null then
    select code into v_group_code from "User_Groups" where id = new.group_id;
    if v_actor = 'admin_groupe'
       and v_group_code is distinct from 'proprietaires'
       and v_group_code is distinct from 'locataires' then
      raise exception 'Groupe non attribuable par un admin de groupe.'
        using errcode = '42501';
    end if;
    if v_actor = 'admin_systeme'
       and v_group_code in ('super_admins', 'admin_systeme') then
      raise exception 'Groupe réservé au super admin.'
        using errcode = '42501';
    end if;
  end if;

  if v_actor = 'admin_groupe'
     and new.entreprise_id is distinct from public.current_user_entreprise_id() then
    raise exception 'Entreprise non attribuable.' using errcode = '42501';
  end if;

  return new;
end;
$$;

revoke all on function public.guard_users_client_columns() from public, anon, authenticated;

drop trigger if exists trg_a_guard_users_client_columns on public."Users_Client";
create trigger trg_a_guard_users_client_columns
  before insert or update on public."Users_Client"
  for each row execute function public.guard_users_client_columns();


-- -----------------------------------------------------------------------------
-- §2 (A1 — HAUTE) etat_de_lieux : le locataire peut réécrire tout l'EDL
-- -----------------------------------------------------------------------------
-- Policy `locataire_update_accepte` : USING/WITH CHECK = locataire_id = uid,
-- sans restriction de colonnes → le locataire pouvait dé-finaliser, changer
-- montant/dates/caution, remplacer la signature du bailleur, `actif`, etc.
--
-- Colonnes écrites par le côté locataire dans l'app (vérifié par grep) :
--   locataireAccepter → locataire_accepte, date_finalisation,
--                       locataire_signed_at, locataire_signature_url
--   setBailSignature('locataire') → bail_locataire_signature_url,
--                                   bail_locataire_signed_at
--   setCaution → caution_mode, caution_details
-- + règles métier : acceptation seulement si finalisé, irréversible ;
--   signatures du locataire immuables une fois posées.

create or replace function public.guard_etat_de_lieux_locataire_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_allowed  text[] := array[
    'locataire_accepte', 'date_finalisation',
    'locataire_signed_at', 'locataire_signature_url',
    'bail_locataire_signature_url', 'bail_locataire_signed_at'
    -- caution_mode/caution_details retirés (revue 10/11) : l'éditeur de
    -- caution est en lecture seule côté locataire.
  ];
  v_changed  text[];
begin
  if v_uid is null or public.is_super_admin() then
    return new;
  end if;

  -- Côté bailleur (propriétaire ou membre de l'entreprise avec edl.edit) :
  -- régi par proprietaire_update_etat_de_lieux, pas par ce trigger.
  if old.proprietaire_id = v_uid
     or (old.entreprise_id is not null
         and old.entreprise_id = public.current_user_entreprise_id()
         and public.has_permission(v_uid, 'edl.edit')) then
    return new;
  end if;

  -- Ici : la seule policy UPDATE restante est celle du locataire.
  select coalesce(array_agg(n.key), array[]::text[])
    into v_changed
    from jsonb_each(to_jsonb(new)) n
   where n.value is distinct from (to_jsonb(old) -> n.key);

  if not (v_changed <@ v_allowed) then
    raise exception 'Le locataire ne peut modifier que son acceptation et ses signatures (champs refusés : %).',
      array_to_string(array(select unnest(v_changed) except select unnest(v_allowed)), ', ')
      using errcode = '42501';
  end if;

  if new.locataire_accepte is distinct from old.locataire_accepte then
    if coalesce(old.locataire_accepte, false) then
      raise exception 'L''acceptation de l''état des lieux est définitive.' using errcode = '42501';
    end if;
    if old.situation is distinct from 'finalise' then
      raise exception 'L''état des lieux doit être finalisé avant acceptation.' using errcode = '42501';
    end if;
  end if;

  if old.locataire_signature_url is not null
     and new.locataire_signature_url is distinct from old.locataire_signature_url then
    raise exception 'Signature déjà posée : non modifiable.' using errcode = '42501';
  end if;
  if old.bail_locataire_signed_at is not null
     and (new.bail_locataire_signature_url is distinct from old.bail_locataire_signature_url
          or new.bail_locataire_signed_at is distinct from old.bail_locataire_signed_at) then
    raise exception 'Bail déjà signé : signature non modifiable.' using errcode = '42501';
  end if;

  -- Horodatages imposés par le serveur (revue 10/11) : le client ne peut ni
  -- antidater/postdater ni effacer `date_finalisation` (qui pilote aussi la
  -- fenêtre d'additions §12) ni les dates de signature. Pas de `raise` pour ne
  -- pas casser la ré-acceptation (bail_requirements_dialog → locataireAccepter
  -- avec locataire_accepte déjà vrai).
  if new.locataire_accepte is distinct from old.locataire_accepte
     or (old.locataire_signature_url is null and new.locataire_signature_url is not null) then
    new.date_finalisation   := coalesce(old.date_finalisation, current_date);
    new.locataire_signed_at := now();
  else
    new.date_finalisation   := old.date_finalisation;
    new.locataire_signed_at := old.locataire_signed_at;
  end if;
  if old.bail_locataire_signature_url is null and new.bail_locataire_signature_url is not null then
    new.bail_locataire_signed_at := now();
  else
    new.bail_locataire_signed_at := old.bail_locataire_signed_at;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_etat_de_lieux_locataire_update() from public, anon, authenticated;

drop trigger if exists trg_guard_edl_locataire_update on public.etat_de_lieux;
create trigger trg_guard_edl_locataire_update
  before update on public.etat_de_lieux
  for each row execute function public.guard_etat_de_lieux_locataire_update();


-- -----------------------------------------------------------------------------
-- §3 (A2 — HAUTE) Storage `documents` : une partie peut écraser/supprimer les
--     fichiers de l'autre (dont la signature matérialisée)
-- -----------------------------------------------------------------------------
-- `etat_de_lieux/{id}/signatures/proprietaire-<ts>.png` est référencé dans
-- l'EDL (lisible par le locataire) ; `uploadDocument` fait un upsert → avec
-- UPDATE/DELETE sur simple `can_access_edl`, le locataire pouvait remplacer la
-- signature du bailleur (et inversement) ou effacer des photos/preuves.
-- Désormais : UPDATE/DELETE réservés au propriétaire de l'OBJET (owner_id,
-- rempli par Storage avec le `sub` du JWT à l'upload).

drop policy if exists documents_edl_update on storage.objects;
create policy documents_edl_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'documents'
    and (storage.foldername(name))[1] = 'etat_de_lieux'
    and public.can_access_edl(((storage.foldername(name))[2])::bigint)
    and owner_id = (select auth.uid())::text
  )
  with check (
    bucket_id = 'documents'
    and (storage.foldername(name))[1] = 'etat_de_lieux'
    and public.can_access_edl(((storage.foldername(name))[2])::bigint)
    and owner_id = (select auth.uid())::text
  );

drop policy if exists documents_edl_delete on storage.objects;
create policy documents_edl_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'documents'
    and (storage.foldername(name))[1] = 'etat_de_lieux'
    and public.can_access_edl(((storage.foldername(name))[2])::bigint)
    and owner_id = (select auth.uid())::text
  );

-- Bucket privé sans limite de taille ni de type : tout fichier (HTML, SVG
-- actif, exécutable…) pouvait y être déposé. L'app n'y envoie que des images
-- (StorageService._mimeType / uploadDocument 'image/png').
update storage.buckets
   set file_size_limit    = 20971520,  -- 20 Mo, comme `photos`
       allowed_mime_types = array['image/jpeg', 'image/jpg', 'image/png', 'image/gif', 'image/webp']
 where id = 'documents';


-- -----------------------------------------------------------------------------
-- §4 (A3 — HAUTE) Messages : destinataire libre
-- -----------------------------------------------------------------------------
-- `participant_insert_messages` ne liait pas `recipient_id` à la contrepartie
-- de la demande : quiconque avait UNE demande pouvait écrire à n'importe quel
-- UUID (visible par lui via participant_select_messages).
-- (NB : CLAUDE.md mentionne `demande_est_acceptee` dans ce INSERT ; la prod ne
-- le vérifie pas — c'est cohérent avec la refonte 2026-08 « fil ouvert d'emblée ».)

create or replace function public.demande_counterpart_id(p_demande_id bigint)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select case
           when d.locataire_id = auth.uid() then i.owner_id
           when i.owner_id     = auth.uid() then d.locataire_id
         end
    from public."Demandes_Contact" d
    left join public."Immeubles" i on i.id = d.immeuble_id
   where d.id = p_demande_id
     and auth.uid() is not null;
$$;

revoke all on function public.demande_counterpart_id(bigint) from public, anon;
grant execute on function public.demande_counterpart_id(bigint) to authenticated;

drop policy if exists participant_insert_messages on public."Messages";
create policy participant_insert_messages on public."Messages"
  for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and recipient_id = public.demande_counterpart_id(demande_id)
  );


-- -----------------------------------------------------------------------------
-- §5 (A4 — HAUTE, B5) search_locataires / email_exists / phone_exists
-- -----------------------------------------------------------------------------
-- search_locataires : tout propriétaire, même INACTIF (inscription gratuite en
-- attente), récupérait nom + e-mail + téléphone de TOUS les locataires
-- (requête vide, ou 'a', 'b'… par lots de 20). `%`/`_` non échappés.
--
-- Nouvelle règle (privacy by design) :
--   • appelant ACTIF obligatoire ;
--   • super_admin : recherche libre (≥ 1 caractère) ;
--   • sinon : par NOM/e-mail partiel (≥ 3 caractères, ou vide) parmi les
--     locataires DÉJÀ LIÉS à l'appelant (invités par lui, EDL/preneur chez lui,
--     demande de contact sur un de ses immeubles, même entreprise) ;
--     les autres ne sont trouvables que par leur E-MAIL EXACT (on connaît déjà
--     l'adresse → aucune fuite).
-- ⚠️ Impact UX : un locataire inscrit seul, jamais en contact, n'est plus
-- trouvable par son nom — il faut saisir son e-mail complet (le formulaire
-- « Enregistrer un nouveau locataire » reste disponible).

create or replace function public.search_locataires(search_query text default ''::text)
returns table(id uuid, full_name text, email text, phone text, created_at timestamp with time zone)
language sql
stable
security definer
set search_path = public
as $$
  with caller as (
    select uc.id, uc.entreprise_id, utr.code
      from public."Users_Client" uc
      join public."User_Types_Reference" utr on utr.id = uc.type_user_id
     where uc.id = auth.uid()
       and uc.active
       and utr.code in ('proprietaire', 'admin_groupe', 'super_admin')
  ),
  q as (
    select btrim(coalesce(search_query, '')) as s
  ),
  pat as (
    select s,
           '%' || replace(replace(replace(s, '\', '\\'), '%', '\%'), '_', '\_') || '%' as p
      from q
  )
  select uc.id, uc.full_name, uc.email, uc.phone, uc.created_at
    from public."Users_Client" uc
    join public."User_Types_Reference" utr on utr.id = uc.type_user_id
   cross join caller c
   cross join pat
   where utr.code = 'locataire'
     and (
       -- 1) e-mail exact : aucune fuite, l'appelant connaît déjà l'adresse
       (pat.s <> '' and lower(uc.email) = lower(pat.s))
       -- 2) super admin : recherche libre
       or (c.code = 'super_admin' and pat.s <> ''
           and (uc.full_name ilike pat.p or uc.email ilike pat.p))
       -- 3) locataires déjà liés à l'appelant
       or (
         (pat.s = '' or (length(pat.s) >= 3
                         and (uc.full_name ilike pat.p or uc.email ilike pat.p)))
         and (
           uc.invited_by_proprietaire_id = c.id
           or (c.entreprise_id is not null and uc.entreprise_id = c.entreprise_id)
           or exists (select 1 from public.etat_de_lieux e
                       where e.locataire_id = uc.id
                         and (e.proprietaire_id = c.id
                              or (c.entreprise_id is not null and e.entreprise_id = c.entreprise_id)))
           or exists (select 1 from public.etat_de_lieux_preneurs pr
                        join public.etat_de_lieux e on e.id = pr.etat_de_lieux_id
                       where pr.locataire_id = uc.id
                         and (e.proprietaire_id = c.id
                              or (c.entreprise_id is not null and e.entreprise_id = c.entreprise_id)))
           or exists (select 1 from public."Demandes_Contact" d
                        join public."Immeubles" i on i.id = d.immeuble_id
                       where d.locataire_id = uc.id
                         and (i.owner_id = c.id
                              or (c.entreprise_id is not null and i.entreprise_id = c.entreprise_id)))
         )
       )
     )
   order by uc.full_name asc nulls last
   limit 20;
$$;

revoke all on function public.search_locataires(text) from public, anon;
grant execute on function public.search_locataires(text) to authenticated;

create or replace function public.email_exists(p_email text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null
     or public.current_user_role() not in ('proprietaire', 'admin_groupe', 'super_admin')
     or not exists (select 1 from public."Users_Client" where id = auth.uid() and active) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;
  return exists (
    select 1 from public."Users_Client"
     where lower(email) = lower(btrim(p_email))
  );
end;
$$;

create or replace function public.phone_exists(p_phone text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_norm text := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
begin
  if auth.uid() is null
     or public.current_user_role() not in ('proprietaire', 'admin_groupe', 'super_admin')
     or not exists (select 1 from public."Users_Client" where id = auth.uid() and active) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;
  if v_norm = '' then return false; end if;
  -- « Déjà pris » = déjà pris par un LOCATAIRE ACTIF (le seul cas qui bloque).
  return exists (
    select 1
      from public."Users_Client" u
      join public."User_Types_Reference" t on t.id = u.type_user_id
     where u.active
       and t.code = 'locataire'
       and u.phone is not null
       and regexp_replace(u.phone, '[^0-9+]', '', 'g') = v_norm
  );
end;
$$;

revoke all on function public.email_exists(text) from public, anon;
revoke all on function public.phone_exists(text) from public, anon;
grant execute on function public.email_exists(text) to authenticated;
grant execute on function public.phone_exists(text) to authenticated;


-- -----------------------------------------------------------------------------
-- §6 (A5 — HAUTE) Demandes_Contact : identité de la demande modifiable
-- -----------------------------------------------------------------------------
-- `proprietaire_update_demande` ne bloque que le changement d'immeuble hors de
-- son patrimoine : le propriétaire pouvait remplacer `locataire_id` par
-- n'importe quel UUID et obtenir son profil (demande_counterpart_profiles,
-- défaut « tout visible » pour un locataire) + lui écrire.
-- À l'INSERT : chambre cohérente avec l'immeuble, immeuble actif.

create or replace function public.guard_demandes_contact()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if not exists (select 1 from public."Immeubles" i
                    where i.id = new.immeuble_id and coalesce(i.is_active, true)) then
      raise exception 'Immeuble introuvable ou inactif.' using errcode = '42501';
    end if;
    if new.chambre_id is not null and not exists (
         select 1 from public."Chambres" c
          where c.id = new.chambre_id and c.immeuble_id = new.immeuble_id) then
      raise exception 'Chambre incohérente avec l''immeuble.' using errcode = '42501';
    end if;
    return new;
  end if;

  if new.locataire_id is distinct from old.locataire_id
     or new.immeuble_id is distinct from old.immeuble_id
     or new.chambre_id  is distinct from old.chambre_id
     or new.created_at  is distinct from old.created_at then
    raise exception 'Les parties d''une demande de contact ne sont pas modifiables.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_demandes_contact() from public, anon, authenticated;

drop trigger if exists trg_guard_demandes_contact on public."Demandes_Contact";
create trigger trg_guard_demandes_contact
  before insert or update on public."Demandes_Contact"
  for each row execute function public.guard_demandes_contact();


-- -----------------------------------------------------------------------------
-- §7 (M2 — MOYENNE) entreprise_id choisi par le client à l'INSERT/UPDATE
-- -----------------------------------------------------------------------------
-- Les triggers ne remplissaient entreprise_id que s'il était NULL, et les
-- WITH CHECK ne testent que owner_id/proprietaire_id → un propriétaire pouvait
-- injecter immeubles/factures/fournisseurs/visites/EDL dans l'espace d'une
-- autre entreprise (ou changer l'entreprise d'une ligne existante).
-- Désormais, pour un appel utilisateur (hors super admin), entreprise_id est
-- TOUJOURS dérivé du propriétaire à l'INSERT et figé à l'UPDATE.

create or replace function public.set_entreprise_from_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or public.is_super_admin() then
    if tg_op = 'INSERT' and new.entreprise_id is null and new.owner_id is not null then
      select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.owner_id;
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.owner_id;
  elsif new.entreprise_id is distinct from old.entreprise_id then
    new.entreprise_id := old.entreprise_id;
  end if;
  return new;
end;
$$;

create or replace function public.set_immeuble_entreprise()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or public.is_super_admin() then
    if tg_op = 'INSERT' and new.entreprise_id is null and new.owner_id is not null then
      select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.owner_id;
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.owner_id;
  elsif new.entreprise_id is distinct from old.entreprise_id then
    new.entreprise_id := old.entreprise_id;
  end if;
  return new;
end;
$$;

create or replace function public.set_edl_entreprise()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or public.is_super_admin() then
    if tg_op = 'INSERT' and new.entreprise_id is null and new.proprietaire_id is not null then
      select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.proprietaire_id;
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    select entreprise_id into new.entreprise_id from public."Users_Client" where id = new.proprietaire_id;
  elsif new.entreprise_id is distinct from old.entreprise_id then
    new.entreprise_id := old.entreprise_id;
  end if;
  return new;
end;
$$;

revoke all on function public.set_entreprise_from_owner() from public, anon, authenticated;
revoke all on function public.set_immeuble_entreprise()   from public, anon, authenticated;
revoke all on function public.set_edl_entreprise()        from public, anon, authenticated;

-- Les triggers existants sont BEFORE INSERT uniquement → on les étend à
-- UPDATE OF entreprise_id.
drop trigger if exists trg_set_entreprise_visites on public."Visites";
create trigger trg_set_entreprise_visites
  before insert or update of entreprise_id on public."Visites"
  for each row execute function public.set_entreprise_from_owner();

drop trigger if exists trg_set_entreprise_factures on public."Factures";
create trigger trg_set_entreprise_factures
  before insert or update of entreprise_id on public."Factures"
  for each row execute function public.set_entreprise_from_owner();

drop trigger if exists trg_set_entreprise_fournisseurs on public."Fournisseurs";
create trigger trg_set_entreprise_fournisseurs
  before insert or update of entreprise_id on public."Fournisseurs"
  for each row execute function public.set_entreprise_from_owner();

drop trigger if exists trg_set_immeuble_entreprise on public."Immeubles";
create trigger trg_set_immeuble_entreprise
  before insert or update of entreprise_id on public."Immeubles"
  for each row execute function public.set_immeuble_entreprise();

drop trigger if exists trg_set_edl_entreprise on public.etat_de_lieux;
create trigger trg_set_edl_entreprise
  before insert or update of entreprise_id on public.etat_de_lieux
  for each row execute function public.set_edl_entreprise();


-- -----------------------------------------------------------------------------
-- §8 (M3 — MOYENNE) notify_edl_* : type/titre/corps libres (phishing in-app)
-- -----------------------------------------------------------------------------
-- Le corps est rendu en Markdown (liens). Côté app, NotificationCard n'ouvre
-- plus que http(s)/mailto (corrigé). Ici : liste blanche des types réellement
-- émis par l'app (grep), longueurs bornées, et notify_edl_locataire réservé au
-- côté BAILLEUR (un locataire n'a pas à notifier ses colocataires).

create or replace function public.notify_edl_proprietaire(p_edl_id bigint, p_type text, p_title text, p_body text default null::text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
begin
  if not public.can_access_edl(p_edl_id) then
    raise exception 'not allowed';
  end if;
  if p_type not in ('edl_accepte', 'edl_addition', 'bail_garant_requis') then
    raise exception 'type de notification non autorisé';
  end if;
  if length(coalesce(p_title, '')) > 200 or length(coalesce(p_body, '')) > 2000 then
    raise exception 'notification trop longue';
  end if;
  select proprietaire_id into v_owner from public.etat_de_lieux where id = p_edl_id;
  if v_owner is null then
    raise exception 'edl not found';
  end if;
  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id)
  values (v_owner, v_owner, p_type, p_title, p_body, p_edl_id, (select auth.uid()));
end;
$$;

create or replace function public.notify_edl_locataire(p_edl_id integer, p_type text, p_title text, p_body text default null::text)
returns void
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
  if p_type not in ('edl_a_signer', 'bail_remplissage', 'bail_garant_requis', 'vetuste_a_recevoir') then
    raise exception 'type de notification non autorisé';
  end if;
  if length(coalesce(p_title, '')) > 200 or length(coalesce(p_body, '')) > 2000 then
    raise exception 'notification trop longue';
  end if;

  select id, proprietaire_id, locataire_id, partie, entreprise_id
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

  if v_edl.partie = 'commune' then
    for v_uid in
      select distinct locataire_id
        from public."etat_de_lieux_preneurs"
       where etat_de_lieux_id = p_edl_id and locataire_id is not null
    loop
      insert into public."Notifications"
        (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
      values
        (v_edl.proprietaire_id, v_uid, p_type, p_title, p_body, p_edl_id, v_uid, false);
    end loop;
  elsif v_edl.locataire_id is not null then
    insert into public."Notifications"
      (proprietaire_id, recipient_id, type, title, body, etat_de_lieux_id, locataire_id, is_read)
    values
      (v_edl.proprietaire_id, v_edl.locataire_id, p_type, p_title, p_body, p_edl_id, v_edl.locataire_id, false);
  end if;
end;
$$;

revoke all on function public.notify_edl_proprietaire(bigint, text, text, text) from public, anon;
revoke all on function public.notify_edl_locataire(integer, text, text, text) from public, anon;
grant execute on function public.notify_edl_proprietaire(bigint, text, text, text) to authenticated;
grant execute on function public.notify_edl_locataire(integer, text, text, text) to authenticated;


-- -----------------------------------------------------------------------------
-- §9 (B1 — BASSE) SECURITY DEFINER exécutables par anon (advisor 0028)
-- -----------------------------------------------------------------------------
-- Prédicats de RLS : ils restent exécutables par `authenticated` (évalués dans
-- les policies). Pour `anon`, seules les policies publiques en ont besoin —
-- aucune des policies `anon` (Chambres/Immeubles/références : `true`) ne les
-- appelle. `has_permission(uuid, key)` / `user_effective_permission_ids(uuid)`
-- étaient en plus un oracle sur les permissions de n'importe quel UUID.
-- Fonctions-trigger : jamais à exposer via /rpc.
-- ⚠️ Tester l'accueil anonyme (liste/fiche/carte) après application.
-- `chambre_disponibilite` / `chambre_equipements_annonce` restent PUBLIQUES.

revoke execute on function public.can_access_edl(bigint)               from public, anon;
revoke execute on function public.can_manage_immeuble(bigint)          from public, anon;
revoke execute on function public.can_write_edl(bigint)                from public, anon;
revoke execute on function public.current_user_entreprise_id()        from public, anon;
revoke execute on function public.current_user_has_permission(text)   from public, anon;
revoke execute on function public.current_user_role()                 from public, anon;
revoke execute on function public.edl_additions_open(integer)         from public, anon;
revoke execute on function public.edl_is_finalise(integer)            from public, anon;
revoke execute on function public.has_permission(uuid, text)          from public, anon;
revoke execute on function public.is_edl_preneur(bigint)              from public, anon;
revoke execute on function public.is_platform_admin()                 from public, anon;
revoke execute on function public.is_super_admin()                    from public, anon;
revoke execute on function public.user_effective_permission_ids(uuid) from public, anon;
grant  execute on function public.can_access_edl(bigint)               to authenticated;
grant  execute on function public.can_manage_immeuble(bigint)          to authenticated;
grant  execute on function public.can_write_edl(bigint)                to authenticated;
grant  execute on function public.current_user_entreprise_id()        to authenticated;
grant  execute on function public.current_user_has_permission(text)   to authenticated;
grant  execute on function public.current_user_role()                 to authenticated;
grant  execute on function public.edl_additions_open(integer)         to authenticated;
grant  execute on function public.edl_is_finalise(integer)            to authenticated;
grant  execute on function public.has_permission(uuid, text)          to authenticated;
grant  execute on function public.is_edl_preneur(bigint)              to authenticated;
grant  execute on function public.is_platform_admin()                 to authenticated;
grant  execute on function public.is_super_admin()                    to authenticated;
grant  execute on function public.user_effective_permission_ids(uuid) to authenticated;

-- Policies déclarées `TO public` qui appellent ces prédicats : sans cela, une
-- lecture anonyme de ces tables lèverait « permission denied for function »
-- au lieu de renvoyer 0 ligne (vérifié sur le local). Elles ne concernent que
-- des utilisateurs connectés.
alter policy locataire_read_vetuste_decompte on public.vetuste_decompte       to authenticated;
alter policy locataire_read_vetuste_ligne    on public.vetuste_decompte_ligne to authenticated;
alter policy edl_garants_select              on public.etat_de_lieux_garants  to authenticated;
alter policy edl_garants_write               on public.etat_de_lieux_garants  to authenticated;

-- Fonctions-trigger : personne ne doit pouvoir les appeler en RPC (l'exécution
-- par trigger ne dépend pas du privilège EXECUTE de l'appelant).
revoke execute on function public.guard_roles_privilegies()                  from public, anon, authenticated;
revoke execute on function public.notify_super_admins_nouveau_proprietaire() from public, anon, authenticated;
revoke execute on function public.protect_super_admin_from_deletion()        from public, anon, authenticated;
revoke execute on function public.touch_platform_settings()                  from public, anon, authenticated;
revoke execute on function public.touch_user_payment_methods()               from public, anon, authenticated;


-- -----------------------------------------------------------------------------
-- §10 (B2 — BASSE) search_path mutable (advisor 0011)
-- -----------------------------------------------------------------------------
alter function public.touch_user_payment_methods() set search_path = public;
alter function public.touch_platform_settings()    set search_path = public;


-- -----------------------------------------------------------------------------
-- §11 (B3 — BASSE) Privilèges par défaut trop larges sur les tables
-- -----------------------------------------------------------------------------
-- TRUNCATE n'est PAS soumis à la RLS. PostgREST ne l'expose pas, mais c'est
-- une défense en profondeur (aucun usage applicatif de TRUNCATE/TRIGGER/
-- REFERENCES par anon/authenticated).
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;


-- -----------------------------------------------------------------------------
-- §12 (B4 — BASSE) Fenêtre « additions » : RLS ≠ UI
-- -----------------------------------------------------------------------------
-- La RLS utilisait 1 mois fixe alors que l'UI applique `avenant_window_days`
-- (choisi par EDL, défaut 30, 0 = pas de fenêtre).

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
       and (e.date_finalisation is null
            or now() < (e.date_finalisation::timestamptz
                        + make_interval(days => coalesce(e.avenant_window_days, 30))))
  );
$$;


-- -----------------------------------------------------------------------------
-- §13 (MOYENNE) Recettes / décomptes de vétusté adressés à un locataire
--      arbitraire
-- -----------------------------------------------------------------------------
-- `owner_all_recettes` / `owner_all_vetuste_decompte` ne testent que
-- owner_id = uid : un propriétaire pouvait créer des « à payer » visibles dans
-- l'espace Finances de n'importe quel locataire (via locataire_id ou un
-- etat_de_lieux_id étranger). On exige un lien contractuel réel.

create or replace function public.guard_owner_locataire_link()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ent bigint;
begin
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;
  select entreprise_id into v_ent from public."Users_Client" where id = new.owner_id;

  if new.etat_de_lieux_id is not null and not exists (
       select 1 from public.etat_de_lieux e
        where e.id = new.etat_de_lieux_id
          and (e.proprietaire_id = new.owner_id
               or (v_ent is not null and e.entreprise_id = v_ent))) then
    raise exception 'État des lieux étranger.' using errcode = '42501';
  end if;

  if new.locataire_id is not null and not exists (
       select 1 from public.etat_de_lieux e
        where (e.proprietaire_id = new.owner_id
               or (v_ent is not null and e.entreprise_id = v_ent))
          and (e.locataire_id = new.locataire_id
               or exists (select 1 from public.etat_de_lieux_preneurs pr
                           where pr.etat_de_lieux_id = e.id
                             and pr.locataire_id = new.locataire_id))) then
    raise exception 'Locataire sans contrat avec ce propriétaire.' using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_owner_locataire_link() from public, anon, authenticated;

drop trigger if exists trg_guard_recettes_locataire on public."Recettes";
create trigger trg_guard_recettes_locataire
  before insert or update of locataire_id, etat_de_lieux_id, owner_id on public."Recettes"
  for each row execute function public.guard_owner_locataire_link();

drop trigger if exists trg_guard_vetuste_decompte_locataire on public.vetuste_decompte;
create trigger trg_guard_vetuste_decompte_locataire
  before insert or update of locataire_id, etat_de_lieux_id, owner_id on public.vetuste_decompte
  for each row execute function public.guard_owner_locataire_link();

-- (transaction gérée par l'outil de migration)

-- =============================================================================
-- Tests à exécuter sur le LOCAL après application (voir aussi le .md) :
--   §1  locataire : PATCH Users_Client?id=eq.<soi> {entreprise_id|group_id|active|email} → 42501
--       locataire : PATCH {full_name, phone, theme_preference, profile_visibility} → OK
--       super admin : toggleActive / updateUserType / setUserGroup → OK
--       admin_groupe : createProprietaire (_assignToCompany) / setMemberActive → OK
--   §2  locataire : PATCH etat_de_lieux {situation:'en_cours'} → 42501 ;
--       locataireAccepter / setBailSignature / setCaution → OK
--   §3  locataire : upload upsert sur …/signatures/proprietaire-*.png → refusé
--   §4  INSERT Messages avec recipient_id ≠ contrepartie → refusé
--   §5  propriétaire inactif → search_locataires = erreur/vide ; 'a' → []
--   §6  propriétaire : PATCH Demandes_Contact {locataire_id} → 42501
--   §7  INSERT Immeubles {entreprise_id: <autre>} → entreprise_id réécrit
--   §9  accueil anonyme : liste, fiche, carte, disponibilité → OK
-- =============================================================================
