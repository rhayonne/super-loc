
-- can_write_edl agora exige edl.edit no ramo do proprietário → propaga o
-- enforcement a cles/preneurs/releves/sections/lignes (todas usam can_write_edl).
-- super admin mantém acesso (inofensivo: não cria EDLs).
CREATE OR REPLACE FUNCTION public.can_write_edl(p_edl_id bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.etat_de_lieux e
    WHERE e.id = p_edl_id
      AND (
        (e.proprietaire_id = (SELECT auth.uid())
         AND public.has_permission((SELECT auth.uid()), 'edl.edit'))
        OR public.is_super_admin()
      )
  );
$$;

-- ─── Observations : proprietário (edl.edit / additions = edl.addition) ─────────
DROP POLICY IF EXISTS proprietaire_insert_observations ON public."etat_de_lieux_observations";
CREATE POLICY proprietaire_insert_observations ON public."etat_de_lieux_observations"
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.etat_de_lieux e
            WHERE e.id = etat_de_lieux_observations.etat_de_lieux_id
              AND e.proprietaire_id = (SELECT auth.uid()))
    AND (
      ((NOT edl_is_finalise(etat_de_lieux_id))
        AND public.has_permission((SELECT auth.uid()), 'edl.edit'))
      OR (is_addition AND edl_additions_open(etat_de_lieux_id)
        AND public.has_permission((SELECT auth.uid()), 'edl.addition'))
    )
  );

DROP POLICY IF EXISTS proprietaire_update_observations ON public."etat_de_lieux_observations";
CREATE POLICY proprietaire_update_observations ON public."etat_de_lieux_observations"
  FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.etat_de_lieux e
            WHERE e.id = etat_de_lieux_observations.etat_de_lieux_id
              AND e.proprietaire_id = (SELECT auth.uid()))
    AND (NOT edl_is_finalise(etat_de_lieux_id))
    AND public.has_permission((SELECT auth.uid()), 'edl.edit')
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.etat_de_lieux e
            WHERE e.id = etat_de_lieux_observations.etat_de_lieux_id
              AND e.proprietaire_id = (SELECT auth.uid()))
    AND (NOT edl_is_finalise(etat_de_lieux_id))
    AND public.has_permission((SELECT auth.uid()), 'edl.edit')
  );

DROP POLICY IF EXISTS proprietaire_delete_observations ON public."etat_de_lieux_observations";
CREATE POLICY proprietaire_delete_observations ON public."etat_de_lieux_observations"
  FOR DELETE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.etat_de_lieux e
            WHERE e.id = etat_de_lieux_observations.etat_de_lieux_id
              AND e.proprietaire_id = (SELECT auth.uid()))
    AND (NOT edl_is_finalise(etat_de_lieux_id))
    AND public.has_permission((SELECT auth.uid()), 'edl.edit')
  );

-- ─── Observations : locataire/preneur additions exigem edl.addition ───────────
DROP POLICY IF EXISTS locataire_insere_additions ON public."etat_de_lieux_observations";
CREATE POLICY locataire_insere_additions ON public."etat_de_lieux_observations"
  FOR INSERT TO authenticated
  WITH CHECK (
    is_addition AND author_role = 'locataire'
    AND edl_additions_open(etat_de_lieux_id)
    AND public.has_permission((SELECT auth.uid()), 'edl.addition')
    AND EXISTS (SELECT 1 FROM public.etat_de_lieux e
                WHERE e.id = etat_de_lieux_observations.etat_de_lieux_id
                  AND e.locataire_id = (SELECT auth.uid()))
  );

DROP POLICY IF EXISTS preneur_insere_ses_observations ON public."etat_de_lieux_observations";
CREATE POLICY preneur_insere_ses_observations ON public."etat_de_lieux_observations"
  FOR INSERT TO authenticated
  WITH CHECK (
    is_edl_preneur(etat_de_lieux_id::bigint) AND author_role = 'locataire'
    AND (
      (NOT edl_is_finalise(etat_de_lieux_id))
      OR (is_addition AND edl_additions_open(etat_de_lieux_id)
          AND public.has_permission((SELECT auth.uid()), 'edl.addition'))
    )
  );
