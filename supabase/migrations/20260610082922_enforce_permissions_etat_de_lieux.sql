
-- Substitui a policy ALL do proprietário por SELECT (sem permissão) + write
-- policies com has_permission. O proprietário continua escopado por
-- proprietaire_id = auth.uid().
DROP POLICY IF EXISTS proprietaire_all_etat_de_lieux ON public."etat_de_lieux";

CREATE POLICY proprietaire_select_etat_de_lieux ON public."etat_de_lieux"
  FOR SELECT TO authenticated
  USING (proprietaire_id = (SELECT auth.uid()));

CREATE POLICY proprietaire_insert_etat_de_lieux ON public."etat_de_lieux"
  FOR INSERT TO authenticated
  WITH CHECK (
    proprietaire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.create')
  );

-- UPDATE cobre edição e finalisation (finaliser é um update de `situation`).
-- edl.finaliser permanece gateado na UI ; ao nível RLS, finaliser ⊆ edl.edit.
CREATE POLICY proprietaire_update_etat_de_lieux ON public."etat_de_lieux"
  FOR UPDATE TO authenticated
  USING (
    proprietaire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.edit')
  )
  WITH CHECK (
    proprietaire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.edit')
  );

CREATE POLICY proprietaire_delete_etat_de_lieux ON public."etat_de_lieux"
  FOR DELETE TO authenticated
  USING (
    proprietaire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.delete')
  );

-- Locataire : aceitar/assinar exige edl.accepter (e estar ativo).
DROP POLICY IF EXISTS locataire_update_accepte ON public."etat_de_lieux";
CREATE POLICY locataire_update_accepte ON public."etat_de_lieux"
  FOR UPDATE TO authenticated
  USING (
    locataire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.accepter')
  )
  WITH CHECK (
    locataire_id = (SELECT auth.uid())
    AND public.has_permission((SELECT auth.uid()), 'edl.accepter')
  );
