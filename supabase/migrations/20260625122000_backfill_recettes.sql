-- Ponte: tabela "Recettes" criada no prod fora do histórico de migrations
-- (provavelmente pelo painel). DDL reconstruída a partir do catálogo do prod
-- (information_schema.columns, pg_constraint, pg_indexes, pg_policies).
-- A coluna `sens` + recettes_sens_check/idx vêm depois em 20260716132229.

create sequence if not exists public."Recettes_id_seq" as integer;

create table if not exists public."Recettes" (
  id               integer not null default nextval('public."Recettes_id_seq"'::regclass),
  owner_id         uuid not null,
  locataire_id     uuid,
  etat_de_lieux_id integer,
  immeuble_id      integer,
  chambre_id       integer,
  montant          numeric not null,
  date_echeance    date not null,
  date_paiement    date,
  statut           text not null default 'a_recevoir'::text,
  notes            text,
  created_at       timestamptz not null default now(),
  constraint "Recettes_pkey" primary key (id),
  constraint "Recettes_statut_check" check (statut = any (array['a_recevoir'::text, 'recu'::text, 'en_retard'::text])),
  constraint "Recettes_owner_id_fkey" foreign key (owner_id) references auth.users(id) on delete cascade,
  constraint "Recettes_locataire_id_fkey" foreign key (locataire_id) references auth.users(id),
  constraint "Recettes_locataire_id_users_client_fkey" foreign key (locataire_id) references public."Users_Client"(id) on delete set null,
  constraint "Recettes_etat_de_lieux_id_fkey" foreign key (etat_de_lieux_id) references public.etat_de_lieux(id) on delete cascade,
  constraint "Recettes_immeuble_id_fkey" foreign key (immeuble_id) references public."Immeubles"(id),
  constraint "Recettes_chambre_id_fkey" foreign key (chambre_id) references public."Chambres"(id)
);
alter sequence public."Recettes_id_seq" owned by public."Recettes".id;

create index if not exists "Recettes_owner_id_date_echeance_idx" on public."Recettes" using btree (owner_id, date_echeance);
create index if not exists "Recettes_locataire_id_date_echeance_idx" on public."Recettes" using btree (locataire_id, date_echeance);
create index if not exists "Recettes_etat_de_lieux_id_idx" on public."Recettes" using btree (etat_de_lieux_id);

alter table public."Recettes" enable row level security;

drop policy if exists owner_all_recettes on public."Recettes";
create policy owner_all_recettes on public."Recettes"
  for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

drop policy if exists locataire_select_recettes on public."Recettes";
create policy locataire_select_recettes on public."Recettes"
  for select to authenticated
  using ((locataire_id = (select auth.uid()))
         or ((etat_de_lieux_id is not null) and public.is_edl_preneur((etat_de_lieux_id)::bigint)));
