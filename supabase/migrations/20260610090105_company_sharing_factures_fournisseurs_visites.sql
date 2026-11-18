
-- entreprise_id + trigger (herda da empresa do owner) + backfill
ALTER TABLE public."Factures"     ADD COLUMN IF NOT EXISTS entreprise_id bigint REFERENCES public."Entreprises"(id) ON DELETE SET NULL;
ALTER TABLE public."Fournisseurs" ADD COLUMN IF NOT EXISTS entreprise_id bigint REFERENCES public."Entreprises"(id) ON DELETE SET NULL;
ALTER TABLE public."Visites"      ADD COLUMN IF NOT EXISTS entreprise_id bigint REFERENCES public."Entreprises"(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_factures_entreprise     ON public."Factures"(entreprise_id);
CREATE INDEX IF NOT EXISTS idx_fournisseurs_entreprise ON public."Fournisseurs"(entreprise_id);
CREATE INDEX IF NOT EXISTS idx_visites_entreprise      ON public."Visites"(entreprise_id);

CREATE OR REPLACE FUNCTION public.set_entreprise_from_owner()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.entreprise_id IS NULL AND NEW.owner_id IS NOT NULL THEN
    SELECT entreprise_id INTO NEW.entreprise_id FROM public."Users_Client" WHERE id = NEW.owner_id;
  END IF;
  RETURN NEW;
END; $$;

DROP TRIGGER IF EXISTS trg_set_entreprise_factures ON public."Factures";
CREATE TRIGGER trg_set_entreprise_factures BEFORE INSERT ON public."Factures"
  FOR EACH ROW EXECUTE FUNCTION public.set_entreprise_from_owner();
DROP TRIGGER IF EXISTS trg_set_entreprise_fournisseurs ON public."Fournisseurs";
CREATE TRIGGER trg_set_entreprise_fournisseurs BEFORE INSERT ON public."Fournisseurs"
  FOR EACH ROW EXECUTE FUNCTION public.set_entreprise_from_owner();
DROP TRIGGER IF EXISTS trg_set_entreprise_visites ON public."Visites";
CREATE TRIGGER trg_set_entreprise_visites BEFORE INSERT ON public."Visites"
  FOR EACH ROW EXECUTE FUNCTION public.set_entreprise_from_owner();

UPDATE public."Factures" f SET entreprise_id =
  (SELECT entreprise_id FROM public."Users_Client" u WHERE u.id = f.owner_id)
  WHERE f.entreprise_id IS NULL;
UPDATE public."Fournisseurs" f SET entreprise_id =
  (SELECT entreprise_id FROM public."Users_Client" u WHERE u.id = f.owner_id)
  WHERE f.entreprise_id IS NULL;
UPDATE public."Visites" v SET entreprise_id =
  (SELECT entreprise_id FROM public."Users_Client" u WHERE u.id = v.owner_id)
  WHERE v.entreprise_id IS NULL;

-- ─── RLS company-aware (owner OU membro da empresa) + has_permission ──────────
-- FACTURES
DROP POLICY IF EXISTS factures_select ON public."Factures";
CREATE POLICY factures_select ON public."Factures" FOR SELECT TO authenticated
  USING (owner_id = (SELECT auth.uid())
         OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()));
DROP POLICY IF EXISTS factures_insert ON public."Factures";
CREATE POLICY factures_insert ON public."Factures" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'factures.create'));
DROP POLICY IF EXISTS factures_update ON public."Factures";
CREATE POLICY factures_update ON public."Factures" FOR UPDATE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'factures.edit'))
  WITH CHECK ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'factures.edit'));
DROP POLICY IF EXISTS factures_delete ON public."Factures";
CREATE POLICY factures_delete ON public."Factures" FOR DELETE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'factures.delete'));

-- FOURNISSEURS
DROP POLICY IF EXISTS fournisseurs_select ON public."Fournisseurs";
CREATE POLICY fournisseurs_select ON public."Fournisseurs" FOR SELECT TO authenticated
  USING (owner_id = (SELECT auth.uid())
         OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()));
DROP POLICY IF EXISTS fournisseurs_insert ON public."Fournisseurs";
CREATE POLICY fournisseurs_insert ON public."Fournisseurs" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'fournisseurs.create'));
DROP POLICY IF EXISTS fournisseurs_update ON public."Fournisseurs";
CREATE POLICY fournisseurs_update ON public."Fournisseurs" FOR UPDATE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'fournisseurs.edit'));
DROP POLICY IF EXISTS fournisseurs_delete ON public."Fournisseurs";
CREATE POLICY fournisseurs_delete ON public."Fournisseurs" FOR DELETE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'fournisseurs.delete'));

-- VISITES
DROP POLICY IF EXISTS visites_select ON public."Visites";
CREATE POLICY visites_select ON public."Visites" FOR SELECT TO authenticated
  USING (owner_id = (SELECT auth.uid())
         OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()));
DROP POLICY IF EXISTS visites_insert ON public."Visites";
CREATE POLICY visites_insert ON public."Visites" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'visites.create'));
DROP POLICY IF EXISTS visites_update ON public."Visites";
CREATE POLICY visites_update ON public."Visites" FOR UPDATE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'visites.edit'));
DROP POLICY IF EXISTS visites_delete ON public."Visites";
CREATE POLICY visites_delete ON public."Visites" FOR DELETE TO authenticated
  USING ((owner_id = (SELECT auth.uid())
          OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
         AND public.has_permission((SELECT auth.uid()), 'visites.delete'));
