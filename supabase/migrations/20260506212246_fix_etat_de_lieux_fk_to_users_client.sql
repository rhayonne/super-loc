
-- Trocar FKs de auth.users → public."Users_Client" para que
-- PostgREST possa resolver o join locataire:Users_Client!locataire_id
ALTER TABLE public.etat_de_lieux
  DROP CONSTRAINT etat_de_lieux_locataire_id_fkey,
  DROP CONSTRAINT etat_de_lieux_proprietaire_id_fkey;

ALTER TABLE public.etat_de_lieux
  ADD CONSTRAINT etat_de_lieux_locataire_id_fkey
    FOREIGN KEY (locataire_id)
    REFERENCES public."Users_Client"(id) ON DELETE CASCADE,
  ADD CONSTRAINT etat_de_lieux_proprietaire_id_fkey
    FOREIGN KEY (proprietaire_id)
    REFERENCES public."Users_Client"(id) ON DELETE CASCADE;
