
-- ─────────────────────────────────────────────────────────────────────────────
-- Multi-tenant : comptes entreprises + type admin_groupe + scoping des immeubles
-- ─────────────────────────────────────────────────────────────────────────────

-- 1. Nouveau type d'utilisateur : admin de groupe (admin d'une entreprise)
INSERT INTO public."User_Types_Reference" (code, label, description)
VALUES ('admin_groupe', 'Admin de groupe',
        'Administrateur d''une entreprise : gère les immeubles et les comptes de son entreprise.')
ON CONFLICT (code) DO NOTHING;

-- 2. Table des entreprises
CREATE TABLE IF NOT EXISTS public."Entreprises" (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name       text NOT NULL,
  domain     text,                       -- ex.: "empresa.fr" — défini par le super admin uniquement
  active     boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 3. Rattachement des utilisateurs et immeubles à une entreprise
ALTER TABLE public."Users_Client"
  ADD COLUMN IF NOT EXISTS entreprise_id bigint
    REFERENCES public."Entreprises"(id) ON DELETE SET NULL;
ALTER TABLE public."Immeubles"
  ADD COLUMN IF NOT EXISTS entreprise_id bigint
    REFERENCES public."Entreprises"(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_users_client_entreprise ON public."Users_Client"(entreprise_id);
CREATE INDEX IF NOT EXISTS idx_immeubles_entreprise ON public."Immeubles"(entreprise_id);

-- 4. Entreprise de l'utilisateur courant (helper pour le scoping RLS)
CREATE OR REPLACE FUNCTION public.current_user_entreprise_id()
RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT entreprise_id FROM public."Users_Client" WHERE id = (SELECT auth.uid());
$$;

-- 5. RLS Entreprises : super admin = total ; membre = lecture de sa propre entreprise.
--    Le domaine n'est modifiable que par le super admin (writes = super admin only).
ALTER TABLE public."Entreprises" ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS entreprises_select ON public."Entreprises";
CREATE POLICY entreprises_select ON public."Entreprises"
  FOR SELECT TO authenticated
  USING (public.is_super_admin() OR id = public.current_user_entreprise_id());

DROP POLICY IF EXISTS entreprises_write ON public."Entreprises";
CREATE POLICY entreprises_write ON public."Entreprises"
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- 6. Immeubles : insertion ouverte aussi à admin_groupe ; mise à jour/suppression
--    partagées entre les membres de la même entreprise (multi-tenant).
DROP POLICY IF EXISTS immeubles_insert ON public."Immeubles";
CREATE POLICY immeubles_insert ON public."Immeubles"
  FOR INSERT TO authenticated
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    AND public.current_user_role() = ANY (
      ARRAY['proprietaire'::text, 'super_admin'::text, 'admin_groupe'::text]
    )
  );

DROP POLICY IF EXISTS immeubles_update ON public."Immeubles";
CREATE POLICY immeubles_update ON public."Immeubles"
  FOR UPDATE TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_super_admin()
    OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id())
  )
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    OR public.is_super_admin()
    OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id())
  );

DROP POLICY IF EXISTS immeubles_delete ON public."Immeubles";
CREATE POLICY immeubles_delete ON public."Immeubles"
  FOR DELETE TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_super_admin()
    OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id())
  );

REVOKE EXECUTE ON FUNCTION public.current_user_entreprise_id() FROM anon;
