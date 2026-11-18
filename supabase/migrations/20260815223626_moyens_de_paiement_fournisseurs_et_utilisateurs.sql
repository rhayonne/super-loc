-- =============================================================================
-- 1) Fournisseurs : colonnes Wero / PayPal manquantes
-- -----------------------------------------------------------------------------
-- `FournisseurModel.toInsert()` envoyait déjà `wero_actif` / `paypal_actif` de
-- façon inconditionnelle alors que les colonnes n'existaient pas : toute
-- création ou modification de fournisseur échouait (PostgREST PGRST204).
-- =============================================================================
alter table public."Fournisseurs"
  add column if not exists telephone_wero text,
  add column if not exists wero_actif     boolean not null default false,
  add column if not exists email_paypal   text,
  add column if not exists paypal_actif   boolean not null default false;

-- =============================================================================
-- 2) Moyens de paiement de l'utilisateur — TABLE DÉDIÉE (pas des colonnes sur
--    `Users_Client`)
-- -----------------------------------------------------------------------------
-- Raison : les politiques SELECT de `Users_Client` ouvrent la LIGNE ENTIÈRE à
-- des tiers — `proprietaire_can_read_linked_locataires` (contrat OU simple
-- `invited_by_proprietaire_id`), `locataire_can_read_linked_proprietaires`,
-- `users_client_admin_groupe_select`, `is_super_admin()`. Une colonne IBAN
-- ajoutée là serait donc lisible par le bailleur (et par qui a un jour invité
-- la personne). Une table à part garde la règle simple et non contournable :
-- **seul le titulaire lit et écrit ses coordonnées**.
-- =============================================================================
create table if not exists public."User_Payment_Methods" (
  user_id          uuid primary key
                     references auth.users(id) on delete cascade,
  titulaire_compte text,
  iban             text,
  bic              text,
  telephone_wero   text,
  wero_actif       boolean not null default false,
  email_paypal     text,
  paypal_actif     boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

alter table public."User_Payment_Methods" enable row level security;

-- Une seule règle, pour toutes les commandes : c'est à moi, personne d'autre.
-- Volontairement **sans** exception super admin : des coordonnées bancaires
-- n'ont pas à être lisibles par l'exploitant de la plateforme.
drop policy if exists user_payment_methods_owner
  on public."User_Payment_Methods";
create policy user_payment_methods_owner
  on public."User_Payment_Methods"
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create or replace function public.touch_user_payment_methods()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_touch_user_payment_methods
  on public."User_Payment_Methods";
create trigger trg_touch_user_payment_methods
  before update on public."User_Payment_Methods"
  for each row execute function public.touch_user_payment_methods();
