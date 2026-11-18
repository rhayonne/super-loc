alter table etat_de_lieux_observations
  add column piece_id   integer references "Pieces"(id)   on delete cascade,
  add column chambre_id integer references "Chambres"(id) on delete cascade;
create index idx_edl_obs_piece   on etat_de_lieux_observations(etat_de_lieux_id, piece_id);
create index idx_edl_obs_chambre on etat_de_lieux_observations(etat_de_lieux_id, chambre_id);
