
CREATE TABLE "Inventaire" (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  immeuble_id bigint NOT NULL REFERENCES "Immeubles"(id) ON DELETE CASCADE,
  chambre_id bigint REFERENCES "Chambres"(id) ON DELETE SET NULL,
  piece_id bigint REFERENCES "Pieces"(id) ON DELETE SET NULL,
  meuble_ref_id bigint REFERENCES "Meubles_Reference"(id) ON DELETE SET NULL,
  nom_custom text,
  valeur numeric(10,2),
  quantite integer NOT NULL DEFAULT 1,
  description text,
  photos jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE "Inventaire" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Owner access" ON "Inventaire" FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM "Immeubles" i
      WHERE i.id = "Inventaire".immeuble_id
        AND i.owner_id = auth.uid()
    )
  );
