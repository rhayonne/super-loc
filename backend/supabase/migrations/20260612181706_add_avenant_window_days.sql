-- Préférence du propriétaire : durée (en jours) de la fenêtre « avenant / additions »
-- ouverte après la finalisation d'un EDL. Défaut 30 jours.
ALTER TABLE "Users_Client"
  ADD COLUMN IF NOT EXISTS avenant_window_days integer NOT NULL DEFAULT 30;

-- Snapshot de la fenêtre au moment de la finalisation de l'EDL, pour que la
-- valeur reste stable (et lisible par le locataire) même si le propriétaire
-- change sa préférence plus tard. Null = fallback 30 jours côté app.
ALTER TABLE etat_de_lieux
  ADD COLUMN IF NOT EXISTS avenant_window_days integer;
