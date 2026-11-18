-- Enable pg_cron extension
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- Daily job: nullify invited_by_proprietaire_id for invitations older than 20 days
SELECT cron.schedule(
  'clean-old-invitations',
  '0 3 * * *',
  $$
    UPDATE public."Users_Client"
    SET invited_by_proprietaire_id = NULL
    WHERE invitation_email_sent = true
      AND invitation_sent_at < now() - interval '20 days'
      AND invited_by_proprietaire_id IS NOT NULL;
  $$
);
