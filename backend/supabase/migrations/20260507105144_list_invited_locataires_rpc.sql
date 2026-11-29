
CREATE OR REPLACE FUNCTION list_invited_locataires(p_proprietaire_id UUID)
RETURNS TABLE (
  id UUID,
  full_name TEXT,
  email TEXT,
  phone TEXT,
  created_at TIMESTAMPTZ,
  invitation_email_sent BOOLEAN,
  invitation_sent_at TIMESTAMPTZ
)
LANGUAGE SQL
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    uc.id,
    uc.full_name,
    uc.email,
    uc.phone,
    uc.created_at,
    uc.invitation_email_sent,
    uc.invitation_sent_at
  FROM "Users_Client" uc
  WHERE uc.invited_by_proprietaire_id = p_proprietaire_id
  AND (
    uc.invitation_sent_at IS NULL
    OR uc.invitation_sent_at >= NOW() - INTERVAL '20 days'
  )
  ORDER BY uc.created_at DESC;
$$;
