
CREATE OR REPLACE FUNCTION search_locataires(search_query TEXT DEFAULT '')
RETURNS TABLE (
  id UUID,
  full_name TEXT,
  email TEXT,
  phone TEXT,
  created_at TIMESTAMPTZ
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
    uc.created_at
  FROM "Users_Client" uc
  WHERE uc.type_user_id = 1
  AND (
    search_query = ''
    OR uc.full_name ILIKE '%' || search_query || '%'
    OR uc.email ILIKE '%' || search_query || '%'
  )
  ORDER BY uc.full_name ASC NULLS LAST
  LIMIT 20;
$$;
