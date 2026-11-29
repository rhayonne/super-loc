
-- Tabela de referência de permissões disponíveis
CREATE TABLE IF NOT EXISTS "Permissions_Reference" (
  id SERIAL PRIMARY KEY,
  key TEXT UNIQUE NOT NULL,
  label TEXT NOT NULL,
  description TEXT,
  category TEXT NOT NULL
);

-- Tabela de permissões por usuário
CREATE TABLE IF NOT EXISTS "User_Permissions" (
  user_id UUID NOT NULL REFERENCES "Users_Client"(id) ON DELETE CASCADE,
  permission_id INT NOT NULL REFERENCES "Permissions_Reference"(id) ON DELETE CASCADE,
  granted_by UUID REFERENCES "Users_Client"(id),
  granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, permission_id)
);

-- Permissões padrão do sistema
INSERT INTO "Permissions_Reference" (key, label, description, category) VALUES
  -- État des lieux
  ('edl.create',    'Créer un état des lieux',     'Permite criar novos EDLs',              'etat_de_lieux'),
  ('edl.edit',      'Modifier un état des lieux',   'Permite editar EDLs existentes',        'etat_de_lieux'),
  ('edl.delete',    'Supprimer un état des lieux',  'Permite excluir EDLs',                  'etat_de_lieux'),
  ('edl.finaliser', 'Finaliser un état des lieux',  'Permite finalizar EDLs',                'etat_de_lieux'),
  -- Finances / Factures
  ('factures.create', 'Créer une facture',          'Permite criar faturas',                 'finances'),
  ('factures.edit',   'Modifier une facture',       'Permite editar faturas',                'finances'),
  ('factures.delete', 'Supprimer une facture',      'Permite excluir faturas',               'finances'),
  -- Fournisseurs
  ('fournisseurs.create', 'Créer un fournisseur',   'Permite criar fornecedores',            'finances'),
  ('fournisseurs.edit',   'Modifier un fournisseur','Permite editar fornecedores',           'finances'),
  ('fournisseurs.delete', 'Supprimer un fournisseur','Permite excluir fornecedores',         'finances'),
  -- Immeubles
  ('immeubles.create', 'Créer un immeuble',         'Permite criar imóveis',                 'immeubles'),
  ('immeubles.edit',   'Modifier un immeuble',      'Permite editar imóveis',                'immeubles'),
  ('immeubles.delete', 'Supprimer un immeuble',     'Permite excluir imóveis',               'immeubles'),
  -- Chambres
  ('chambres.create', 'Créer une chambre',          'Permite criar quartos',                 'chambres'),
  ('chambres.edit',   'Modifier une chambre',       'Permite editar quartos',                'chambres'),
  ('chambres.delete', 'Supprimer une chambre',      'Permite excluir quartos',               'chambres'),
  -- Locataires
  ('locataires.invite', 'Inviter un locataire',     'Permite convidar locatários',           'locataires'),
  ('locataires.view',   'Voir les locataires',      'Permite visualizar lista de locatários','locataires')
ON CONFLICT (key) DO NOTHING;

-- RLS para Permissions_Reference (leitura pública, escrita só admin)
ALTER TABLE "Permissions_Reference" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "permissions_reference_read" ON "Permissions_Reference"
  FOR SELECT USING (true);

-- RLS para User_Permissions
ALTER TABLE "User_Permissions" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "user_permissions_select" ON "User_Permissions"
  FOR SELECT USING (true);
CREATE POLICY "user_permissions_insert" ON "User_Permissions"
  FOR INSERT WITH CHECK (true);
CREATE POLICY "user_permissions_delete" ON "User_Permissions"
  FOR DELETE USING (true);

-- Índice para consultas por usuário
CREATE INDEX IF NOT EXISTS idx_user_permissions_user_id ON "User_Permissions"(user_id);
