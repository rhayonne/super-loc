
-- =============================================================================
-- 1. Users_Client
-- =============================================================================
create table public."Users_Client" (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text not null,
  full_name   text,
  type_client text not null check (type_client in ('locataire', 'proprietaire', 'super_admin')),
  created_at  timestamptz not null default now()
);

create index "Users_Client_type_client_idx"
  on public."Users_Client" (type_client);

-- =============================================================================
-- 2. Tabelas de referência
-- =============================================================================
create table public."Immeuble_Types_Reference" (
  id   bigint generated always as identity primary key,
  name text not null unique
);

create table public."Options_Reference" (
  id   bigint generated always as identity primary key,
  name text not null unique
);

-- =============================================================================
-- 3. Immeubles (N-1 com tipo)
-- =============================================================================
create table public."Immeubles" (
  id            bigint generated always as identity primary key,
  owner_id      uuid not null references public."Users_Client"(id) on delete cascade,
  type_id       bigint not null references public."Immeuble_Types_Reference"(id) on delete restrict,
  name          text not null,
  address       text,
  total_m2      numeric(8,2),
  description   text,
  common_photos text[] not null default '{}',
  created_at    timestamptz not null default now()
);

create index "Immeubles_owner_id_idx" on public."Immeubles" (owner_id);
create index "Immeubles_type_id_idx"  on public."Immeubles" (type_id);

-- =============================================================================
-- 4. Chambres
-- =============================================================================
create table public."Chambres" (
  id               bigint generated always as identity primary key,
  immeuble_id      bigint not null references public."Immeubles"(id) on delete cascade,
  room_name        text not null,
  m2               numeric(6,2),
  description      text,
  room_photos      text[] not null default '{}',
  selected_options bigint[] not null default '{}',
  created_at       timestamptz not null default now()
);

create index "Chambres_immeuble_id_idx" on public."Chambres" (immeuble_id);
create index "Chambres_selected_options_gin_idx"
  on public."Chambres" using gin (selected_options);

-- =============================================================================
-- 5. Helpers para RLS
-- =============================================================================
create or replace function public.current_user_role()
returns text
language sql stable security definer
set search_path = public
as $$
  select type_client from public."Users_Client" where id = (select auth.uid())
$$;

create or replace function public.is_super_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select type_client from public."Users_Client" where id = (select auth.uid())) = 'super_admin',
    false
  )
$$;

-- =============================================================================
-- 6. RLS
-- =============================================================================
alter table public."Users_Client"             enable row level security;
alter table public."Immeuble_Types_Reference" enable row level security;
alter table public."Options_Reference"        enable row level security;
alter table public."Immeubles"                enable row level security;
alter table public."Chambres"                 enable row level security;

-- Users_Client
create policy users_client_select on public."Users_Client"
  for select to authenticated
  using (id = (select auth.uid()) or public.is_super_admin());

create policy users_client_insert on public."Users_Client"
  for insert to authenticated
  with check (id = (select auth.uid()));

create policy users_client_update on public."Users_Client"
  for update to authenticated
  using  (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- Referências: leitura pública, escrita só super_admin
create policy types_select on public."Immeuble_Types_Reference"
  for select to anon, authenticated using (true);

create policy types_write on public."Immeuble_Types_Reference"
  for all to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());

create policy options_select on public."Options_Reference"
  for select to anon, authenticated using (true);

create policy options_write on public."Options_Reference"
  for all to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());

-- Immeubles: leitura pública, escrita pelo dono
create policy immeubles_select on public."Immeubles"
  for select to anon, authenticated using (true);

create policy immeubles_insert on public."Immeubles"
  for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and public.current_user_role() in ('proprietaire', 'super_admin')
  );

create policy immeubles_update on public."Immeubles"
  for update to authenticated
  using  (owner_id = (select auth.uid()) or public.is_super_admin())
  with check (owner_id = (select auth.uid()) or public.is_super_admin());

create policy immeubles_delete on public."Immeubles"
  for delete to authenticated
  using (owner_id = (select auth.uid()) or public.is_super_admin());

-- Chambres: leitura pública, escrita pelo dono do imóvel pai
create policy chambres_select on public."Chambres"
  for select to anon, authenticated using (true);

create policy chambres_insert on public."Chambres"
  for insert to authenticated
  with check (
    exists (
      select 1 from public."Immeubles" i
      where i.id = immeuble_id
        and (i.owner_id = (select auth.uid()) or public.is_super_admin())
    )
  );

create policy chambres_update on public."Chambres"
  for update to authenticated
  using (
    exists (
      select 1 from public."Immeubles" i
      where i.id = immeuble_id
        and (i.owner_id = (select auth.uid()) or public.is_super_admin())
    )
  )
  with check (
    exists (
      select 1 from public."Immeubles" i
      where i.id = immeuble_id
        and (i.owner_id = (select auth.uid()) or public.is_super_admin())
    )
  );

create policy chambres_delete on public."Chambres"
  for delete to authenticated
  using (
    exists (
      select 1 from public."Immeubles" i
      where i.id = immeuble_id
        and (i.owner_id = (select auth.uid()) or public.is_super_admin())
    )
  );

-- =============================================================================
-- 7. Trigger: cria Users_Client automaticamente ao registrar
-- =============================================================================
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  insert into public."Users_Client" (id, email, full_name, type_client)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'full_name',
    coalesce(new.raw_user_meta_data ->> 'type_client', 'locataire')
  )
  on conflict (id) do update set
    email     = excluded.email,
    full_name = coalesce(excluded.full_name, "Users_Client".full_name);
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_auth_user();

-- =============================================================================
-- 8. Seeds
-- =============================================================================
insert into public."Immeuble_Types_Reference" (name) values
  ('Appartement'), ('Maison'), ('Studio'), ('Loft'), ('Duplex')
on conflict (name) do nothing;

insert into public."Options_Reference" (name) values
  ('Lit simple'), ('Lit double'), ('Douche'), ('Salle de bain privée'),
  ('Armoire'), ('Bureau'), ('Wifi'), ('Climatisation'),
  ('Chauffage'), ('Balcon'), ('Fenêtre'), ('Prise réseau')
on conflict (name) do nothing;
