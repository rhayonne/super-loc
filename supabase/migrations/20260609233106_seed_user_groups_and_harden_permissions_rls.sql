
-- ─── Seed dos 3 grupos (idempotente por code) ─────────────────────────────────
insert into public."User_Groups" (code, name, description, type_user_id)
values
  ('proprietaires', 'Propriétaires', 'Gestion complète des immeubles, chambres, finances et états des lieux.',
     (select id from public."User_Types_Reference" where code = 'proprietaire')),
  ('locataires', 'Locataires', 'Accès locataire : consultation et signature des états des lieux.',
     (select id from public."User_Types_Reference" where code = 'locataire')),
  ('super_admins', 'Super Admin', 'Contrôle total de la plateforme.',
     (select id from public."User_Types_Reference" where code = 'super_admin'))
on conflict (code) do nothing;

-- ─── Permissões dos grupos ────────────────────────────────────────────────────
-- Propriétaires e Super Admin → todas as permissões de gestão.
-- Locataires → nenhuma (apenas consultam EDL, fora do catálogo de permissões).
insert into public."User_Group_Permissions" (group_id, permission_id)
select g.id, pr.id
from public."User_Groups" g
cross join public."Permissions_Reference" pr
where g.code in ('proprietaires', 'super_admins')
on conflict do nothing;

-- ─── Atribui cada usuário ao grupo correspondente ao seu tipo ─────────────────
update public."Users_Client" uc
set group_id = g.id
from public."User_Groups" g
where g.type_user_id = uc.type_user_id
  and uc.group_id is distinct from g.id;

-- ─── Endurece o RLS de User_Permissions (estava totalmente aberto) ────────────
drop policy if exists user_permissions_select on public."User_Permissions";
create policy user_permissions_select on public."User_Permissions"
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_super_admin());

drop policy if exists user_permissions_insert on public."User_Permissions";
create policy user_permissions_insert on public."User_Permissions"
  for insert to authenticated
  with check (public.is_super_admin());

drop policy if exists user_permissions_delete on public."User_Permissions";
create policy user_permissions_delete on public."User_Permissions"
  for delete to authenticated
  using (public.is_super_admin());
