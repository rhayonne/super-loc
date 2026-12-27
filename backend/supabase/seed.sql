-- ============================================================================
-- seed.sql — tabelas de REFERÊNCIA / catálogo, copiadas do prod (eyrjmgmaqefhytschwkn)
-- em 2026-11-10. Nenhum dado de pessoa/negócio.
--
-- As migrations já criam versões destas tabelas, mas com ids e conteúdos que
-- divergem do prod (ex.: User_Types_Reference admin_groupe=4 local vs 5 no prod,
-- Permissions_Reference com ids trocados). O app e as FKs dependem dos ids do
-- prod, por isso este seed SUBSTITUI o conteúdo destas tabelas pelo do prod.
--
-- Já idênticas ao prod depois das migrations (não tocadas aqui):
--   Meuble_Categories_Reference, Payment_Types_Reference,
--   Immeuble_Types_Reference, Options_Reference.
-- Platform_Settings: a linha única vem das migrations (e-mails NULL). No prod
--   ela contém e-mails pessoais + updated_by → NÃO copiada (configurar à mão).
--
-- ⚠️ Destinado a uma base VAZIA (supabase db reset / primeira instalação):
--    aborta se já existir algum utilizador em "Users_Client".
-- ============================================================================

do $$
begin
  if exists (select 1 from public."Users_Client") then
    raise exception 'seed.sql: "Users_Client" não está vazio — seed reservado a uma base nova.';
  end if;
end $$;

-- ── Limpeza (ordem de FK) ───────────────────────────────────────────────────
delete from public."User_Group_Permissions";
delete from public."User_Groups";
delete from public."User_Types_Reference";
delete from public."Permissions_Reference";
delete from public."Themes_Reference";
delete from public."Meubles_Reference";
delete from public."Charges_Reference";

-- ── User_Types_Reference ────────────────────────────────────────────────────
insert into public."User_Types_Reference" overriding system value
select * from json_populate_recordset(null::public."User_Types_Reference", $j$[
 {"id":1,"code":"locataire","label":"Locataire","description":"Inquilino que aluga um quarto na plataforma"},
 {"id":2,"code":"proprietaire","label":"Propriétaire","description":"Dono de imóveis que anuncia quartos"},
 {"id":3,"code":"super_admin","label":"Super Admin","description":"Administrador da plataforma com acesso total"},
 {"id":5,"code":"admin_groupe","label":"Admin de groupe","description":"Administrateur d'une entreprise : gère les immeubles et les comptes de son entreprise."},
 {"id":6,"code":"admin_systeme","label":"Admin Système","description":null}
]$j$);

