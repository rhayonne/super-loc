create or replace function public.shares_demande_with(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public."Demandes_Contact" d
      left join public."Immeubles" i on i.id = d.immeuble_id
     where (d.locataire_id = auth.uid() and i.owner_id = p_user)
        or (i.owner_id      = auth.uid() and d.locataire_id = p_user)
  );
$$;

revoke execute on function public.shares_demande_with(uuid) from public, anon;
grant execute on function public.shares_demande_with(uuid) to authenticated;

drop policy if exists users_client_select_demande_counterpart on public."Users_Client";
create policy users_client_select_demande_counterpart on public."Users_Client"
  for select to authenticated
  using (public.shares_demande_with(id));
