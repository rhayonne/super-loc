
-- Desativar uma empresa zera as permissões efetivas de todos os seus membros:
-- o usuário precisa estar ativo E (sem empresa OU empresa ativa).
CREATE OR REPLACE FUNCTION public.user_effective_permission_ids(p_user uuid)
RETURNS SETOF integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT DISTINCT pid
  FROM (
    SELECT up.permission_id AS pid
    FROM public."User_Permissions" up
    WHERE up.user_id = p_user
    UNION
    SELECT gp.permission_id AS pid
    FROM public."Users_Client" uc
    JOIN public."User_Group_Permissions" gp ON gp.group_id = uc.group_id
    WHERE uc.id = p_user
  ) src
  WHERE EXISTS (
    SELECT 1 FROM public."Users_Client" u
    LEFT JOIN public."Entreprises" e ON e.id = u.entreprise_id
    WHERE u.id = p_user
      AND u.active = true
      AND (u.entreprise_id IS NULL OR e.active = true)
  );
$$;
