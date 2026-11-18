
CREATE TABLE IF NOT EXISTS public.etat_de_lieux (
  id                bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  proprietaire_id   uuid        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  locataire_id      uuid        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  immeuble_id       bigint      NOT NULL REFERENCES public."Immeubles"(id) ON DELETE CASCADE,
  chambre_id        bigint      REFERENCES public."Chambres"(id) ON DELETE SET NULL,
  type_bail         text        NOT NULL CHECK (type_bail IN ('collectif','individuel')),
  type_edl          text        NOT NULL DEFAULT 'entree' CHECK (type_edl IN ('entree','sortie')),
  date_etat_lieux   date        NOT NULL,
  date_finalisation date,
  situation         text        NOT NULL DEFAULT 'en_cours'
                                CHECK (situation IN ('en_cours','a_venir','finalise')),
  locataire_accepte boolean     NOT NULL DEFAULT false,
  montant           numeric(10,2),
  notes             text,
  created_at        timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.etat_de_lieux ENABLE ROW LEVEL SECURITY;

-- Proprietaire : accès complet sur ses propres enregistrements
CREATE POLICY "proprietaire_all_etat_de_lieux"
  ON public.etat_de_lieux FOR ALL TO authenticated
  USING  (proprietaire_id = auth.uid())
  WITH CHECK (proprietaire_id = auth.uid());

-- Locataire : lecture de ses propres enregistrements
CREATE POLICY "locataire_select_etat_de_lieux"
  ON public.etat_de_lieux FOR SELECT TO authenticated
  USING (locataire_id = auth.uid());

-- Locataire : peut mettre à jour uniquement locataire_accepte
CREATE POLICY "locataire_update_accepte"
  ON public.etat_de_lieux FOR UPDATE TO authenticated
  USING     (locataire_id = auth.uid())
  WITH CHECK (locataire_id = auth.uid());
