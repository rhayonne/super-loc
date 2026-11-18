
-- Super admin pode atualizar qualquer usuário (active, group_id, type_user_id).
-- Sem isso, a gestão de utilizadores (ativar/desativar, mudar tipo/grupo) falha
-- silenciosamente, pois a única policy de UPDATE era id = auth.uid().
drop policy if exists users_client_super_admin_update on public."Users_Client";
create policy users_client_super_admin_update on public."Users_Client"
  for update to authenticated
  using (public.is_super_admin())
  with check (public.is_super_admin());
