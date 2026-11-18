ALTER TABLE "Users_Client"
  DROP COLUMN IF EXISTS invitation_email_sent,
  DROP COLUMN IF EXISTS invitation_sent_at;
