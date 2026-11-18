
ALTER TABLE public."etat_de_lieux" ADD COLUMN IF NOT EXISTS entreprise_id bigint
  REFERENCES public."Entreprises"(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_edl_entreprise ON public."etat_de_lieux"(entreprise_id);

CREATE OR REPLACE FUNCTION public.set_edl_entreprise()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.entreprise_id IS NULL AND NEW.proprietaire_id IS NOT NULL THEN
    SELECT entreprise_id INTO NEW.entreprise_id FROM public."Users_Client" WHERE id = NEW.proprietaire_id;
  END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS trg_set_edl_entreprise ON public."etat_de_lieux";
CREATE TRIGGER trg_set_edl_entreprise BEFORE INSERT ON public."etat_de_lieux"
  FOR EACH ROW EXECUTE FUNCTION public.set_edl_entreprise();

UPDATE public."etat_de_lieux" e SET entreprise_id =
  (SELECT entreprise_id FROM public."Users_Client" u WHERE u.id = e.proprietaire_id)
  WHERE e.entreprise_id IS NULL;

-- can_access_edl / can_write_edl : incluir colegas da mesma empresa.
CREATE OR REPLACE FUNCTION public.can_access_edl(p_edl_id bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.etat_de_lieux e
    WHERE e.id = p_edl_id
      AND (e.proprietaire_id = (SELECT auth.uid())
        OR e.locataire_id = (SELECT auth.uid())
        OR public.is_edl_preneur(p_edl_id)
        OR (e.entreprise_id IS NOT NULL AND e.entreprise_id = public.current_user_entreprise_id())
        OR public.is_super_admin())
  );
$$;

CREATE OR REPLACE FUNCTION public.can_write_edl(p_edl_id bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.etat_de_lieux e
    WHERE e.id = p_edl_id
      AND (
        ((e.proprietaire_id = (SELECT auth.uid())
          OR (e.entreprise_id IS NOT NULL AND e.entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'edl.edit'))
        OR public.is_super_admin()
      )
  );
$$;

-- Main table : proprietário OU colega de empresa (select/update/delete).
DROP POLICY IF EXISTS proprietaire_select_etat_de_lieux ON public."etat_de_lieux";
CREATE POLICY proprietaire_select_etat_de_lieux ON public."etat_de_lieux"
  FOR SELECT TO authenticated
  USING (proprietaire_id = (SELECT auth.uid())
         OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()));

DROP POLICY IF EXISTS proprietaire_update_etat_de_lieux ON public."etat_de_lieux";
CREATE POLICY proprietaire_update_etat_de_lieux ON public."etat_de_lieux"
  FOR UPDATE TO authenticated
  USING ((proprietaire_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'edl.edit'))
  WITH CHECK ((proprietaire_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'edl.edit'));

DROP POLICY IF EXISTS proprietaire_delete_etat_de_lieux ON public."etat_de_lieux";
CREATE POLICY proprietaire_delete_etat_de_lieux ON public."etat_de_lieux"
  FOR DELETE TO authenticated
  USING ((proprietaire_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'edl.delete'));
