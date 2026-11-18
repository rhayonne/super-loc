ALTER TABLE "Factures"
  ADD COLUMN chambre_id bigint REFERENCES "Chambres"(id) ON DELETE SET NULL;
