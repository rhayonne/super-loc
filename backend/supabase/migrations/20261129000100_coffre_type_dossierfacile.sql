-- F7 (DossierFacile) — nouveau type de document du coffre : le PDF « dossier
-- complet » téléchargé par le locataire depuis son espace DossierFacile.
--
-- Importation manuelle (l'intégration officielle « DossierFacile Connect »
-- exige une charte de partenaire, voir docs/infra/DOSSIERFACILE.md).
--
-- AUCUNE modification de RLS / garde / politique de F1 ou F2 : ce n'est qu'une
-- ligne de référence. Le fichier suit exactement les mêmes règles que tout
-- document du coffre (dossier propre du locataire, partage par candidature F2,
-- accès du bailleur après signature de l'EDL d'entrée F1).
-- Idempotente : rejouable sans effet.
insert into public."Document_Types_Reference"(code, label, categorie, multiple, ordre) values
  ('dossierfacile_pdf', 'Dossier complet DossierFacile (PDF)', 'locataire', false, 80)
on conflict (code) do nothing;
