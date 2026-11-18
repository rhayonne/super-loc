alter table etat_de_lieux
  add column if not exists bail_locataire_signature_url text,
  add column if not exists bail_proprietaire_signature_url text,
  add column if not exists bail_locataire_signed_at timestamptz,
  add column if not exists bail_proprietaire_signed_at timestamptz;

comment on column etat_de_lieux.bail_locataire_signature_url is 'Signature du BAIL par le locataire (distincte de la signature de l EDL). Renseignée à « Signer bail ».';
comment on column etat_de_lieux.bail_proprietaire_signature_url is 'Signature du BAIL par le propriétaire (distincte de la signature de l EDL).';
