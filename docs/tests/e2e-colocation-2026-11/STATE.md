# MODE: IMPLEMENTATION
HEARTBEAT: 2026-11-29T20:47:22+01:00
Branche de travail : fix/e2e-colocation-2026-11 (aucun commit ; baseline des 272 fichiers déjà modifiés dans baseline_numstat.txt / baseline_files.txt)
Plan et source de vérité : docs/tests/e2e-colocation-2026-11/plan.json (statut par item : todo/doing/done). Le gardien QA (qa-gardien) NE doit PAS agir tant que MODE = IMPLEMENTATION.

# STATE — reprise du test E2E « colocation » (lu par la routine de reprise toutes les 30 min)
Dernière mise à jour : 15/11/2026 (soir) — voir LOG.md pour l'historique détaillé.

## Règles permanentes
- Base LOCALE uniquement (127.0.0.1:54321, Mailpit 54324). Jamais `online`/`cloud`. Aucun `supabase db reset`.
- Tester, ne PAS corriger : aucune modification du code, aucun commit/stash. Pas de contournement SQL/code d'un blocage UI sans accord explicite de l'utilisateur.
- Comptes de test : voir BRIEF.md et la mémoire `qa-test-accounts`. App servie sur http://localhost:44785 (python3 -I spa_server.py, scratchpad) ; Supabase Docker + edge-runtime démarrés.
- Agents : types `qa-proprietaire`, `qa-locataire-1`, `qa-locataire-2` (séquentiels, 1 à la fois, RAM limitée). Les sous-agents ne peuvent pas écrire les findings → l'orchestrateur les consigne.
- Rapport final : PT-BR, termes d'UI en français ; + facilité d'usage (notes 1-5), conseils d'utilisabilité, piste de correction par erreur ; benchmark FR (sources web confirmées) ; lister les données de test laissées en base.

## Fait
Phases A, B, B2, B3, B4 (Camille), C1, C2, C3 (Lucas), D1 (Sofia). Findings dans findings-proprietaire.md / findings-locataire1.md / findings-locataire2.md.

## IN_FLIGHT (agent ou tâche en cours — ne PAS en lancer un autre tant qu'une valeur est ici)
aucun

## Prochaines étapes (dans l'ordre)
1. **B5 — Camille signe EN DERNIER le bail de la Chambre Rue (EDL 5)** : agent `qa-proprietaire` (session Camille sur localhost:44785 à rouvrir ; la session a été écrasée par l'activation de Sofia). Observer : confirmation, notification, génération des échéances (chemin `role == 'proprietaire'` → `ensureBailEcheances`). Attendu 13 lignes (dépôt 450 + 12 loyers de 450) ; **risque de 11 loyers (B4-10)**.
2. **Vérification finale en SQL** pour les 2 chambres : EDL privatif finalisé + `locataire_accepte`, 2 signatures de bail, `date_fin_bail − date_debut_bail` = 12 mois, `Recettes` (dépôt + loyers), `est_loue = true`, `signature_audit`. Consigner dans LOG.md.
3. **Blocage chambre 1 (Lucas)** : 0 échéance, aucune voie UI (B4-01/C3-01). NE PAS contourner. Le présenter à l'utilisateur et demander s'il autorise (a) un contournement de test en base locale, ou (b) de laisser en l'état.
4. Écrire le **rapport final** (docs/tests/e2e-colocation-2026-11/RAPPORT.md, PT-BR) : synthèse exécutive, bloquants vs améliorations, côté propriétaire / locataire, facilité d'usage, conseils d'utilisabilité, correctifs proposés par erreur (priorisés), benchmark (Rentila, DossierFacile, Visale, SmartColiving, PAP…), données de test laissées. Le publier en Artifact si utile.
5. Mettre `STATUS: DONE` ci-dessous.

## Avancement (mise à jour)
- Étape 1 (B5) : FAIT — B4-10 confirmé (11 loyers au lieu de 12, ✅ SQL).
- Étape 2 (vérification SQL finale) : FAIT — voir LOG.md.
- Étape 3 (blocage chambre 1) : EN ATTENTE de la décision de l'utilisateur (contournement de test en base locale OU laisser en l'état).
- Étape 4 (rapport final RAPPORT.md, PT-BR) : FAIT (docs/tests/e2e-colocation-2026-11/RAPPORT.md).

