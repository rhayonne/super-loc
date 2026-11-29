-- Test rejouable : candidature avec dossier partagé (F2).
-- Migration testée : 20261117000600_candidature_dossier.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/candidature_dossier_rls.sql
-- Transaction annulée (ROLLBACK). Comptes QA : camille (bailleur), lucas / sofia
-- (locataires), qa-admin (super admin), qa-jetable-w2 (2e bailleur d'un immeuble
-- créé dans la transaction). La voie F1 (EDL d'entrée signé) est NEUTRALISÉE au
-- début (EDL de camille désactivés, annulé au ROLLBACK) pour ne tester QUE F2.
begin;

do $$
declare
  v_cam uuid; v_luc uuid; v_sof uuid; v_adm uuid; v_oth uuid;
  v_imm bigint; v_cham bigint; v_imm2 bigint;
  d_luc bigint; d_sof bigint; d_oth bigint;
  doc_l1 bigint; doc_l2 bigint; doc_s1 bigint; doc_o bigint;
  cd_l1 bigint; cd_l2 bigint;
  p_l1 text; p_l2 text; p_s1 text; p_o text;
  c int; failures text[] := '{}'; body text;
begin
  select id into v_cam from public."Users_Client" where email='camille.dubois.qa@habitafrance.local';
  select id into v_luc from public."Users_Client" where email='lucas.martin.qa@habitafrance.local';
  select id into v_sof from public."Users_Client" where email='sofia.bernard.qa@habitafrance.local';
  select id into v_adm from public."Users_Client" where email='qa-admin@habitafrance.local';
  select id into v_oth from public."Users_Client" where email='qa-jetable-w2@habitafrance.local';
  if v_cam is null or v_luc is null or v_sof is null or v_adm is null or v_oth is null then
    raise exception 'Comptes QA introuvables'; end if;
  select i.id, c.id into v_imm, v_cham from public."Immeubles" i
    join public."Chambres" c on c.immeuble_id = i.id where i.owner_id = v_cam order by c.id limit 1;

  -- Neutralise la voie F1 (contrat signé) : rolled back.
  update public.etat_de_lieux set actif = false where proprietaire_id = v_cam;

  -- 2e bailleur + immeuble (autre propriétaire)
  insert into public."Immeubles"(owner_id, name, type_id) values (v_oth, 'Immeuble Autre QA', (select type_id from public."Immeubles" where id = v_imm)) returning id into v_imm2;

  -- Fixtures (postgres, hors RLS)
  insert into public."Demandes_Contact"(locataire_id, immeuble_id, chambre_id) values (v_luc, v_imm, v_cham) returning id into d_luc;
  insert into public."Demandes_Contact"(locataire_id, immeuble_id, chambre_id) values (v_sof, v_imm, v_cham) returning id into d_sof;
  insert into public."Demandes_Contact"(locataire_id, immeuble_id) values (v_sof, v_imm2) returning id into d_oth;

  p_l1 := 'coffre/'||v_luc||'/c1.png'; p_l2 := 'coffre/'||v_luc||'/c2.png';
  p_s1 := 'coffre/'||v_sof||'/c1.png'; p_o  := 'coffre/'||v_sof||'/c3.png';
  insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
    values (v_luc,'piece_identite','id.png',p_l1,'image/png',100) returning id into doc_l1;
  insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
    values (v_luc,'rib','rib.png',p_l2,'image/png',100) returning id into doc_l2;
  insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
    values (v_sof,'piece_identite','id-s.png',p_s1,'image/png',100) returning id into doc_s1;
  insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
    values (v_sof,'rib','rib-s.png',p_o,'image/png',100) returning id into doc_o;
  insert into storage.objects(bucket_id,name) values ('documents',p_l1),('documents',p_l2),('documents',p_s1),('documents',p_o);

  -- T0 : privilèges
  if has_table_privilege('anon','public."Candidature_Documents"','select') then failures := failures || 'T0a anon lit la table'; end if;
  if has_function_privilege('anon','public.can_read_candidature_document(bigint)','execute') then failures := failures || 'T0b anon exécute la fonction'; end if;
  if has_function_privilege('anon','public.can_read_candidature_demande(bigint)','execute') then failures := failures || 'T0c anon exécute la fonction demande'; end if;

  -- T1 : SANS consentement, le bailleur lit 0 (F1 neutralisée)
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id in (v_luc, v_sof);
  if c <> 0 then failures := failures || format('T1a sans consentement : %s documents lus', c); end if;
  select count(*) into c from public."Candidature_Documents";
  if c <> 0 then failures := failures || 'T1b lignes visibles sans consentement'; end if;
  select count(*) into c from storage.objects where bucket_id='documents' and name like 'coffre/%';
  if c <> 0 then failures := failures || format('T1c %s fichiers lus sans consentement', c); end if;
  reset role;

  -- T2 : Lucas consent pour UN document (id), pas pour le RIB
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  insert into public."Candidature_Documents"(demande_id, document_id) values (d_luc, doc_l1) returning id into cd_l1;
  -- garde : document d'un autre locataire
  begin insert into public."Candidature_Documents"(demande_id, document_id) values (d_luc, doc_s1);
    failures := failures || 'T2a lucas partage le document de sofia'; exception when others then null; end;
  -- garde : demande d'un autre locataire
  begin insert into public."Candidature_Documents"(demande_id, document_id) values (d_sof, doc_l2);
    failures := failures || 'T2b lucas partage sur la demande de sofia'; exception when others then null; end;
  -- lucas ne voit pas les lignes de sofia
  select count(*) into c from public."Candidature_Documents" where demande_id = d_sof;
  if c <> 0 then failures := failures || 'T2c lucas voit les lignes de sofia'; end if;
  reset role;

  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id in (v_luc, v_sof);
  if c <> 1 then failures := failures || format('T2d bailleur lit %s documents (attendu 1)', c); end if;
  select count(*) into c from public."Documents_Locataire" where id = doc_l1;
  if c <> 1 then failures := failures || 'T2e document partagé illisible'; end if;
  select count(*) into c from public."Documents_Locataire" where id = doc_l2;
  if c <> 0 then failures := failures || 'T2f document NON partagé lisible'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 1 then failures := failures || 'T2g fichier partagé illisible (storage)'; end if;
  select count(*) into c from storage.objects where name = p_l2;
  if c <> 0 then failures := failures || 'T2h fichier non partagé lisible (storage)'; end if;
  select count(*) into c from storage.objects where name in (p_s1, p_o);
  if c <> 0 then failures := failures || 'T2i fichiers de sofia lisibles (storage)'; end if;
  -- lecture seule : aucune écriture
  begin insert into public."Candidature_Documents"(demande_id, document_id) values (d_luc, doc_l2);
    failures := failures || 'T2j bailleur insère un consentement'; exception when others then null; end;
  update public."Candidature_Documents" set revoked_at = null where id = cd_l1;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || 'T2k bailleur modifie un consentement'; end if;
  begin delete from public."Candidature_Documents" where id = cd_l1;
    get diagnostics c = row_count;
    if c <> 0 then failures := failures || 'T2l bailleur supprime un consentement'; end if;
  exception when insufficient_privilege then null; end;
  update public."Documents_Locataire" set nom_fichier='pwn' where id = doc_l1;
  get diagnostics c = row_count;
  if c <> 0 then failures := failures || 'T2m bailleur modifie un document'; end if;
  reset role;

  -- T3 : les autres n'y ont pas accès (autre bailleur, sofia, super admin, anon)
  perform set_config('request.jwt.claims', json_build_object('sub',v_oth,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T3a bailleur d''un AUTRE immeuble lit'; end if;
  select count(*) into c from public."Candidature_Documents";
  if c <> 0 then failures := failures || 'T3b autre bailleur voit les consentements'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T3c autre bailleur lit le fichier'; end if;
  reset role;

  perform set_config('request.jwt.claims', json_build_object('sub',v_sof,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T3d sofia lit les documents de lucas'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T3e sofia lit le fichier de lucas'; end if;
  reset role;

  perform set_config('request.jwt.claims', json_build_object('sub',v_adm,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || format('T3f super admin lit %s documents', c); end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T3g super admin lit le fichier'; end if;
  reset role;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform count(*) from public."Candidature_Documents"; failures := failures || 'T3h anon lit la table';
  exception when insufficient_privilege then null; end;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T3i anon lit le fichier'; end if;
  reset role;

  -- T4 : le consentement est limité à CETTE demande : sofia candidate chez un
  -- AUTRE bailleur → camille ne voit rien de ça, l'autre bailleur voit seulement ça.
  perform set_config('request.jwt.claims', json_build_object('sub',v_sof,'role','authenticated')::text, true);
  set local role authenticated;
  insert into public."Candidature_Documents"(demande_id, document_id) values (d_oth, doc_o);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_sof;
  if c <> 0 then failures := failures || 'T4a camille lit un document partagé à un AUTRE bailleur'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',v_oth,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_sof;
  if c <> 1 then failures := failures || format('T4b autre bailleur lit %s documents de sofia (attendu 1)', c); end if;
  select count(*) into c from public."Documents_Locataire" where id = doc_s1;
  if c <> 0 then failures := failures || 'T4c autre bailleur lit un document non coché'; end if;
  reset role;

  -- T5 : demande IGNORÉE → coupure immédiate ; remise en traitement → rouvre
  update public."Demandes_Contact" set statut = 'ignore' where id = d_luc;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T5a demande ignorée : accès maintenu'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T5b demande ignorée : fichier lisible'; end if;
  select count(*) into c from public."Candidature_Documents";
  if c <> 0 then failures := failures || 'T5c demande ignorée : consentement visible'; end if;
  reset role;
  update public."Demandes_Contact" set statut = 'nouveau' where id = d_luc;

  -- T6 : demande sans immeuble → 0 (immeuble_id null)
  perform set_config('request.jwt.claims', '', true);
  update public."Demandes_Contact" set immeuble_id = null where id = d_luc;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T6 immeuble null : accès'; end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public."Demandes_Contact" set immeuble_id = v_imm where id = d_luc;

  -- T7 : document REMPLACÉ (actif=false) → plus lisible
  update public."Documents_Locataire" set actif = false where id = doc_l1;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T7a document remplacé lisible'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T7b fichier remplacé lisible'; end if;
  reset role;
  update public."Documents_Locataire" set actif = true where id = doc_l1;

  -- T8 : RÉVOCATION par le locataire → coupe ; horodatage serveur ; re-partage OK
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  update public."Candidature_Documents" set revoked_at = now() where id = cd_l1;
  get diagnostics c = row_count;
  if c <> 1 then failures := failures || 'T8a lucas ne peut pas révoquer'; end if;
  begin update public."Candidature_Documents" set document_id = doc_l2 where id = cd_l1;
    failures := failures || 'T8b changement de document autorisé'; exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 0 then failures := failures || 'T8c révocation : accès maintenu'; end if;
  select count(*) into c from storage.objects where name = p_l1;
  if c <> 0 then failures := failures || 'T8d révocation : fichier lisible'; end if;
  reset role;
  -- re-consentement
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  update public."Candidature_Documents" set revoked_at = null where id = cd_l1;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_luc;
  if c <> 1 then failures := failures || 'T8e re-consentement : pas rouvert'; end if;
  reset role;

  -- T9 : notification — mention du nombre, sans nom de document
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  perform public.notify_nouvelle_demande(d_luc);
  reset role;
  select n.body into body from public."Notifications" n where n.demande_id = d_luc order by n.id desc limit 1;
  if body is null or body not like '%Dossier partagé : 1 document%' then
    failures := failures || ('T9a notification sans mention : ' || coalesce(body,'<null>')); end if;
  if body ilike '%identit%' or body ilike '%rib%' then failures := failures || 'T9b type de document dans la notification'; end if;

  -- T10 : alien — un locataire ne peut pas notifier pour une autre demande
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  begin perform public.notify_nouvelle_demande(d_sof);
    failures := failures || 'T10 notify pour la demande d''autrui'; exception when others then null; end;
  reset role;

  if array_length(failures,1) > 0 then
    raise exception E'ÉCHECS (%):\n%', array_length(failures,1), array_to_string(failures, E'\n');
  end if;
  raise notice 'candidature_dossier_rls : TOUS LES TESTS PASSENT';
end $$;

rollback;
