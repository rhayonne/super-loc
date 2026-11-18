-- =============================================================================
-- Users_Client : adresse postale (domicile) — ticket W2-2 (Leantime #81)
-- =============================================================================
-- Le bail doit identifier les parties, adresse comprise (loi du 6 juillet 1989,
-- contrat-type). Jusqu'ici `Users_Client` n'avait aucun champ adresse : le PDF
-- du bail n'imprimait ni le domicile du bailleur ni celui du locataire.
--
-- Trois colonnes nullables (même découpage que `Immeubles` : le libellé BAN
-- complet va dans `adresse`, `code_postal`/`ville` en sont extraits).
--
-- ── Accès (aucune policy ni trigger à modifier — vérifié) ─────────────────────
-- LECTURE (policies SELECT existantes, la colonne en hérite) :
--   • soi-même                         users_client_select
--   • super admin                      users_client_select / is_super_admin()
--   • bailleur lié (contrat EDL ou invitation)
--                                      proprietaire_can_read_linked_locataires
--   • locataire → SON bailleur (EDL)   locataire_can_read_linked_proprietaires
--     (nécessaire : le locataire doit voir l'adresse du bailleur sur le bail)
--   • admin_groupe (son entreprise) / admin_systeme  (policies dédiées)
--   Un locataire ne lit PAS l'adresse d'un autre locataire (aucune policy ne
--   lui ouvre une autre ligne), même colocataire du même bail.
-- ÉCRITURE : users_client_update (id = auth.uid()) ; le trigger
--   `guard_users_client_columns` n'interdit que les colonnes privilégiées
--   (active, group_id, entreprise_id, email, invitation_*…) → l'adresse reste
--   modifiable par son titulaire, et par lui seul (+ super admin / admins
--   d'entreprise déjà habilités sur la ligne).
-- NON EXPOSÉE : ni `demande_counterpart_profiles` (colonnes explicites), ni
--   `search_locataires`, ni `list_invited_locataires`, ni `profile_visibility`
--   — une adresse n'a rien à faire dans la messagerie.
--
-- Idempotent. Aucune donnée existante touchée (colonnes NULL).
-- =============================================================================

alter table public."Users_Client"
  add column if not exists adresse     text,
  add column if not exists code_postal text,
  add column if not exists ville       text;

-- Garde-fou léger : bornes de longueur (une adresse BAN complète tient en
-- ~120 caractères) ; on ne valide pas le format (adresses étrangères permises).
alter table public."Users_Client"
  drop constraint if exists users_client_adresse_longueur;
alter table public."Users_Client"
  add constraint users_client_adresse_longueur check (
    (adresse     is null or char_length(adresse)     <= 300) and
    (code_postal is null or char_length(code_postal) <= 20)  and
    (ville       is null or char_length(ville)       <= 120)
  );

comment on column public."Users_Client".adresse is
  'Adresse postale (domicile) de la personne — imprimée dans le bail. Libellé complet (BAN). Jamais exposée par les RPC de messagerie.';
comment on column public."Users_Client".code_postal is 'Code postal du domicile (extrait de l''adresse).';
comment on column public."Users_Client".ville       is 'Ville du domicile (extraite de l''adresse).';


-- =============================================================================
-- RPC bail_parties_adresses : les adresses des PARTIES d'un bail
-- =============================================================================
-- Pourquoi une RPC et pas une lecture directe de Users_Client : les policies
-- de lecture croisée passent par `etat_de_lieux.locataire_id`. Or sur l'EDL
-- commune d'un bail LOCATION, `locataire_id` est NULL (les preneurs vivent dans
-- `etat_de_lieux_preneurs`) :
--   • un preneur ne peut pas lire la ligne de son bailleur ;
--   • le bailleur ne lit un preneur que s'il l'a invité lui-même.
-- Le PDF du bail afficherait alors « adresse non renseignée » alors qu'elle
-- l'est — un RLS qui masque n'est pas une adresse vide.
--
-- Garde : appelant authentifié ET can_access_edl(p_edl_id).
-- Renvoie UNE ligne par partie du contrat (même vide : sa présence prouve que
-- l'adresse était lisible) :
--   • le bailleur (proprietaire_id) ;
--   • le locataire de l'EDL (locataire_id : privatif d'un bail individuel) ;
--   • les preneurs de l'EDL — SEULEMENT pour un bail `location` (un seul contrat
--     pour tous : ils se signent mutuellement, leurs adresses font partie du
--     document). Pour un bail `individuel`, jamais les colocataires entre eux.
-- Aucune autre colonne que l'adresse : nom/e-mail/téléphone restent régis par
-- les policies habituelles.
create or replace function public.bail_parties_adresses(p_edl_id bigint)
returns table (user_id uuid, adresse text, code_postal text, ville text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.can_access_edl(p_edl_id) then
    return;
  end if;

  return query
  select u.id, u.adresse, u.code_postal, u.ville
    from public."Users_Client" u
   where u.id in (
     select e.proprietaire_id from public.etat_de_lieux e where e.id = p_edl_id
     union
     select e.locataire_id from public.etat_de_lieux e
      where e.id = p_edl_id and e.locataire_id is not null
     union
     select pr.locataire_id
       from public.etat_de_lieux e
       join public.etat_de_lieux_preneurs pr on pr.etat_de_lieux_id = e.id
      where e.id = p_edl_id and e.type_bail = 'location'
        and pr.locataire_id is not null
   );
end;
$$;

revoke all on function public.bail_parties_adresses(bigint) from public, anon;
grant execute on function public.bail_parties_adresses(bigint) to authenticated;
