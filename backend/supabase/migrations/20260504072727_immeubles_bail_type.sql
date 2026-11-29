
alter table public."Immeubles"
  add column if not exists bail_collectif boolean not null default false,
  add column if not exists bail_individuel boolean not null default false;
