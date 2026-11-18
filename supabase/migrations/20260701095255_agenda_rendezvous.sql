-- Agenda / Rendez-vous — refonte Visites + plages d'ouverture.

-- 1. Visites : nouvelles colonnes
alter table public."Visites"
  add column if not exists heure_debut  timestamptz,
  add column if not exists heure_fin    timestamptz,
  add column if not exists invite_email text,
  add column if not exists invite_nom   text,
  add column if not exists locataire_id uuid references public."Users_Client"(id) on delete set null,
  add column if not exists immeuble_id  bigint references public."Immeubles"(id) on delete set null,
  add column if not exists notes        text,
  add column if not exists notified_at  timestamptz;

alter table public."Visites"
  alter column date_visite drop not null;

create index if not exists visites_owner_debut_idx
  on public."Visites" (owner_id, heure_debut);

update public."Visites"
   set heure_debut = (date_visite::timestamp + interval '9 hour'),
       heure_fin   = (date_visite::timestamp + interval '10 hour')
 where heure_debut is null
   and date_visite is not null;

-- 2. Plages d'ouverture
create table if not exists public."Plages_Ouverture" (
  id           bigint generated always as identity primary key,
  owner_id     uuid not null references public."Users_Client"(id) on delete cascade,
  jour_semaine smallint not null check (jour_semaine between 1 and 7),
  heure_debut  time not null,
  heure_fin    time not null,
  type         text not null default 'ouverture' check (type in ('ouverture', 'pause')),
  created_at   timestamptz not null default now(),
  check (heure_fin > heure_debut)
);

create index if not exists plages_owner_jour_idx
  on public."Plages_Ouverture" (owner_id, jour_semaine);

alter table public."Plages_Ouverture" enable row level security;

drop policy if exists plages_select_own on public."Plages_Ouverture";
create policy plages_select_own on public."Plages_Ouverture"
  for select using (owner_id = auth.uid());

drop policy if exists plages_insert_own on public."Plages_Ouverture";
create policy plages_insert_own on public."Plages_Ouverture"
  for insert with check (owner_id = auth.uid());

drop policy if exists plages_update_own on public."Plages_Ouverture";
create policy plages_update_own on public."Plages_Ouverture"
  for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());

drop policy if exists plages_delete_own on public."Plages_Ouverture";
create policy plages_delete_own on public."Plages_Ouverture"
  for delete using (owner_id = auth.uid());
