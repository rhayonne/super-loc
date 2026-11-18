-- Journal d'audit immuable des signatures électroniques (faisceau d'indices).
create table if not exists public.signature_audit (
  id bigint generated always as identity primary key,
  etat_de_lieux_id bigint not null references public.etat_de_lieux(id) on delete cascade,
  document_type text not null check (document_type in ('edl','bail')),
  role text not null check (role in ('proprietaire','locataire')),
  signer_id uuid not null references auth.users(id),
  signer_email text,
  document_hash text not null,
  ip_address text,
  user_agent text,
  signed_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists idx_signature_audit_edl
  on public.signature_audit(etat_de_lieux_id);

alter table public.signature_audit enable row level security;

-- Lecture : les parties qui peuvent accéder à l'EDL (propriétaire + locataire(s)).
drop policy if exists signature_audit_select on public.signature_audit;
create policy signature_audit_select on public.signature_audit
  for select to authenticated
  using (public.can_access_edl(etat_de_lieux_id));

-- Aucune policy INSERT/UPDATE/DELETE pour les clients : l'écriture se fait
-- exclusivement via l'Edge Function (service role) → enregistrement non
-- falsifiable et journal immuable.
revoke insert, update, delete on public.signature_audit from authenticated, anon;
