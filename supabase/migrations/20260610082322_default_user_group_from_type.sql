
CREATE OR REPLACE FUNCTION public.set_default_user_group()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_gcode text;
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.group_id IS NULL)
     OR (TG_OP = 'UPDATE' AND NEW.type_user_id IS DISTINCT FROM OLD.type_user_id) THEN
    SELECT CASE utr.code
             WHEN 'locataire'    THEN 'locataires'
             WHEN 'proprietaire' THEN 'proprietaires'
             WHEN 'admin_groupe' THEN 'admin_groupe'
             WHEN 'super_admin'  THEN 'super_admins'
           END
      INTO v_gcode
      FROM public."User_Types_Reference" utr
      WHERE utr.id = NEW.type_user_id;
    IF v_gcode IS NOT NULL THEN
      SELECT id INTO NEW.group_id FROM public."User_Groups" WHERE code = v_gcode;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_set_default_user_group ON public."Users_Client";
CREATE TRIGGER trg_set_default_user_group
  BEFORE INSERT OR UPDATE ON public."Users_Client"
  FOR EACH ROW EXECUTE FUNCTION public.set_default_user_group();

-- Backfill seguro: sem grupo E sem permissões individuais → grupo do tipo.
UPDATE public."Users_Client" uc
SET group_id = (
  SELECT g.id FROM public."User_Groups" g
  WHERE g.code = CASE (
      SELECT utr.code FROM public."User_Types_Reference" utr WHERE utr.id = uc.type_user_id
    )
    WHEN 'locataire'    THEN 'locataires'
    WHEN 'proprietaire' THEN 'proprietaires'
    WHEN 'admin_groupe' THEN 'admin_groupe'
    WHEN 'super_admin'  THEN 'super_admins'
  END
)
WHERE uc.group_id IS NULL
  AND NOT EXISTS (SELECT 1 FROM public."User_Permissions" up WHERE up.user_id = uc.id);
