-- 1) Colonne « afficher dans l'annonce » sur l'inventaire (false par défaut)
alter table "Inventaire"
  add column if not exists dans_annonce boolean not null default false;

-- 2) Nouvelle catégorie « Équipement » pour le catalogue de meubles
insert into "Meuble_Categories_Reference" (nom, ordre)
select 'Équipement', 5
where not exists (
  select 1 from "Meuble_Categories_Reference" where nom = 'Équipement'
);

-- 3) Cataloguer les anciens « options » manquants comme Meubles_Reference.
--    (Lit double/simple, Bureau, Armoire existent déjà sous Literie/Mobilier/Rangement.)
insert into "Meubles_Reference" (nom, categorie)
select v.nom, v.cat
from (values
  ('Wifi', 'Équipement'),
  ('Salle de bain privée', 'Salle de bain'),
  ('Prise réseau', 'Équipement'),
  ('Fenêtre', 'Équipement'),
  ('Douche', 'Salle de bain'),
  ('Climatisation', 'Équipement'),
  ('Chauffage', 'Équipement'),
  ('Balcon', 'Équipement')
) as v(nom, cat)
where not exists (
  select 1 from "Meubles_Reference" mr where mr.nom = v.nom
);
