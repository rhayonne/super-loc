
CREATE TABLE "Meubles_Reference" (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nom text NOT NULL,
  categorie text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE "Meubles_Reference" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public read" ON "Meubles_Reference" FOR SELECT USING (true);
CREATE POLICY "Super admin write" ON "Meubles_Reference" FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM "Users_Client" uc
      JOIN "User_Types_Reference" utr ON uc.type_user_id = utr.id
      WHERE uc.id = auth.uid() AND utr.code = 'super_admin'
    )
  );

INSERT INTO "Meubles_Reference" (nom, categorie) VALUES
  ('Lit simple', 'Chambre'),
  ('Lit double', 'Chambre'),
  ('Bureau', 'Chambre'),
  ('Armoire', 'Chambre'),
  ('Commode', 'Chambre'),
  ('Table de nuit', 'Chambre'),
  ('Frigidaire', 'Cuisine'),
  ('Micro-ondes', 'Cuisine'),
  ('Four', 'Cuisine'),
  ('Lave-vaisselle', 'Cuisine'),
  ('Table', 'Salon / Cuisine'),
  ('Chaises (x4)', 'Salon / Cuisine'),
  ('Canapé', 'Salon'),
  ('Télévision', 'Salon'),
  ('Bibliothèque', 'Salon'),
  ('Lave-linge', 'Buanderie'),
  ('Sèche-linge', 'Buanderie'),
  ('Aspirateur', 'Commun'),
  ('Fer à repasser', 'Commun'),
  ('Vélo', 'Commun');
