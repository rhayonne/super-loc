
CREATE POLICY "locataire_can_read_linked_proprietaires"
ON "public"."Users_Client"
FOR SELECT
TO authenticated
USING (
  id IN (
    SELECT proprietaire_id
    FROM public.etat_de_lieux
    WHERE locataire_id = auth.uid()
  )
);
