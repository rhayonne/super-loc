
create table if not exists "Fournisseurs" (
  id          bigserial primary key,
  owner_id    uuid        not null references auth.users(id) on delete cascade,
  nom         text        not null,
  categorie   text,
  telephone   text,
  email       text,
  site_web    text,
  notes       text,
  is_active   boolean     not null default true,
  created_at  timestamptz not null default now()
);

alter table "Fournisseurs" enable row level security;

create policy "Proprietaire voit ses fournisseurs"
  on "Fournisseurs" for select
  using (auth.uid() = owner_id);

create policy "Proprietaire cree ses fournisseurs"
  on "Fournisseurs" for insert
  with check (auth.uid() = owner_id);

create policy "Proprietaire modifie ses fournisseurs"
  on "Fournisseurs" for update
  using (auth.uid() = owner_id);

create policy "Proprietaire desactive ses fournisseurs"
  on "Fournisseurs" for delete
  using (auth.uid() = owner_id);
