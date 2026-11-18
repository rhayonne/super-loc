alter table public.etat_de_lieux
  add column if not exists is_avenant boolean not null default false,
  add column if not exists avenant_date date;
