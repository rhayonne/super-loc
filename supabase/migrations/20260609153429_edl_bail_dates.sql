
-- Campos de contrato de bail para o EDL privatif (individuel).
-- Preenchidos na finalização: proprietário escolhe início + duração; fim é calculado.
ALTER TABLE etat_de_lieux
  ADD COLUMN IF NOT EXISTS date_debut_bail  date,
  ADD COLUMN IF NOT EXISTS date_fin_bail    date,
  ADD COLUMN IF NOT EXISTS duree_bail_mois  integer;

COMMENT ON COLUMN etat_de_lieux.date_debut_bail IS 'Date de début du bail (saisie lors de la finalisation)';
COMMENT ON COLUMN etat_de_lieux.date_fin_bail   IS 'Date de fin du bail = date_debut_bail + duree_bail_mois (calculée)';
COMMENT ON COLUMN etat_de_lieux.duree_bail_mois IS 'Durée du bail en mois (12, 24, 36, 48, 60)';