-- ── Permissions_Reference ───────────────────────────────────────────────────
insert into public."Permissions_Reference" overriding system value
select * from json_populate_recordset(null::public."Permissions_Reference", $j$[
 {"id":1,"key":"edl.create","label":"Créer un état des lieux","description":"Permite criar novos EDLs","category":"etat_de_lieux"},
 {"id":2,"key":"edl.edit","label":"Modifier un état des lieux","description":"Permite editar EDLs existentes","category":"etat_de_lieux"},
 {"id":3,"key":"edl.delete","label":"Supprimer un état des lieux","description":"Permite excluir EDLs","category":"etat_de_lieux"},
 {"id":4,"key":"edl.finaliser","label":"Finaliser un état des lieux","description":"Permite finalizar EDLs","category":"etat_de_lieux"},
 {"id":5,"key":"factures.create","label":"Créer une facture","description":"Permite criar faturas","category":"finances"},
 {"id":6,"key":"factures.edit","label":"Modifier une facture","description":"Permite editar faturas","category":"finances"},
 {"id":7,"key":"factures.delete","label":"Supprimer une facture","description":"Permite excluir faturas","category":"finances"},
 {"id":8,"key":"fournisseurs.create","label":"Créer un fournisseur","description":"Permite criar fornecedores","category":"finances"},
 {"id":9,"key":"fournisseurs.edit","label":"Modifier un fournisseur","description":"Permite editar fornecedores","category":"finances"},
 {"id":10,"key":"fournisseurs.delete","label":"Supprimer un fournisseur","description":"Permite excluir fornecedores","category":"finances"},
 {"id":11,"key":"immeubles.create","label":"Créer un immeuble","description":"Permite criar imóveis","category":"immeubles"},
 {"id":12,"key":"immeubles.edit","label":"Modifier un immeuble","description":"Permite editar imóveis","category":"immeubles"},
 {"id":13,"key":"immeubles.delete","label":"Supprimer un immeuble","description":"Permite excluir imóveis","category":"immeubles"},
 {"id":14,"key":"chambres.create","label":"Créer une chambre","description":"Permite criar quartos","category":"chambres"},
 {"id":15,"key":"chambres.edit","label":"Modifier une chambre","description":"Permite editar quartos","category":"chambres"},
 {"id":16,"key":"chambres.delete","label":"Supprimer une chambre","description":"Permite excluir quartos","category":"chambres"},
 {"id":17,"key":"locataires.invite","label":"Inviter un locataire","description":"Permite convidar locatários","category":"locataires"},
 {"id":18,"key":"locataires.view","label":"Voir les locataires","description":"Permite visualizar lista de locatários","category":"locataires"},
 {"id":19,"key":"pieces.create","label":"Créer une pièce","description":"Permite criar pièces (áreas comuns)","category":"pieces"},
 {"id":20,"key":"pieces.edit","label":"Modifier une pièce","description":"Permite editar pièces","category":"pieces"},
 {"id":21,"key":"pieces.delete","label":"Supprimer une pièce","description":"Permite excluir pièces","category":"pieces"},
 {"id":22,"key":"inventaire.create","label":"Ajouter un article d'inventaire","description":"Permite adicionar artigos ao inventário","category":"inventaire"},
 {"id":23,"key":"inventaire.edit","label":"Modifier un article d'inventaire","description":"Permite editar artigos do inventário","category":"inventaire"},
 {"id":24,"key":"inventaire.delete","label":"Supprimer un article d'inventaire","description":"Permite excluir artigos do inventário","category":"inventaire"},
 {"id":25,"key":"visites.create","label":"Planifier une visite","description":"Permite agendar visitas","category":"visites"},
 {"id":26,"key":"visites.edit","label":"Modifier une visite","description":"Permite editar visitas","category":"visites"},
 {"id":27,"key":"visites.delete","label":"Supprimer une visite","description":"Permite excluir visitas","category":"visites"},
 {"id":28,"key":"edl.avenant","label":"Créer un avenant","description":"Permite criar um avenant de état des lieux","category":"etat_de_lieux"},
 {"id":29,"key":"edl.addition","label":"Ajouter une addition","description":"Permite adicionar additions após finalização","category":"etat_de_lieux"},
 {"id":30,"key":"edl.accepter","label":"Accepter et signer un état des lieux","description":"Permite ao locataire aceitar/assinar o EDL","category":"etat_de_lieux"},
 {"id":31,"key":"demandes.view","label":"Voir les demandes de contact","description":"Permite visualizar as demandes de contact","category":"interactions"},
 {"id":32,"key":"demandes.manage","label":"Gérer les demandes de contact","description":"Permite marcar contact établi / gerir demandes","category":"interactions"},
 {"id":33,"key":"users.manage","label":"Gérer les utilisateurs","description":"Créer/activer/désactiver des utilisateurs","category":"administration"},
 {"id":34,"key":"permissions.manage","label":"Gérer les permissions et groupes","description":"Modifier permissions et groupes","category":"administration"},
 {"id":35,"key":"entreprises.manage","label":"Gérer les comptes entreprises","description":"Créer/éditer les entreprises et leur domaine","category":"administration"},
 {"id":36,"key":"reference.manage","label":"Gérer les tables de référence","description":"Types de paiement, types de meuble, etc.","category":"administration"},
 {"id":37,"key":"entreprise.comptes","label":"Gérer les comptes de l'entreprise","description":"Créer des utilisateurs dans son entreprise","category":"entreprise"}
]$j$);

-- ── User_Groups ─────────────────────────────────────────────────────────────
insert into public."User_Groups" overriding system value
select * from json_populate_recordset(null::public."User_Groups", $j$[
 {"id":1,"code":"proprietaires","name":"Propriétaires","description":"Gestion complète des immeubles, chambres, finances et états des lieux.","type_user_id":2,"created_at":"2026-06-09T23:31:06.156945+00:00"},
 {"id":2,"code":"locataires","name":"Locataires","description":"Accès locataire : consultation et signature des états des lieux.","type_user_id":1,"created_at":"2026-06-09T23:31:06.156945+00:00"},
 {"id":3,"code":"super_admins","name":"Super Admin","description":"Contrôle total de la plateforme.","type_user_id":3,"created_at":"2026-06-09T23:31:06.156945+00:00"},
 {"id":4,"code":"admin_groupe","name":"Admin de groupe","description":"Gestion des immeubles et des comptes de son entreprise.","type_user_id":5,"created_at":"2026-06-10T00:22:55.860234+00:00"},
 {"id":5,"code":"admin_systeme","name":"Admin Système","description":"Équipe HabitaFrance : support et administration de la plateforme. Ne peut ni supprimer un compte ni créer un autre admin système.","type_user_id":6,"created_at":"2026-08-16T01:10:00.651846+00:00"}
]$j$);

