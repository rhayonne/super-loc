-- Realtime ne garde que les tables légères et utiles en cross-user :
-- Notifications + Demandes_Contact (RLS simples, indexées). On retire les
-- tables aux RLS coûteuses (etat_de_lieux/is_edl_preneur, Pieces/preneur,
-- Inventaire) et celles qui ne changent que pour le même utilisateur.
alter publication supabase_realtime drop table
  public."Chambres",
  public."Factures",
  public."Fournisseurs",
  public."Immeubles",
  public."Inventaire",
  public."Pieces",
  public."Visites",
  public.etat_de_lieux;

-- REPLICA IDENTITY FULL : l'enregistrement OLD porte toutes les colonnes,
-- pour que les politiques RLS puissent s'évaluer aussi sur UPDATE/DELETE.
alter table public."Notifications" replica identity full;
alter table public."Demandes_Contact" replica identity full;
