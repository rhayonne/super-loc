ALTER TABLE public."Immeubles"
  ADD COLUMN IF NOT EXISTS city       text,
  ADD COLUMN IF NOT EXISTS region     text,
  ADD COLUMN IF NOT EXISTS department text;
