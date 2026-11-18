ALTER TABLE etat_de_lieux ADD COLUMN observations jsonb NOT NULL DEFAULT '{}'::jsonb;
