
-- ─── Permissões de administração (super admin) + entreprise (admin_groupe) ─────
INSERT INTO public."Permissions_Reference" (key, label, description, category)
SELECT v.key, v.label, v.description, v.category
FROM (VALUES
  ('users.manage',        'Gérer les utilisateurs',          'Créer/activer/désactiver des utilisateurs',     'administration'),
  ('permissions.manage',  'Gérer les permissions et groupes','Modifier permissions et groupes',               'administration'),
  ('entreprises.manage',  'Gérer les comptes entreprises',   'Créer/éditer les entreprises et leur domaine',  'administration'),
  ('reference.manage',    'Gérer les tables de référence',   'Types de paiement, types de meuble, etc.',      'administration'),
  ('entreprise.comptes',  'Gérer les comptes de l''entreprise','Créer des utilisateurs dans son entreprise',  'entreprise')
) AS v(key, label, description, category)
WHERE NOT EXISTS (
  SELECT 1 FROM public."Permissions_Reference" pr WHERE pr.key = v.key
);

-- ─── Novo grupo : Admin de groupe ─────────────────────────────────────────────
INSERT INTO public."User_Groups" (code, name, description, type_user_id)
VALUES ('admin_groupe', 'Admin de groupe',
        'Gestion des immeubles et des comptes de son entreprise.',
        (SELECT id FROM public."User_Types_Reference" WHERE code = 'admin_groupe'))
ON CONFLICT (code) DO NOTHING;

-- Catégories « métier » (location) vs administration vs entreprise.
-- rental = tout sauf administration/entreprise.

-- super_admins → UNIQUEMENT administration (rien de la location).
DELETE FROM public."User_Group_Permissions"
WHERE group_id = (SELECT id FROM public."User_Groups" WHERE code = 'super_admins');
INSERT INTO public."User_Group_Permissions" (group_id, permission_id)
SELECT (SELECT id FROM public."User_Groups" WHERE code = 'super_admins'), pr.id
FROM public."Permissions_Reference" pr
WHERE pr.category = 'administration';

-- proprietaires → permissions « métier » (location), sans admin ni entreprise.
DELETE FROM public."User_Group_Permissions"
WHERE group_id = (SELECT id FROM public."User_Groups" WHERE code = 'proprietaires');
INSERT INTO public."User_Group_Permissions" (group_id, permission_id)
SELECT (SELECT id FROM public."User_Groups" WHERE code = 'proprietaires'), pr.id
FROM public."Permissions_Reference" pr
WHERE pr.category NOT IN ('administration', 'entreprise');

-- admin_groupe → métier (location) + gestion des comptes de son entreprise.
DELETE FROM public."User_Group_Permissions"
WHERE group_id = (SELECT id FROM public."User_Groups" WHERE code = 'admin_groupe');
INSERT INTO public."User_Group_Permissions" (group_id, permission_id)
SELECT (SELECT id FROM public."User_Groups" WHERE code = 'admin_groupe'), pr.id
FROM public."Permissions_Reference" pr
WHERE pr.category NOT IN ('administration')
  AND (pr.category <> 'entreprise' OR pr.key = 'entreprise.comptes');

-- locataires : inchangé (edl.avenant / edl.addition / edl.accepter).
