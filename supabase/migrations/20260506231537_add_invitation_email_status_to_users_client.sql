ALTER TABLE "Users_Client"
  ADD COLUMN IF NOT EXISTS invitation_email_sent boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS invitation_sent_at timestamptz;
