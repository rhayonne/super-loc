-- Test rejouable : coffre-fort de documents du locataire (F1).
-- Migration testée : 20261117000300_coffre_documents.sql
--
-- Usage (base LOCALE uniquement) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 \
--     < backend/supabase/tests/coffre_documents_rls.sql
-- Transaction annulée (ROLLBACK) : rien n'est conservé. Comptes QA requis :
-- camille.dubois.qa (bailleur), lucas.martin.qa / sofia.bernard.qa (locataires,
-- EDL d'entrée individuels signés ids 4 et 5 dans la base QA), qa-admin (super admin).
begin;

do $$
declare
  v_cam uuid; v_luc uuid; v_sof uuid; v_adm uuid;
  v_edl_luc bigint; v_edl_sof bigint; v_imm bigint; v_cham bigint;
  v_new bigint; v_sortie bigint; v_loc bigint; v_garant_sof int;
  c int; failures text[] := '{}';
  p_luc text; p_sof text;
begin
  select id into v_cam from public."Users_Client" where email='camille.dubois.qa@habitafrance.local';
  select id into v_luc from public."Users_Client" where email='lucas.martin.qa@habitafrance.local';
  select id into v_sof from public."Users_Client" where email='sofia.bernard.qa@habitafrance.local';
  select id into v_adm from public."Users_Client" where email='qa-admin@habitafrance.local';
  if v_cam is null or v_luc is null or v_sof is null or v_adm is null then
    raise exception 'Comptes QA introuvables'; end if;
  select id, immeuble_id, chambre_id into v_edl_luc, v_imm, v_cham from public.etat_de_lieux
   where locataire_id=v_luc and type_edl='entree' and partie='privative' and proprietaire_id=v_cam order by id limit 1;
  select id into v_edl_sof from public.etat_de_lieux
   where locataire_id=v_sof and type_edl='entree' and partie='privative' and proprietaire_id=v_cam order by id limit 1;
  if v_edl_luc is null or v_edl_sof is null then raise exception 'EDL d''entrée QA introuvables'; end if;
  if not exists (select 1 from public.signature_audit where etat_de_lieux_id=v_edl_luc and role='locataire' and signer_id=v_luc)
     or not exists (select 1 from public.signature_audit where etat_de_lieux_id=v_edl_sof and role='locataire' and signer_id=v_sof) then
    raise exception 'signature_audit locataire manquant dans la base QA'; end if;

  p_luc := 'coffre/' || v_luc || '/t1.png';
  p_sof := 'coffre/' || v_sof || '/t1.png';

  -- T0 : privilèges
  if has_table_privilege('anon','public."Documents_Locataire"','select') then failures := array_append(failures, ('T0a anon lit la table')::text);end if;
  if has_function_privilege('anon','public.can_read_locataire_document(uuid)','execute') then failures := array_append(failures, ('T0b anon exécute la fonction')::text);end if;

  -- Fixtures (postgres, hors RLS)
  insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
    values (v_luc,'piece_identite','id-lucas.png',p_luc,'image/png',1000),
           (v_sof,'piece_identite','id-sofia.png',p_sof,'image/png',1000);
  insert into storage.objects(bucket_id,name) values ('documents',p_luc),('documents',p_sof);
  insert into public."Garants"(locataire_id,nom) values (v_sof,'Garant QA Sofia') returning id into v_garant_sof;

  ------------------------------------------------------------ (b) isolement entre locataires
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire";
  if c <> 1 then failures := array_append(failures, (format('T1a lucas voit %s documents (attendu 1)', c))::text);end if;
  select count(*) into c from public."Documents_Locataire" where owner_id = v_sof;
  if c <> 0 then failures := array_append(failures, ('T1b lucas voit un document de sofia')::text);end if;
  select count(*) into c from storage.objects where bucket_id='documents' and name like 'coffre/%';
  if c <> 1 then failures := array_append(failures, (format('T1c lucas voit %s fichiers coffre (attendu 1)', c))::text);end if;
  select count(*) into c from storage.objects where name = p_sof;
  if c <> 0 then failures := array_append(failures, ('T1d lucas lit le fichier de sofia')::text);end if;
  -- écrire pour sofia
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_sof,'rib','x.png','coffre/'||v_sof||'/x.png','image/png',10);
    failures := array_append(failures, ('T1e lucas insère pour sofia')::text);exception when others then null; end;
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,'rib','x.png',p_sof,'image/png',10);
    failures := array_append(failures, ('T1f lucas pointe vers le fichier de sofia')::text);exception when others then null; end;
  begin insert into storage.objects(bucket_id,name) values ('documents','coffre/'||v_sof||'/hack.png');
    failures := array_append(failures, ('T1g lucas écrit dans le dossier de sofia')::text);exception when others then null; end;
  update public."Documents_Locataire" set nom_fichier='pwn' where owner_id=v_sof;
  get diagnostics c = row_count;
  if c <> 0 then failures := array_append(failures, ('T1h lucas modifie sofia')::text);end if;
  delete from public."Documents_Locataire" where owner_id=v_sof;
  get diagnostics c = row_count;
  if c <> 0 then failures := array_append(failures, ('T1i lucas supprime sofia')::text);end if;
  -- garant d'un autre locataire
  begin insert into public."Documents_Locataire"(owner_id,garant_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,v_garant_sof,'garant_piece_identite','g.png','coffre/'||v_luc||'/g.png','image/png',10);
    failures := array_append(failures, ('T1j lucas rattache un document au garant de sofia')::text);exception when others then null; end;
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,'garant_piece_identite','g.png','coffre/'||v_luc||'/g2.png','image/png',10);
    failures := array_append(failures, ('T1k document de garant sans garant')::text);exception when others then null; end;
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,'rib','x.exe','coffre/'||v_luc||'/x.exe','application/x-msdownload',10);
    failures := array_append(failures, ('T1l mime refusé non rejeté')::text);exception when others then null; end;
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,'rib','big.pdf','coffre/'||v_luc||'/big.pdf','application/pdf',20000000);
    failures := array_append(failures, ('T1m taille > 10 Mo non rejetée')::text);exception when others then null; end;
  -- le dono écrit et remplace (type « un seul fichier » → l'ancien passe inactif)
  insert into public."Documents_Locataire"(type_code,nom_fichier,storage_path,mime,taille)
    values ('piece_identite','id2.pdf','coffre/'||v_luc||'/t2.pdf','application/pdf',2000);
  select count(*) into c from public."Documents_Locataire" where actif and type_code='piece_identite';
  if c <> 1 then failures := array_append(failures, (format('T1n remplacement : %s actifs (attendu 1)', c))::text);end if;
  select count(*) into c from public."Documents_Locataire" where not actif;
  if c <> 1 then failures := array_append(failures, ('T1o ancien document non désactivé')::text);end if;
  reset role;
  insert into storage.objects(bucket_id,name) values ('documents','coffre/'||v_luc||'/t2.pdf');

  perform set_config('request.jwt.claims', json_build_object('sub',v_sof,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire";
  if c <> 1 then failures := array_append(failures, (format('T2a sofia voit %s documents', c))::text);end if;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc;
  if c <> 0 then failures := array_append(failures, ('T2b sofia voit lucas')::text);end if;
  reset role;

  ------------------------------------------------------------ (c) bailleur lié : lecture seule
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc and actif;
  if c <> 1 then failures := array_append(failures, (format('T3a camille voit %s docs actifs de lucas (attendu 1)', c))::text);end if;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc and not actif;
  if c <> 0 then failures := array_append(failures, ('T3b camille voit un document remplacé')::text);end if;
  select count(*) into c from storage.objects where name = 'coffre/'||v_luc||'/t2.pdf';
  if c <> 1 then failures := array_append(failures, ('T3c camille ne lit pas le fichier actif de lucas')::text);end if;
  select count(*) into c from storage.objects where name = p_sof;
  if c <> 1 then failures := array_append(failures, ('T3d camille ne lit pas le fichier de sofia (EDL signé)')::text);end if;
  begin insert into public."Documents_Locataire"(owner_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,'rib','x.png','coffre/'||v_luc||'/c.png','image/png',10);
    failures := array_append(failures, ('T3e camille écrit dans le coffre de lucas')::text);exception when others then null; end;
  update public."Documents_Locataire" set nom_fichier='pwn' where owner_id=v_luc;
  get diagnostics c = row_count;
  if c <> 0 then failures := array_append(failures, ('T3f camille modifie un document')::text);end if;
  delete from public."Documents_Locataire" where owner_id=v_luc;
  get diagnostics c = row_count;
  if c <> 0 then failures := array_append(failures, ('T3g camille supprime un document')::text);end if;
  begin insert into storage.objects(bucket_id,name) values ('documents','coffre/'||v_luc||'/c.png');
    failures := array_append(failures, ('T3h camille écrit un fichier dans le coffre')::text);exception when others then null; end;
  reset role;
  -- le fichier remplacé (inactif) n'est pas lisible par le bailleur
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from storage.objects where name = p_luc;
  if c <> 0 then failures := array_append(failures, ('T3i fichier inactif encore lisible par le bailleur')::text);end if;
  reset role;

  ------------------------------------------------------------ non-bailleurs et super admin
  perform set_config('request.jwt.claims', json_build_object('sub',v_adm,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire";
  if c <> 0 then failures := array_append(failures, (format('T4a super admin voit %s documents', c))::text);end if;
  select count(*) into c from storage.objects where bucket_id='documents' and name like 'coffre/%';
  if c <> 0 then failures := array_append(failures, ('T4b super admin voit des fichiers du coffre')::text);end if;
  reset role;

  set local role anon;
  begin perform count(*) from public."Documents_Locataire";
    failures := array_append(failures, ('T5a anon lit la table')::text);exception when insufficient_privilege then null; end;
  select count(*) into c from storage.objects where bucket_id='documents' and name like 'coffre/%';
  if c <> 0 then failures := array_append(failures, ('T5b anon voit le storage')::text);end if;
  reset role;

  ------------------------------------------------------------ (d) cycle de vie
  -- T6 anti-moisson : EDL sans acte du locataire → rien. (on retire la signature de sofia)
  delete from public.signature_audit where etat_de_lieux_id=v_edl_sof and signer_id=v_sof;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_sof;
  if c <> 0 then failures := array_append(failures, ('T6a bailleur lit sans signature du locataire')::text);end if;
  reset role;

  -- T7 sortie FINALISÉE de l'entrée de lucas → accès perdu ; entrée du collectif
  -- (lucas y est preneur) ne ré-ouvre rien.
  insert into public.etat_de_lieux(proprietaire_id,locataire_id,immeuble_id,chambre_id,type_bail,type_edl,partie,date_etat_lieux,situation,edl_entree_id)
    values (v_cam,v_luc,v_imm,v_cham,'individuel','sortie','privative',current_date,'en_cours',v_edl_luc) returning id into v_sortie;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc;
  if c <> 1 then failures := array_append(failures, (format('T7a sortie en cours : %s docs (attendu 1, contrat toujours actif)', c))::text);end if;
  reset role;
  update public.etat_de_lieux set situation='finalise' where id=v_sortie;
  -- collectif (id de l'EDL commune individuel) signé par lucas : ne doit PAS rouvrir l'accès
  insert into public.signature_audit(etat_de_lieux_id,document_type,role,signer_id,document_hash)
    select e.id,'edl','locataire',v_luc,'h' from public.etat_de_lieux e
     where e.proprietaire_id=v_cam and e.partie='commune' and e.type_bail='individuel' and e.type_edl='entree' limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc;
  if c <> 0 then failures := array_append(failures, (format('T7b sortie finalisée : camille voit encore %s docs', c))::text);end if;
  select count(*) into c from storage.objects where name = p_luc or name like 'coffre/'||v_luc||'/%';
  if c <> 0 then failures := array_append(failures, ('T7c sortie finalisée : fichiers encore lisibles')::text);end if;
  reset role;
  -- le locataire garde ses documents
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where actif;
  if c <> 1 then failures := array_append(failures, ('T7d lucas perd ses documents')::text);end if;
  reset role;

  -- T8 nouveau contrat (nouvelle entrée signée) → l'accès revient
  insert into public.etat_de_lieux(proprietaire_id,locataire_id,immeuble_id,chambre_id,type_bail,type_edl,partie,date_etat_lieux,situation)
    values (v_cam,v_luc,v_imm,v_cham,'individuel','entree','privative',current_date,'finalise') returning id into v_new;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc;
  if c <> 0 then failures := array_append(failures, ('T8a nouvelle entrée non signée ouvre l''accès')::text);end if;
  reset role;
  insert into public.signature_audit(etat_de_lieux_id,document_type,role,signer_id,document_hash)
    values (v_new,'edl','locataire',v_luc,'h2');
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc and actif;
  if c <> 1 then failures := array_append(failures, (format('T8b nouveau contrat signé : %s docs (attendu 1)', c))::text);end if;
  reset role;

  -- T9 EDL désactivé (soft-delete) → plus d'accès
  update public.etat_de_lieux set actif=false where id=v_new;
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_luc;
  if c <> 0 then failures := array_append(failures, ('T9 EDL inactif donne accès')::text);end if;
  reset role;

  -- T10 bail LOCATION : seul le preneur de la commune relie ; sortie finalisée coupe.
  insert into public.etat_de_lieux(proprietaire_id,locataire_id,immeuble_id,type_bail,type_edl,partie,date_etat_lieux,situation)
    values (v_cam,null,v_imm,'location','entree','commune',current_date,'finalise') returning id into v_loc;
  insert into public.etat_de_lieux_preneurs(etat_de_lieux_id,locataire_id,nom,adresse,ordre)
    values (v_loc,v_sof,'Sofia','',1);
  insert into public.signature_audit(etat_de_lieux_id,document_type,role,signer_id,document_hash)
    values (v_loc,'edl','locataire',v_sof,'h3');
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_sof;
  if c <> 1 then failures := array_append(failures, (format('T10a bail location : %s docs de sofia (attendu 1)', c))::text);end if;
  reset role;
  insert into public.etat_de_lieux(proprietaire_id,locataire_id,immeuble_id,type_bail,type_edl,partie,date_etat_lieux,situation,edl_entree_id)
    values (v_cam,null,v_imm,'location','sortie','commune',current_date,'finalise',v_loc);
  perform set_config('request.jwt.claims', json_build_object('sub',v_cam,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where owner_id=v_sof;
  if c <> 0 then failures := array_append(failures, ('T10b bail location : sortie finalisée n''a pas coupé')::text);end if;
  reset role;

  ------------------------------------------------------------ (k) type DossierFacile (F7)
  -- Migration 20261129000100 : PDF « dossier complet » = un type locataire comme
  -- les autres (un seul fichier, jamais rattaché à un garant, isolé entre locataires).
  select count(*) into c from public."Document_Types_Reference"
   where code='dossierfacile_pdf' and categorie='locataire' and multiple=false and is_active;
  if c <> 1 then failures := array_append(failures, ('T11a type dossierfacile_pdf absent/incorrect')::text);end if;
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  insert into public."Documents_Locataire"(type_code,nom_fichier,storage_path,mime,taille)
    values ('dossierfacile_pdf','dossier1.pdf','coffre/'||v_luc||'/df1.pdf','application/pdf',3000);
  insert into public."Documents_Locataire"(type_code,nom_fichier,storage_path,mime,taille)
    values ('dossierfacile_pdf','dossier2.pdf','coffre/'||v_luc||'/df2.pdf','application/pdf',3000);
  select count(*) into c from public."Documents_Locataire" where type_code='dossierfacile_pdf' and actif;
  if c <> 1 then failures := array_append(failures, (format('T11b remplacement : %s actifs (attendu 1)', c))::text);end if;
  select count(*) into c from public."Documents_Locataire" where type_code='dossierfacile_pdf' and not actif;
  if c <> 1 then failures := array_append(failures, ('T11c ancien dossierfacile_pdf non désactivé')::text);end if;
  reset role;
  -- jamais rattaché à un garant (même au garant de SON propriétaire)
  insert into public."Garants"(locataire_id,nom) values (v_luc,'Garant QA Lucas') returning id into v_garant_sof;
  perform set_config('request.jwt.claims', json_build_object('sub',v_luc,'role','authenticated')::text, true);
  set local role authenticated;
  begin insert into public."Documents_Locataire"(owner_id,garant_id,type_code,nom_fichier,storage_path,mime,taille)
        values (v_luc,v_garant_sof,'dossierfacile_pdf','g.pdf','coffre/'||v_luc||'/dfg.pdf','application/pdf',10);
    failures := array_append(failures, ('T11d dossierfacile_pdf rattaché à un garant')::text);exception when others then null; end;
  reset role;
  -- isolement : sofia ne voit pas le PDF de lucas
  perform set_config('request.jwt.claims', json_build_object('sub',v_sof,'role','authenticated')::text, true);
  set local role authenticated;
  select count(*) into c from public."Documents_Locataire" where type_code='dossierfacile_pdf';
  if c <> 0 then failures := array_append(failures, ('T11e sofia voit le dossierfacile_pdf de lucas')::text);end if;
  reset role;

  if array_length(failures,1) > 0 then
    raise exception E'ÉCHECS (%):\n%', array_length(failures,1), array_to_string(failures, E'\n');
  end if;
  raise notice 'coffre_documents_rls : TOUS LES TESTS PASSENT';
end $$;

rollback;
