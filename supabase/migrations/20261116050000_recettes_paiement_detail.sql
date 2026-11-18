-- W4-2 (Leantime #98) — Détail d'un encaissement : mode de paiement + montant reçu.
--
-- Avant : « Marquer reçu » posait seulement statut='recu' + date_paiement=aujourd'hui.
-- Maintenant le propriétaire saisit (dialogue) la date, le mode et le montant reçu.
--
-- Choix : PAS de nouveau statut `partiel`. Un paiement partiel laisse le statut
-- d'origine (`a_recevoir`, ou `en_retard` si la ligne l'était) et renseigne
-- `montant_recu` ; le solde = montant - montant_recu. Raisons : d'autres lecteurs
-- de `statut` (vue générale, deleteFutureInstallments `neq 'recu'`, acte de
-- résiliation / acompte de la caution `statut = 'recu'`, badge locataire) ne
-- connaissent que a_recevoir | recu | en_retard — une 4e valeur y serait un cas
-- non géré. Seul `recu` signifie « soldé ».
--
-- Lignes `recu` antérieures à cette migration : montant_recu NULL = soldé
-- (lecture côté client : montantRecuEffectif = montant_recu ?? (recu ? montant : 0)).
--
-- RLS inchangée : owner_all_recettes (propriétaire, toutes opérations) et
-- locataire_select_recettes (lecture seule). Le locataire ne peut toujours
-- RIEN modifier ; il voit simplement les deux nouvelles colonnes de ses lignes.
-- Les codes de mode = Payment_Types_Reference.code (jointure facile pour W4-3).

alter table public."Recettes"
  add column if not exists mode_paiement text,
  add column if not exists montant_recu numeric(10,2);

alter table public."Recettes" drop constraint if exists recettes_mode_paiement_check;
alter table public."Recettes" add constraint recettes_mode_paiement_check
  check (mode_paiement is null or mode_paiement in
    ('virement','cheque','especes','wero','paypal','carte','prelevement','titre_service','autre'));

alter table public."Recettes" drop constraint if exists recettes_montant_recu_check;
alter table public."Recettes" add constraint recettes_montant_recu_check
  check (montant_recu is null or montant_recu >= 0);

-- Cohérence : une ligne « recu » ne peut pas porter un montant reçu inférieur au
-- dû (tolérance 1 cent : `montant` n'est pas arrondi, ex. prorata).
alter table public."Recettes" drop constraint if exists recettes_recu_solde_check;
alter table public."Recettes" add constraint recettes_recu_solde_check
  check (statut <> 'recu' or montant_recu is null or montant_recu >= montant - 0.01);

comment on column public."Recettes".mode_paiement is
  'Mode de règlement (codes de Payment_Types_Reference). NULL = non renseigné (lignes historiques).';
comment on column public."Recettes".montant_recu is
  'Cumul encaissé. NULL = rien de saisi (une ligne recu historique est réputée soldée). Solde = montant - montant_recu.';

notify pgrst, 'reload schema';