-- ── User_Group_Permissions (72 linhas) ──────────────────────────────────────
--   1 proprietaires : permissões 1..32
--   2 locataires    : 28, 29, 30
--   3 super_admins  : 33..36
--   4 admin_groupe  : 1..32 + 37
--   5 admin_systeme : (nenhuma)
insert into public."User_Group_Permissions" (group_id, permission_id, granted_at)
select 1, p, '2026-06-10T00:22:55.860234+00'::timestamptz from generate_series(1, 32) p
union all
select 2, p, '2026-06-09T23:55:00.837701+00'::timestamptz from unnest(array[28, 29, 30]) p
union all
select 3, p, '2026-06-10T00:22:55.860234+00'::timestamptz from generate_series(33, 36) p
union all
select 4, p, '2026-06-10T00:22:55.860234+00'::timestamptz from generate_series(1, 32) p
union all
select 4, 37, '2026-06-10T00:22:55.860234+00'::timestamptz;

-- ── Themes_Reference ────────────────────────────────────────────────────────
insert into public."Themes_Reference" overriding system value
select * from json_populate_recordset(null::public."Themes_Reference", $j$[
 {"id":1,"code":"ardoise","label":"Ardoise","description":"Bleu pétrole et fond froid.","color_surface":null,"color_on_surface":null,"color_primary":null,"is_builtin":true,"is_active":true,"is_default":false,"ordre":1,"created_at":"2026-07-17T10:27:26.18588+00:00"},
 {"id":2,"code":"ocre","label":"Ocre","description":"Papier chaud et orange brûlé.","color_surface":null,"color_on_surface":null,"color_primary":null,"is_builtin":true,"is_active":true,"is_default":false,"ordre":2,"created_at":"2026-07-17T10:27:26.18588+00:00"},
 {"id":3,"code":"encre","label":"Encre","description":"Gris chauds, une seule couleur d'accent. Sobre.","color_surface":null,"color_on_surface":null,"color_primary":null,"is_builtin":true,"is_active":true,"is_default":false,"ordre":3,"created_at":"2026-07-17T10:27:26.18588+00:00"},
 {"id":4,"code":"sombre","label":"Sombre","description":"Ardoise de nuit. Pour les pièces peu éclairées.","color_surface":null,"color_on_surface":null,"color_primary":null,"is_builtin":true,"is_active":true,"is_default":false,"ordre":4,"created_at":"2026-08-16T02:08:26.023618+00:00"},
 {"id":5,"code":"kolok","label":"Kolok","description":"Papier crème, terre cuite et vert coloc. Le thème par défaut.","color_surface":null,"color_on_surface":null,"color_primary":null,"is_builtin":true,"is_active":true,"is_default":true,"ordre":0,"created_at":"2026-12-27T00:01:00+00:00"}
]$j$);

