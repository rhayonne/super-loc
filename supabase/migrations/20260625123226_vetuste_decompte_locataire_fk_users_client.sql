alter table vetuste_decompte
  drop constraint if exists vetuste_decompte_locataire_id_fkey;
alter table vetuste_decompte
  add constraint vetuste_decompte_locataire_id_fkey
  foreign key (locataire_id) references "Users_Client"(id) on delete set null;
