
-- Helper: o usuário pode gerir um imóvel se é o dono OU membro da empresa dona.
CREATE OR REPLACE FUNCTION public.can_manage_immeuble(p_immeuble bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public."Immeubles" i
    WHERE i.id = p_immeuble
      AND (
        i.owner_id = (SELECT auth.uid())
        OR (i.entreprise_id IS NOT NULL
            AND i.entreprise_id = public.current_user_entreprise_id())
      )
  );
$$;
REVOKE EXECUTE ON FUNCTION public.can_manage_immeuble(bigint) FROM anon;

-- ─── IMMEUBLES ────────────────────────────────────────────────────────────────
DROP POLICY IF EXISTS immeubles_insert ON public."Immeubles";
CREATE POLICY immeubles_insert ON public."Immeubles" FOR INSERT TO authenticated
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'immeubles.create')
  );

DROP POLICY IF EXISTS immeubles_update ON public."Immeubles";
CREATE POLICY immeubles_update ON public."Immeubles" FOR UPDATE TO authenticated
  USING (
    (owner_id = (SELECT auth.uid())
     OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
    AND public.has_permission((SELECT auth.uid()), 'immeubles.edit')
  )
  WITH CHECK (
    (owner_id = (SELECT auth.uid())
     OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
    AND public.has_permission((SELECT auth.uid()), 'immeubles.edit')
  );

DROP POLICY IF EXISTS immeubles_delete ON public."Immeubles";
CREATE POLICY immeubles_delete ON public."Immeubles" FOR DELETE TO authenticated
  USING (
    (owner_id = (SELECT auth.uid())
     OR (entreprise_id IS NOT NULL AND entreprise_id = public.current_user_entreprise_id()))
    AND public.has_permission((SELECT auth.uid()), 'immeubles.delete')
  );

-- ─── CHAMBRES (via imóvel) ────────────────────────────────────────────────────
DROP POLICY IF EXISTS chambres_insert ON public."Chambres";
CREATE POLICY chambres_insert ON public."Chambres" FOR INSERT TO authenticated
  WITH CHECK (public.can_manage_immeuble(immeuble_id)
             AND public.has_permission((SELECT auth.uid()), 'chambres.create'));

DROP POLICY IF EXISTS chambres_update ON public."Chambres";
CREATE POLICY chambres_update ON public."Chambres" FOR UPDATE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'chambres.edit'))
  WITH CHECK (public.can_manage_immeuble(immeuble_id)
             AND public.has_permission((SELECT auth.uid()), 'chambres.edit'));

DROP POLICY IF EXISTS chambres_delete ON public."Chambres";
CREATE POLICY chambres_delete ON public."Chambres" FOR DELETE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'chambres.delete'));

-- ─── PIECES (via imóvel) ──────────────────────────────────────────────────────
DROP POLICY IF EXISTS proprietaire_insert_pieces ON public."Pieces";
CREATE POLICY proprietaire_insert_pieces ON public."Pieces" FOR INSERT TO authenticated
  WITH CHECK (public.can_manage_immeuble(immeuble_id)
             AND public.has_permission((SELECT auth.uid()), 'pieces.create'));

DROP POLICY IF EXISTS proprietaire_update_pieces ON public."Pieces";
CREATE POLICY proprietaire_update_pieces ON public."Pieces" FOR UPDATE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'pieces.edit'));

DROP POLICY IF EXISTS proprietaire_delete_pieces ON public."Pieces";
CREATE POLICY proprietaire_delete_pieces ON public."Pieces" FOR DELETE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'pieces.delete'));

-- ─── INVENTAIRE (era FOR ALL → separar, preservando SELECT) ───────────────────
DROP POLICY IF EXISTS "Owner access" ON public."Inventaire";
CREATE POLICY inventaire_select ON public."Inventaire" FOR SELECT TO authenticated
  USING (public.can_manage_immeuble(immeuble_id));
CREATE POLICY inventaire_insert ON public."Inventaire" FOR INSERT TO authenticated
  WITH CHECK (public.can_manage_immeuble(immeuble_id)
             AND public.has_permission((SELECT auth.uid()), 'inventaire.create'));
CREATE POLICY inventaire_update ON public."Inventaire" FOR UPDATE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'inventaire.edit'));
CREATE POLICY inventaire_delete ON public."Inventaire" FOR DELETE TO authenticated
  USING (public.can_manage_immeuble(immeuble_id)
         AND public.has_permission((SELECT auth.uid()), 'inventaire.delete'));

-- ─── FACTURES (owner-scoped, era FOR ALL) ─────────────────────────────────────
DROP POLICY IF EXISTS "Propriétaire voit ses propres factures" ON public."Factures";
CREATE POLICY factures_select ON public."Factures" FOR SELECT TO authenticated
  USING (owner_id = (SELECT auth.uid()));
CREATE POLICY factures_insert ON public."Factures" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'factures.create'));
CREATE POLICY factures_update ON public."Factures" FOR UPDATE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'factures.edit'))
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'factures.edit'));
CREATE POLICY factures_delete ON public."Factures" FOR DELETE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'factures.delete'));

-- ─── FOURNISSEURS (owner-scoped) ──────────────────────────────────────────────
DROP POLICY IF EXISTS "Proprietaire cree ses fournisseurs" ON public."Fournisseurs";
DROP POLICY IF EXISTS "Proprietaire modifie ses fournisseurs" ON public."Fournisseurs";
DROP POLICY IF EXISTS "Proprietaire desactive ses fournisseurs" ON public."Fournisseurs";
CREATE POLICY fournisseurs_insert ON public."Fournisseurs" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'fournisseurs.create'));
CREATE POLICY fournisseurs_update ON public."Fournisseurs" FOR UPDATE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'fournisseurs.edit'));
CREATE POLICY fournisseurs_delete ON public."Fournisseurs" FOR DELETE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'fournisseurs.delete'));

-- ─── VISITES (owner-scoped, era FOR ALL) ──────────────────────────────────────
DROP POLICY IF EXISTS "Proprietaire can manage own visites" ON public."Visites";
CREATE POLICY visites_select ON public."Visites" FOR SELECT TO authenticated
  USING (owner_id = (SELECT auth.uid()));
CREATE POLICY visites_insert ON public."Visites" FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid())
              AND public.has_permission((SELECT auth.uid()), 'visites.create'));
CREATE POLICY visites_update ON public."Visites" FOR UPDATE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'visites.edit'));
CREATE POLICY visites_delete ON public."Visites" FOR DELETE TO authenticated
  USING (owner_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'visites.delete'));
