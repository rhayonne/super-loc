-- Notifications in-app destinées au propriétaire.
create table if not exists public."Notifications" (
  id bigint generated always as identity primary key,
  proprietaire_id uuid not null references auth.users(id) on delete cascade,
  type text not null,                       -- 'edl_accepte', etc.
  title text not null,
  body text,
  etat_de_lieux_id bigint references public.etat_de_lieux(id) on delete cascade,
  locataire_id uuid references auth.users(id) on delete set null,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists notifications_proprietaire_idx
  on public."Notifications" (proprietaire_id, is_read, created_at desc);

alter table public."Notifications" enable row level security;

-- Le propriétaire lit / met à jour (is_read) / supprime SES notifications.
drop policy if exists notifications_select on public."Notifications";
create policy notifications_select on public."Notifications"
  for select to authenticated
  using (proprietaire_id = (select auth.uid()) or public.is_super_admin());

drop policy if exists notifications_update on public."Notifications";
create policy notifications_update on public."Notifications"
  for update to authenticated
  using (proprietaire_id = (select auth.uid()))
  with check (proprietaire_id = (select auth.uid()));

drop policy if exists notifications_delete on public."Notifications";
create policy notifications_delete on public."Notifications"
  for delete to authenticated
  using (proprietaire_id = (select auth.uid()));

-- Pas de policy INSERT directe : la création passe par la RPC SECURITY DEFINER
-- ci-dessous (le locataire ne peut pas écrire une ligne du propriétaire).

-- RPC : crée une notification pour le propriétaire d'un EDL. Le caller (locataire)
-- doit avoir accès à l'EDL (can_access_edl) ; le destinataire est dérivé du
-- proprietaire_id de l'EDL — non falsifiable par le client.
create or replace function public.notify_edl_proprietaire(
  p_edl_id bigint,
  p_type text,
  p_title text,
  p_body text default null
) returns void
language plpgsql security definer set search_path to 'public' as $$
declare
  v_owner uuid;
begin
  if not public.can_access_edl(p_edl_id) then
    raise exception 'not allowed';
  end if;
  select proprietaire_id into v_owner from public.etat_de_lieux where id = p_edl_id;
  if v_owner is null then
    raise exception 'edl not found';
  end if;
  insert into public."Notifications"
    (proprietaire_id, type, title, body, etat_de_lieux_id, locataire_id)
  values (v_owner, p_type, p_title, p_body, p_edl_id, (select auth.uid()));
end;
$$;
