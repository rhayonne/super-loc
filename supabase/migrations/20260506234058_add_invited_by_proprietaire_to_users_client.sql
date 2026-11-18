ALTER TABLE "Users_Client"
  ADD COLUMN IF NOT EXISTS invited_by_proprietaire_id uuid REFERENCES "Users_Client"(id);
