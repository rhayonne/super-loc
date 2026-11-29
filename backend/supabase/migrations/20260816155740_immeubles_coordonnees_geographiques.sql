-- Coordonnées géographiques de l'immeuble, pour la recherche par carte.
--
-- Pourquoi des colonnes et pas un géocodage à la volée : afficher 200 points
-- demanderait 200 appels à la BAN à chaque ouverture de la carte, depuis le
-- navigateur d'un visiteur. L'adresse ne bouge pas — on la géocode une fois,
-- au moment où on la saisit.
--
-- Pourquoi deux `double precision` et pas PostGIS : on n'a besoin ni d'index
-- spatial ni de calcul de distance côté serveur. Le regroupement des points
-- (clustering) et le cadrage se font côté client, sur des données déjà
-- chargées pour la liste. Ajouter PostGIS pour deux nombres coûterait une
-- extension à maintenir pour rien.
--
-- Visibilité : `Immeubles` est déjà lisible par `anon` (policy
-- `immeubles_select` = true) — l'adresse postale y est publique depuis
-- toujours, puisque c'est une annonce. Ces colonnes n'exposent donc rien de
-- nouveau ; elles disent en chiffres ce que l'adresse dit déjà en lettres.
alter table public."Immeubles"
  add column if not exists latitude  double precision,
  add column if not exists longitude double precision;

comment on column public."Immeubles".latitude is
  'Latitude WGS84 (EPSG:4326), géocodée depuis l''adresse via la BAN (data.geopf.fr). Null = adresse non géocodable ou immeuble antérieur à la fonctionnalité carte.';
comment on column public."Immeubles".longitude is
  'Longitude WGS84 (EPSG:4326), géocodée depuis l''adresse via la BAN (data.geopf.fr).';

-- Garde-fou : des coordonnées hors du domaine valide viendraient forcément
-- d'une inversion lat/lon (erreur classique : la BAN renvoie [lon, lat]).
-- Mieux vaut un refus d'écriture qu'un point au milieu de l'océan.
alter table public."Immeubles"
  drop constraint if exists immeubles_coordonnees_valides;
alter table public."Immeubles"
  add constraint immeubles_coordonnees_valides check (
    (latitude is null or (latitude between -90 and 90))
    and (longitude is null or (longitude between -180 and 180))
  );