-- ── Meubles_Reference (31 — sans « Chauffage », devenu charge locative) ──────
-- 29-32 : électroménager complété (W4-10, miroir de la migration
-- 20261117000100_meubles_reference_electromenager_complet — le seed vide la
-- table puis la recharge, donc ces lignes doivent vivre ICI aussi).
insert into public."Meubles_Reference" overriding system value
select * from json_populate_recordset(null::public."Meubles_Reference", $j$[
 {"id":1,"nom":"Lit simple","categorie":"Literie","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":2,"nom":"Lit double","categorie":"Literie","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":3,"nom":"Bureau","categorie":"Mobilier","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":4,"nom":"Armoire","categorie":"Rangement","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":5,"nom":"Commode","categorie":"Rangement","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":6,"nom":"Table de nuit","categorie":"Mobilier","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":7,"nom":"Frigidaire","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":8,"nom":"Micro-ondes","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":9,"nom":"Four","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":10,"nom":"Lave-vaisselle","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":11,"nom":"Table","categorie":"Mobilier","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":12,"nom":"Chaises (x4)","categorie":"Mobilier","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":13,"nom":"Canapé","categorie":"Mobilier","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":14,"nom":"Télévision","categorie":"Électronique","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":15,"nom":"Bibliothèque","categorie":"Rangement","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":16,"nom":"Lave-linge","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":17,"nom":"Sèche-linge","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":18,"nom":"Aspirateur","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":19,"nom":"Fer à repasser","categorie":"Électroménager","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":20,"nom":"Vélo","categorie":"Autre","created_at":"2026-05-14T09:57:21.054822+00:00"},
 {"id":21,"nom":"Salle de bain privée","categorie":"Salle de bain","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":22,"nom":"Douche","categorie":"Salle de bain","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":24,"nom":"Climatisation","categorie":"Équipement","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":25,"nom":"Prise réseau","categorie":"Équipement","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":26,"nom":"Wifi","categorie":"Équipement","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":27,"nom":"Balcon","categorie":"Équipement","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":28,"nom":"Fenêtre","categorie":"Équipement","created_at":"2026-06-25T21:35:10.361498+00:00"},
 {"id":29,"nom":"Congélateur","categorie":"Électroménager","created_at":"2026-11-16T10:30:00+00:00"},
 {"id":30,"nom":"Hotte","categorie":"Électroménager","created_at":"2026-11-16T10:30:00+00:00"},
 {"id":31,"nom":"Réfrigérateur","categorie":"Électroménager","created_at":"2026-11-16T10:30:00+00:00"},
 {"id":32,"nom":"Plaques de cuisson","categorie":"Électroménager","created_at":"2026-11-16T10:30:00+00:00"}
]$j$);

-- ── Charges_Reference (13) ──────────────────────────────────────────────────
insert into public."Charges_Reference" overriding system value
select * from json_populate_recordset(null::public."Charges_Reference", $j$[
 {"id":1,"nom":"Eau ","icone":"water_drop","description":"Eau","is_active":true,"ordre":1,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":2,"nom":"Gaz","icone":"local_fire_department","description":"Gaz","is_active":true,"ordre":2,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":3,"nom":"Chauffage","icone":"local_fire_department","description":"Chauffage central ou collectif","is_active":true,"ordre":3,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":4,"nom":"Électricité ","icone":"bolt","description":"Éclairage","is_active":true,"ordre":4,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":5,"nom":"Internet / Wi-Fi","icone":"wifi","description":"Accès internet partagé inclus dans le logement","is_active":true,"ordre":5,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":6,"nom":"Ordures ménagères","icone":"delete_outline","description":"Enlèvement des ordures ménagères (TEOM ou forfait)","is_active":true,"ordre":6,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":7,"nom":"Ménage ","icone":"cleaning_services","description":"Ménage, nettoyage des couloirs, paliers, etc.","is_active":true,"ordre":7,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":8,"nom":"Gardiennage / Sécurité","icone":"security","description":"Gardien, digicode, interphone, badge d'accès","is_active":true,"ordre":8,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":9,"nom":"Ascenseur","icone":"elevator","description":"Maintenance et utilisation de l'ascenseur","is_active":true,"ordre":9,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":10,"nom":"Assurance copropriété","icone":"verified_user","description":"Quote-part de l'assurance de l'immeuble","is_active":true,"ordre":10,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":13,"nom":"Cave / Cellier","icone":"storage","description":"Accès à une cave ou cellier privatif","is_active":true,"ordre":13,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":14,"nom":"Parking / Box","icone":"local_parking","description":"Place de stationnement ou box inclus","is_active":true,"ordre":14,"created_at":"2026-06-18T16:09:49.385675+00:00"},
 {"id":15,"nom":"Autres charges","icone":"receipt_long","description":"Charges diverses non catégorisées","is_active":true,"ordre":15,"created_at":"2026-06-18T16:09:49.385675+00:00"}
]$j$);

-- ── Sequences ───────────────────────────────────────────────────────────────
select setval(pg_get_serial_sequence('public."User_Types_Reference"', 'id'), (select max(id) from public."User_Types_Reference"));
select setval(pg_get_serial_sequence('public."Permissions_Reference"', 'id'), (select max(id) from public."Permissions_Reference"));
select setval(pg_get_serial_sequence('public."User_Groups"', 'id'), (select max(id) from public."User_Groups"));
select setval(pg_get_serial_sequence('public."Themes_Reference"', 'id'), (select max(id) from public."Themes_Reference"));
select setval(pg_get_serial_sequence('public."Meubles_Reference"', 'id'), (select max(id) from public."Meubles_Reference"));
-- no prod a sequence já está em 16 (uma charge 16 foi criada e apagada)
select setval(pg_get_serial_sequence('public."Charges_Reference"', 'id'), greatest(16, (select max(id) from public."Charges_Reference")));