STATUS: EN COURS — il ne reste QU'UNE décision de l'utilisateur (étape 3, chambre 1). Rien d'autre à exécuter : le gardien doit répondre « RIEN À FAIRE ».
HEARTBEAT: 2026-11-20T07:46:12+01:00 — vérification UI des corrections I/J (QA Lucas + Camille)
HEARTBEAT: 2026-11-20T07:54:11+01:00 — Camille OK, attente QA Lucas
HEARTBEAT: 2026-11-20T07:57:09+01:00 — vérification I/J terminée ; en attente de décisions utilisateur
HEARTBEAT: 2026-11-20T08:50:04+01:00 — reprise par gatilho : correction des défauts mineurs QA (agent K) ; items restants du plan bloqués par décisions utilisateur
HEARTBEAT: 2026-11-20T09:00:18+01:00 — K commité ; en attente de décisions utilisateur
HEARTBEAT: 2026-11-20T09:49:55+01:00 — reprise gatilho : rebuild web + vérif UI des défauts mineurs (commit 840367d)
HEARTBEAT: 2026-11-20T09:59:04+01:00 — vérif UI défauts mineurs terminée ; en attente de décisions utilisateur
HEARTBEAT: 2026-11-20T10:49:52+01:00 — gatilho : rien d'exécutable sans l'utilisateur (Avenant en Vue détaillée, titre doublé, F4 sortie finalisée, publication Coolify/cloud, polices .ttf/pdf.js, jurist W2-4/W2-5)
HEARTBEAT: 2026-11-20T11:49:52+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T12:49:51+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T13:49:51+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T14:49:51+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T15:49:51+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T16:49:51+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T17:49:50+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T18:49:50+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T19:49:50+01:00 — gatilho : toujours en attente de décisions utilisateur, aucune action exécutable
HEARTBEAT: 2026-11-20T20:01:54+01:00 — CONTINUE utilisateur : redémarrage Supabase local (recovery.html) puis ronde QA Sofia

## LISTE DE TÂCHES DE L'UTILISATEUR — 29/11/2026 (le gardien reprend ici)
1. [FAIT] Analyse juridique → docs/legal/ANALYSE_JURIDIQUE_2026-11.md ; corrections C1 (clause résolutoire 6 semaines) et C2 (commissaire de justice) dans bail_pdf_builder.dart. RESTE : A1/A2 (colocation dans l'acte de caution et art. 7.1), A3 (aviso GLI), M1/M3/M5 (phrases du bail), accord du locataire pour send-quittance, lecture du décret 2015-1437 (A4). Validation jurist toujours requise (W2-4/W2-5).
2. [FAIT] Analyse Postgres pur → docs/infra/POSTGRES_PUR_VS_SUPABASE.md (conclusion : ne pas migrer ; Docker Desktop = ~4,3 Go de RAM hôte).
3. [FAIT sauf sélecteur PDF] F7 DossierFacile : type `dossierfacile_pdf` + carte « Importer mon DossierFacile » (migration 20261129000100 LOCAL), suite 1612 OK. BLOQUÉ : `file_selector` à autoriser par l'utilisateur ; Connect OAuth impossible sans charte/PAS/credentials.
4. [FAIT] Veilleur de continuité : cron 13,43 * * * * (session seulement, expire à 30 jours).
5. [FAIT] Navigateur Chrome connecté (groupe d'onglets créé).
6. [FAIT] qa-usabilite-chrono (A 2 min 36 s, B 5 min 21 s) et qa-correcteur (adresse bail + BAN ; suite 1634 OK) terminés le 29/11 ; rapport de l'application : docs/RELATORIO_APLICACAO_2026-11-29.md. [FAIT] Agents : .claude/agents/qa-usabilite-chrono.md et qa-correcteur.md. À LANCER (un seul à la fois, après F7) : qa-correcteur puis qa-usabilite-chrono (rebuild web avant).
7. [FAIT] RAM : scripts/supabase_light.sh (1 544 → 849 Mio). Docker : images inutiles supprimées ; mongodb / volumes orphelins en attente de décision de l'utilisateur ; plafonner/retirer Docker Desktop en attente de décision.
8. [FAIT] Rapport de l'application. EN ATTENTE de l'utilisateur : Mongo/volumes, Docker Desktop (2 Go ou natif), file_selector, décisions produit, relecture juriste, commit de la branche.

## TRANSITION DOCKER / POSTGRES — décisions de l'utilisateur du 29/11/2026
- FAIT : segredos auditados (nenhum real vazado ; senhas QA movidas para .env, script lê de .env ; .env.example versionável) ; mongodb + imagem + volume + 6 volumes órfãos APAGADOS ; file_selector ativado (seletor de PDF DossierFacile) ; backup ~/backups/habitafrance/db-20261129-2046.dump ; scripts/docker_native_setup.sh + docs/infra/DOCKER_NATIF.md ; agente .claude/agents/senior-database.md.
- EM ESPERA DO USUÁRIO : rodar `sudo bash scripts/docker_native_setup.sh`, depois `newgrp docker && docker context use default && systemctl --user stop docker-desktop`.
- DEPOIS : `scripts/supabase_light.sh` + seed QA (`.env`) ; o vigia lança `senior-database` (FASE 1 = estudo, aguarda decisão A hybride / B Postgres+API maison).
- FINAL (pedido do usuário) : re-executar os agentes QA e publicar o RELATÓRIO COMPLETO (rapport.html → Artifact) como antes.
- ALERTA : senhas QA antigas ainda no histórico git local (commit 475a6cb, NÃO enviado ao remoto) → rotacionar ao recriar a base ; reescrever o histórico só com aval do usuário.
