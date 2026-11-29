-- =============================================================================
-- 1) Réglages de la plateforme (adresses e-mail d'administration)
-- -----------------------------------------------------------------------------
-- Table à **ligne unique** (`id boolean primary key default true check (id)`) :
-- il n'existe qu'une plateforme, et cette contrainte rend une deuxième ligne
-- impossible — plus fiable qu'une convention « prenez la ligne 1 ».
-- =============================================================================
create table if not exists public."Platform_Settings" (
  id                      boolean primary key default true check (id),
  email_nouveaux_comptes  text,
  email_support           text,
  updated_at              timestamptz not null default now(),
  updated_by              uuid references auth.users(id) on delete set null
);

insert into public."Platform_Settings" (id) values (true)
on conflict (id) do nothing;

alter table public."Platform_Settings" enable row level security;

-- Lecture : tout utilisateur connecté (l'adresse de support est faite pour
-- être affichée). Écriture : super admin **uniquement** — ce sont les adresses
-- qui pilotent l'activation des comptes payants.
drop policy if exists platform_settings_select on public."Platform_Settings";
create policy platform_settings_select on public."Platform_Settings"
  for select to authenticated using (true);

drop policy if exists platform_settings_write on public."Platform_Settings";
create policy platform_settings_write on public."Platform_Settings"
  for all to authenticated
  using (public.is_super_admin())
  with check (public.is_super_admin());

create or replace function public.touch_platform_settings()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end; $$;

drop trigger if exists trg_touch_platform_settings on public."Platform_Settings";
create trigger trg_touch_platform_settings
  before update on public."Platform_Settings"
  for each row execute function public.touch_platform_settings();

-- =============================================================================
-- 2) Nouveau rôle « Admin Système » (équipe HabitaFrance)
-- -----------------------------------------------------------------------------
-- C'est un **type d'utilisateur** et pas seulement un groupe : les interdits
-- demandés (ne pas supprimer le super admin, ne supprimer aucun compte, ne pas
-- créer d'autre admin système) doivent tenir au niveau de la base. Un simple
-- groupe laisserait `type_user_id = super_admin`, donc `is_super_admin()` vrai,
-- donc toutes les policies ouvertes : la protection n'existerait qu'à l'écran.
-- =============================================================================
insert into public."User_Types_Reference" (code, label)
values ('admin_systeme', 'Admin Système')
on conflict (code) do update set label = excluded.label;

insert into public."User_Groups" (code, name, description, type_user_id)
select 'admin_systeme', 'Admin Système',
       'Équipe HabitaFrance : support et administration de la plateforme. '
       'Ne peut ni supprimer un compte ni créer un autre admin système.',
       t.id
from public."User_Types_Reference" t where t.code = 'admin_systeme'
on conflict (code) do nothing;

-- Administrateur de plateforme = super admin OU admin système.
-- Sert aux droits de **consultation/gestion courante**. `is_super_admin()`
-- reste réservé aux gestes destructeurs et n'est PAS élargi.
create or replace function public.is_platform_admin()
returns boolean
language sql stable security definer
set search_path to 'public'
as $$
  select public.current_user_role() in ('super_admin', 'admin_systeme')
$$;

revoke execute on function public.is_platform_admin() from anon;

-- L'admin système doit voir les comptes pour faire du support.
drop policy if exists users_client_admin_systeme_select on public."Users_Client";
create policy users_client_admin_systeme_select on public."Users_Client"
  for select to authenticated
  using (public.current_user_role() = 'admin_systeme');

-- Il doit aussi pouvoir activer/désactiver un compte (c'est son métier), mais
-- pas en changer le type — voir le garde-fou ci-dessous.
drop policy if exists users_client_admin_systeme_update on public."Users_Client";
create policy users_client_admin_systeme_update on public."Users_Client"
  for update to authenticated
  using (public.current_user_role() = 'admin_systeme')
  with check (public.current_user_role() = 'admin_systeme');

-- =============================================================================
-- 3) Le super admin n'est supprimable par PERSONNE
-- -----------------------------------------------------------------------------
-- `Users_Client_id_fkey` est ON DELETE CASCADE depuis `auth.users` : un
-- `auth.admin.deleteUser` (service role, qui ignore la RLS) déclenche quand
-- même ce trigger de ligne. C'est donc le seul endroit d'où la règle ne peut
-- pas être contournée — ni par l'API, ni par une edge function.
-- =============================================================================
create or replace function public.protect_super_admin_from_deletion()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_code text;
begin
  select code into v_code
  from public."User_Types_Reference"
  where id = old.type_user_id;

  if v_code = 'super_admin' then
    raise exception
      'Le compte super admin ne peut pas être supprimé.'
      using errcode = '42501';
  end if;

  return old;
end;
$$;

drop trigger if exists trg_protect_super_admin_from_deletion
  on public."Users_Client";
create trigger trg_protect_super_admin_from_deletion
  before delete on public."Users_Client"
  for each row execute function public.protect_super_admin_from_deletion();

-- =============================================================================
-- 4) Seul le super admin attribue les rôles privilégiés
-- -----------------------------------------------------------------------------
-- Empêche un admin système de se promouvoir, de promouvoir quelqu'un d'autre,
-- ou de fabriquer un second admin système. Le trigger ne s'applique qu'aux
-- écritures faites avec une session utilisateur : les créations serveur
-- (trigger d'inscription, service role) ont `auth.uid()` nul et passent — mais
-- l'inscription publique ne peut de toute façon demander que
-- locataire/proprietaire.
-- =============================================================================
create or replace function public.guard_roles_privilegies()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_nouveau text;
  v_ancien  text;
  v_acteur  text;
begin
  if auth.uid() is null then return new; end if;

  select code into v_nouveau
  from public."User_Types_Reference" where id = new.type_user_id;

  if tg_op = 'UPDATE' then
    select code into v_ancien
    from public."User_Types_Reference" where id = old.type_user_id;
    if v_ancien is not distinct from v_nouveau then return new; end if;
  end if;

  if v_nouveau not in ('super_admin', 'admin_systeme')
     and coalesce(v_ancien, '') not in ('super_admin', 'admin_systeme') then
    return new;
  end if;

  v_acteur := public.current_user_role();
  if v_acteur is distinct from 'super_admin' then
    raise exception
      'Seul le super admin peut attribuer ou retirer un rôle d''administration.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_roles_privilegies on public."Users_Client";
create trigger trg_guard_roles_privilegies
  before insert or update of type_user_id on public."Users_Client"
  for each row execute function public.guard_roles_privilegies();
