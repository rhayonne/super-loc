
-- Alinha a sequência ao max(id) antes de inserir (a seed original usou ids explícitos)
SELECT setval('public."Permissions_Reference_id_seq"',
              (SELECT MAX(id) FROM public."Permissions_Reference"));

-- Insere as permissões faltantes (idempotente por key)
INSERT INTO public."Permissions_Reference" (key, label, description, category)
SELECT v.key, v.label, v.description, v.category
FROM (VALUES
  -- Pièces
  ('pieces.create',     'Créer une pièce',                  'Permite criar pièces (áreas comuns)',          'pieces'),
  ('pieces.edit',       'Modifier une pièce',               'Permite editar pièces',                        'pieces'),
  ('pieces.delete',     'Supprimer une pièce',              'Permite excluir pièces',                       'pieces'),
  -- Inventaire
  ('inventaire.create', 'Ajouter un article d''inventaire', 'Permite adicionar artigos ao inventário',      'inventaire'),
  ('inventaire.edit',   'Modifier un article d''inventaire','Permite editar artigos do inventário',         'inventaire'),
  ('inventaire.delete', 'Supprimer un article d''inventaire','Permite excluir artigos do inventário',       'inventaire'),
  -- Visites
  ('visites.create',    'Planifier une visite',             'Permite agendar visitas',                      'visites'),
  ('visites.edit',      'Modifier une visite',              'Permite editar visitas',                       'visites'),
  ('visites.delete',    'Supprimer une visite',             'Permite excluir visitas',                      'visites'),
  -- État des lieux (ações adicionais)
  ('edl.avenant',       'Créer un avenant',                 'Permite criar um avenant de état des lieux',   'etat_de_lieux'),
  ('edl.addition',      'Ajouter une addition',             'Permite adicionar additions após finalização', 'etat_de_lieux'),
  ('edl.accepter',      'Accepter et signer un état des lieux','Permite ao locataire aceitar/assinar o EDL','etat_de_lieux'),
  -- Demandes de contact (Interactions)
  ('demandes.view',     'Voir les demandes de contact',     'Permite visualizar as demandes de contact',    'interactions'),
  ('demandes.manage',   'Gérer les demandes de contact',    'Permite marcar contact établi / gerir demandes','interactions')
) AS v(key, label, description, category)
WHERE NOT EXISTS (
  SELECT 1 FROM public."Permissions_Reference" pr WHERE pr.key = v.key
);
