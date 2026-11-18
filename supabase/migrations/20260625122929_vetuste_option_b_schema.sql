-- ── 1) Champs de vétusté sur l'inventaire ──────────────────────────────────
alter table "Inventaire"
  add column if not exists date_acquisition date,
  add column if not exists valeur_achat numeric,
  add column if not exists categorie_vetuste text;

-- ── 2) Barème de vétusté (par proprietaire, clé = catégorie de meuble) ──────
create table if not exists vetuste_bareme (
  id                  bigint generated always as identity primary key,
  owner_id            uuid not null references auth.users(id) on delete cascade,
  categorie           text not null,
  duree_vie_annees    integer not null default 10,
  franchise_annees    integer not null default 0,
  coefficient_annuel  numeric not null default 10,   -- %/an
  residuel_min_pct    numeric not null default 10,   -- %
  created_at          timestamptz not null default now(),
  unique (owner_id, categorie)
);
alter table vetuste_bareme enable row level security;
create policy owner_all_vetuste_bareme on vetuste_bareme
  for all using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

-- ── 3) Décompte de vétusté / réparations ───────────────────────────────────
create table if not exists vetuste_decompte (
  id                bigint generated always as identity primary key,
  owner_id          uuid not null references auth.users(id) on delete cascade,
  immeuble_id       bigint not null references "Immeubles"(id) on delete cascade,
  chambre_id        bigint references "Chambres"(id) on delete set null,
  locataire_id      uuid references auth.users(id) on delete set null,
  etat_de_lieux_id  bigint references etat_de_lieux(id) on delete set null,
  titre             text,
  statut            text not null default 'brouillon',   -- brouillon | genere
  total_montant     numeric not null default 0,
  recette_id        bigint references "Recettes"(id) on delete set null,
  created_at        timestamptz not null default now()
);
create index if not exists vetuste_decompte_owner_idx on vetuste_decompte(owner_id);
create index if not exists vetuste_decompte_edl_idx on vetuste_decompte(etat_de_lieux_id);
alter table vetuste_decompte enable row level security;
create policy owner_all_vetuste_decompte on vetuste_decompte
  for all using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
create policy locataire_read_vetuste_decompte on vetuste_decompte
  for select using (
    locataire_id = auth.uid()
    or (etat_de_lieux_id is not null and is_edl_preneur(etat_de_lieux_id))
  );

-- ── 4) Lignes du décompte ───────────────────────────────────────────────────
create table if not exists vetuste_decompte_ligne (
  id                bigint generated always as identity primary key,
  decompte_id       bigint not null references vetuste_decompte(id) on delete cascade,
  equipement        text not null,
  categorie         text,
  valeur_achat      numeric not null default 0,
  date_acquisition  date,
  age_annees        numeric not null default 0,
  etat_entree       text,
  etat_sortie       text,
  abattement_pct    numeric not null default 0,
  valeur_residuelle numeric not null default 0,
  imputable         boolean not null default true,
  notes             text,
  ordre             integer not null default 0,
  created_at        timestamptz not null default now()
);
create index if not exists vetuste_ligne_decompte_idx on vetuste_decompte_ligne(decompte_id);
alter table vetuste_decompte_ligne enable row level security;
create policy owner_all_vetuste_ligne on vetuste_decompte_ligne
  for all using (
    exists (select 1 from vetuste_decompte d
            where d.id = decompte_id and d.owner_id = auth.uid())
  ) with check (
    exists (select 1 from vetuste_decompte d
            where d.id = decompte_id and d.owner_id = auth.uid())
  );
create policy locataire_read_vetuste_ligne on vetuste_decompte_ligne
  for select using (
    exists (
      select 1 from vetuste_decompte d
      where d.id = decompte_id
        and (d.locataire_id = auth.uid()
             or (d.etat_de_lieux_id is not null and is_edl_preneur(d.etat_de_lieux_id)))
    )
  );
