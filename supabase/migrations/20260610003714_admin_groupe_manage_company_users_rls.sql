
-- O admin de groupe pode LER os usuários da sua empresa (ou que ele convidou),
-- necessário para o listMembers e para o .select() pós-criação.
DROP POLICY IF EXISTS users_client_admin_groupe_select ON public."Users_Client";
CREATE POLICY users_client_admin_groupe_select ON public."Users_Client"
  FOR SELECT TO authenticated
  USING (
    public.current_user_role() = 'admin_groupe'
    AND (
      entreprise_id = public.current_user_entreprise_id()
      OR invited_by_proprietaire_id = (SELECT auth.uid())
    )
  );

-- O admin de groupe pode ATUALIZAR usuários da sua empresa (ou recém-convidados
-- por ele), para anexá-los à empresa. WITH CHECK impede escalonamento:
-- só pode deixá-los na PRÓPRIA empresa e como proprietaire/locataire
-- (nunca super_admin nem admin_groupe).
DROP POLICY IF EXISTS users_client_admin_groupe_update ON public."Users_Client";
CREATE POLICY users_client_admin_groupe_update ON public."Users_Client"
  FOR UPDATE TO authenticated
  USING (
    public.current_user_role() = 'admin_groupe'
    AND (
      invited_by_proprietaire_id = (SELECT auth.uid())
      OR entreprise_id = public.current_user_entreprise_id()
    )
  )
  WITH CHECK (
    public.current_user_role() = 'admin_groupe'
    AND entreprise_id = public.current_user_entreprise_id()
    AND type_user_id IN (
      SELECT id FROM public."User_Types_Reference" WHERE code IN ('proprietaire', 'locataire')
    )
  );
