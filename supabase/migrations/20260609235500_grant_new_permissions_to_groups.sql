
-- Propriétaires e Super Admin → todas as permissões (inclui as novas)
INSERT INTO public."User_Group_Permissions" (group_id, permission_id)
SELECT g.id, pr.id
FROM public."User_Groups" g
CROSS JOIN public."Permissions_Reference" pr
WHERE g.code IN ('proprietaires', 'super_admins')
ON CONFLICT DO NOTHING;

-- Locataires → ações de EDL próprias do locataire: avenant, addition, accepter
INSERT INTO public."User_Group_Permissions" (group_id, permission_id)
SELECT g.id, pr.id
FROM public."User_Groups" g
CROSS JOIN public."Permissions_Reference" pr
WHERE g.code = 'locataires'
  AND pr.key IN ('edl.avenant', 'edl.addition', 'edl.accepter')
ON CONFLICT DO NOTHING;
