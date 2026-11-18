
CREATE TABLE public.etat_de_lieux_observations (
  id               SERIAL        PRIMARY KEY,
  etat_de_lieux_id INT           NOT NULL REFERENCES public.etat_de_lieux(id) ON DELETE CASCADE,
  wall_key         TEXT,
  description      TEXT,
  photos           JSONB         NOT NULL DEFAULT '[]',
  created_at       TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE INDEX idx_edl_obs_edl_id ON public.etat_de_lieux_observations(etat_de_lieux_id);

ALTER TABLE public.etat_de_lieux_observations ENABLE ROW LEVEL SECURITY;

CREATE POLICY "proprietaire_gere_ses_observations"
  ON public.etat_de_lieux_observations
  FOR ALL
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.etat_de_lieux edl
       WHERE edl.id = etat_de_lieux_id
         AND edl.proprietaire_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.etat_de_lieux edl
       WHERE edl.id = etat_de_lieux_id
         AND edl.proprietaire_id = auth.uid()
    )
  );

CREATE POLICY "locataire_lit_ses_observations"
  ON public.etat_de_lieux_observations
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.etat_de_lieux edl
       WHERE edl.id = etat_de_lieux_id
         AND edl.locataire_id = auth.uid()
    )
  );
