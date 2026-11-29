
CREATE TABLE IF NOT EXISTS "Pieces" (
  id         BIGSERIAL PRIMARY KEY,
  immeuble_id BIGINT NOT NULL REFERENCES "Immeubles"(id) ON DELETE CASCADE,
  nom        TEXT NOT NULL,
  m2         FLOAT,
  description TEXT,
  photos     JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS pieces_immeuble_id_idx ON "Pieces"(immeuble_id);

ALTER TABLE "Pieces" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "proprietaire_select_pieces" ON "Pieces"
  FOR SELECT USING (
    immeuble_id IN (SELECT id FROM "Immeubles" WHERE owner_id = auth.uid())
  );

CREATE POLICY "proprietaire_insert_pieces" ON "Pieces"
  FOR INSERT WITH CHECK (
    immeuble_id IN (SELECT id FROM "Immeubles" WHERE owner_id = auth.uid())
  );

CREATE POLICY "proprietaire_update_pieces" ON "Pieces"
  FOR UPDATE USING (
    immeuble_id IN (SELECT id FROM "Immeubles" WHERE owner_id = auth.uid())
  );

CREATE POLICY "proprietaire_delete_pieces" ON "Pieces"
  FOR DELETE USING (
    immeuble_id IN (SELECT id FROM "Immeubles" WHERE owner_id = auth.uid())
  );
