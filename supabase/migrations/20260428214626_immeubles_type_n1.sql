-- Corrige a relação Immeubles -> Immeuble_Types_Reference de N-N para N-1.
drop table if exists public."Immeubles_Types" cascade;

alter table public."Immeubles"
  add column if not exists type_id bigint
    references public."Immeuble_Types_Reference" (id) on delete set null;

create index if not exists "Immeubles_type_id_idx"
  on public."Immeubles" (type_id);
