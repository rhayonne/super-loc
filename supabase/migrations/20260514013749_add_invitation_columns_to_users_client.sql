ALTER TABLE "Users_Client"
  ADD COLUMN invitation_email_sent boolean NOT NULL DEFAULT false,
  ADD COLUMN invitation_sent_at timestamptz;
