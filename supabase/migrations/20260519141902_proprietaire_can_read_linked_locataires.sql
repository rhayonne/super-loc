
-- Permite que o proprietaire leia linhas de Users_Client de:
-- 1. Locataires que ele convidou diretamente
-- 2. Locataires vinculados aos seus estados de lieux
CREATE POLICY "proprietaire_can_read_linked_locataires"
ON "public"."Users_Client"
FOR SELECT
TO authenticated
USING (
  invited_by_proprietaire_id = auth.uid()
  OR
  id IN (
    SELECT locataire_id
    FROM public.etat_de_lieux
    WHERE proprietaire_id = auth.uid()
  )
);
