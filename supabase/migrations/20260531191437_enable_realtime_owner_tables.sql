-- Active Realtime (publication) sur les tables consultées par l'app.
-- Realtime respecte la RLS : chaque utilisateur ne reçoit que les changements
-- des lignes qu'il peut lire.
alter publication supabase_realtime add table public."Immeubles";
alter publication supabase_realtime add table public."Chambres";
alter publication supabase_realtime add table public."Pieces";
alter publication supabase_realtime add table public."Inventaire";
alter publication supabase_realtime add table public."Factures";
alter publication supabase_realtime add table public."Fournisseurs";
alter publication supabase_realtime add table public."Demandes_Contact";
alter publication supabase_realtime add table public.etat_de_lieux;
alter publication supabase_realtime add table public."Notifications";
alter publication supabase_realtime add table public."Visites";
