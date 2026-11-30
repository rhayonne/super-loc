# MODE: IMPLEMENTATION
HEARTBEAT: 2026-11-30T18:26:39+01:00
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

## ATUALIZAÇÃO 2026-11-29T21:20:21+01:00 — commits, push e migração
- FEITO : commit urgente cc9bdc3 (senhas QA → .env) ; histórico local REESCRITO (0 ocorrências das senhas) ; 5 commits temáticos ; `git push origin HEAD:dev` OK (082e8a0 → a552c97). Inventário /home/rhay/GitHub/inventaire.html atualizado (+4 contas QA ; backup .bak-20261129).
- DECIDIDO PELO USUÁRIO : **main (prod) SEGURADO** até as 16 migrations serem aplicadas na base cloud (deploy.yml publica automaticamente com DB_TARGET=cloud). Depois : bump 1.14.0 + changelog (regra 14) + push main. NUNCA empurrar main sem novo aval.
- DECIDIDO : Postgres FULL (arquitetura B : hash + endpoint de auth). Agente senior-database FASE 1 (estudo → docs/infra/MIGRATION_POSTGRES.md) lançado ; fases seguintes só com decisão do usuário.
- AINDA EM ESPERA DO USUÁRIO : `sudo bash /home/rhay/GitHub/la_coloc/lacoloc_front/scripts/docker_native_setup.sh` (caminho ABSOLU) + nova sessão + `docker context use default`. Docker Desktop JÁ parado (base local fora do ar ; backup ~/backups/habitafrance/db-20261129-2046.dump).
- ATENÇÃO SEGURANÇA : refs locais ainda guardam as senhas antigas (branch backup/pre-purge-20261129 e refs/original/*) — a limpeza foi bloqueada ; NUNCA `git push --all/--mirror`. Comando de limpeza para o usuário : `git branch -D backup/pre-purge-20261129; git for-each-ref --format='%(refname)' refs/original | xargs -r -n1 git update-ref -d; git reflog expire --expire=now --all; git gc --prune=now`.
- PENDENTE : Théo Test (e-mail não documentado) fora do inventário ; quando a base nativa existir, rotacionar as senhas QA e atualizar .claude/agents/qa-*.md.

## ATUALIZAÇÃO 2026-11-29T21:25:46+01:00 — Docker NATIVO ATIVO
- FEITO : docker-ce 29.10.1 instalado (sudo do usuário) ; contexto `default` ; Docker Desktop parado ; limpeza git do usuário OK (0 refs de backup, 0 stashes). Supabase leve no moteur nativo em 62 s : 8 conteneurs, 809 MiB, 54 tabelas, RLS 54/54, 150 migrations, contas QA recriadas (4). Base NOVA : 0 immeubles (dados antigos só no dump ~/backups/habitafrance/).
- ATENÇÃO : o grupo docker só vale em NOVAS sessões do usuário ; nesta sessão usar `sg docker -c "..."`. Imagens baixadas de novo (o moteur nativo não vê as da VM).
- senior-database FASE 1 CONCLUÍDA → docs/infra/MIGRATION_POSTGRES.md (recomenda B-compat : serviço Deno + PostgREST mantido + supabase_flutter mantido ; ~32–41 d). AGUARDA 9 decisões do usuário antes da Fase 2.
- A FAZER depois : rebuild web (o servidor :44785 serve um build anterior às correções de endereço) → re-executar agentes QA → RELATÓRIO COMPLETO (rapport.html → Artifact).

## SUPERVISÃO 2026-11-29T21:49:50+01:00
- Docker nativo ATIVO (ctx=default), qemu=0, RAM usada ≈ 6,0 Gi. Supabase : 54 tabelas, RLS 54/54 ; sandbox PG (habitafrance_pg_db) : 54 tabelas ; backup .dump presente.
- Segurança : nenhum .env rastreado, 0 senhas no histórico, 0 valores secretos em arquivos versionáveis (único casamento = PG_PROJECT, nome de projeto, não secreto).
- Fase 2 (E0+E1) CONCLUÍDA, 7 arquivos ainda SEM commit (infra/docker-compose.pg.yml, docker/, scripts/pg/, MIGRATION_POSTGRES.md, .env.example…).
- Nenhum agente ativo. AGUARDA o usuário : (1) recriar o volume do sandbox, (2) Garage como S3, (3) shim pg_cron até E10, (4) iniciar E2. Sem resposta → NÃO lançar E2.
- Remote Control parece ATIVO (a sessão aparece renomeada e com pares listados).

## 2026-11-29T22:28:50+01:00 — AUTORIZAÇÃO « FAÇA TUDO » (migração Postgres full)
- Docker Desktop DESINSTALADO pelo usuário (pacote e ~/.docker/desktop removidos). Moteur nativo OK.
- Respostas às 4 perguntas da Fase 2 : SIM (recriar volume do sandbox habitafrance-pg ; Garage como S3 ; shim pg_cron até E10 ; iniciar E2).
- E2+E3 em curso (senior-database) : schema app_auth + testes adversos T1–T9/T15 ; serviço api Deno (signup/token/logout/user/recover/redeem/password-change, argon2id, JWT, rate-limit, e-mails Mailpit) + T10–T14/T18/T19.
- O vigia (cron) AVANÇA as etapas E4…E10 sozinho quando nenhum agente está ativo e a etapa anterior está verificada ; PARA e avisa em : corte local E11, Coolify/VPS, push main, apagar volumes Supabase.
- Fase 2 (E0+E1) : arquivos ainda sem commit ; serão commitados com E2/E3 após verificação.

## 2026-11-29T22:32:45+01:00 — MUDANÇA : backend em JAVA + SPRING BOOT (não Deno)
- Decisão do usuário : backend próprio em Java/Spring Boot, no mesmo repo (monorepo, pasta backend/). Substitui GoTrue, as 10 edge functions, Storage e Realtime. PostgREST FICA como API de dados.
- Versões (a confirmar em start.spring.io) : Java 25 LTS ; Spring Boot 4.1.x. Java 27 saiu mas é não-LTS. Host só tem Java 21 → build em Docker.
- Agentes : `senior-database` (SQL : E2, E5) e NOVO `backend-spring` (E3, E4, E8, E9, E10). E3 Deno CANCELADA : o senior-database foi instruído a concluir só a E2 e a documentar o contrato.
- Documento : docs/infra/BACKEND_SPRING.md. Monorepo : SIM (um repo), mas NÃO mover o Flutter para app/ antes do corte E11.
- Cron 1a0c8ddb substituído por um novo condutor (E2→E11 com os agentes certos) com PushNotification nas paradas.

## FRENTE FRONT-END (proposta, a decidir pelo usuário) — docs/infra/FRONT_ARQUITETURA.md
- F1 go_router (rota por tela) já ; F2 repositories+controllers com a E6 ; F3 feature-first + `app/` só após E11. Não iniciar sem o « sim » do usuário.

## REORGANIZACAO MONOREPO frontend/ + backend/ (pedido do usuario, 29/11) - docs/infra/REORGANIZACAO_MONOREPO.md
- SERA FEITA pelo conductor (eu), SEM agente ativo, logo APOS o fim da E2 e ANTES da E3 (git mv: Flutter->frontend/, supabase/->backend/supabase/, docker+scripts pg->infra/; frontend/lib/ por dentro intacto). Verificacao completa antes do commit. Depois backend-spring nasce em backend/api/.
- Decisao de repo: MONOREPO; deploys independentes (Coolify com diretorio base; front no GitHub Pages ou Coolify). Pasta shared/ (2+ features) no front e no back.

## 2026-11-29T22:58:50+01:00 — REORGANIZAÇÃO MONOREPO CONCLUÍDA e E3 LANÇADA
- E2 concluída (senior-database) e commitada (e0cb26c) ; Reorganização monorepo FEITA (commit 550ed96, push dev) : frontend/ backend/supabase infra/ ; scripts/ ficou na raiz. Verificação : analyze limpo, 1634 testes OK, build web OK, Supabase relançado de backend/ (54 tabelas, 4 usuários, 150 migrations), sandbox recriado de infra/ (54 tabelas, RLS 54/54, 8 testes SQL adversos OK), hook reinstalado, git log --follow preservado.
- E3 (backend-spring, Java/Spring Boot, backend/api/, TDD/MVC/OO) EM CURSO. Vigia atualizado (cd frontend; E3→E10).
- Servidor web local : frontend/build/web em :44785.

## 2026-11-30T00:07:18+01:00 — E3 CONCLUÍDA, VERIFICADA E COMMITADA (31bff86)
- backend/api Spring Boot 4.2.0 + Java 25 (Boot 4.2.0 JÁ É GA ; o contrato dizia 4.1.x). Reverificação independente do condutor : `scripts/api/verify.sh` = BUILD SUCCESS, coverage checks OK, ITs sem falha. Agente : JaCoCo 96,4 % (100 % auth), 17 regras ArchUnit, gotrue-dart 14/14, hash bcrypt do dump aceito (4 contas QA 200), argon2id t=4 ~31 ms, RAM JVM ajustada 113 MiB ocioso / 191 sob carga (nativo GraalVM 51 MiB, suíte NÃO validada).
- DECISÕES DO USUÁRIO acumuladas (não bloqueiam E4) : (1) /signup duplicado devolve 422 user_already_exists (enumeração T19) ; (2) janela de reuso do refresh 10 s ; (3) rate limit em memória, instância única ; (4) AUTH_REHASH_ON_LOGIN não implementado ; (5) `apikey` não validado ; (6) argon2 t=4, reavaliar no VPS ; (7) bloqueio de conta 5 falhas/15 min permite DoS de conta ; (8) JVM enxuta vs nativo ; (9) porta publicada = um só balde de rate limit para o host (elevar API_RATELIMIT_* no .env em dev ; atrás de proxy TRUST_PROXY=true).
- IMPACTO E6 : link de e-mail `<base>?ott=&k=` → app chama POST /auth/v1/redeem ; evento passwordRecovery do gotrue-dart deixa de existir ; /password/change devolve o objeto user (§ 8.9 de BACKEND_SPRING.md).
- PRÓXIMO : E4 portar as 10 edge functions (backend-spring).

## 2026-11-30T02:51:38+01:00 — LIMITE de uso (5 h) atingido na E4 ; DECISÕES DO USUÁRIO (30/11)
- E4 (backend-spring) parou por LIMITE às ~02:xx (reset 02:50). Trabalho parcial salvo e revisado (0 segredo, 0 conteúdo suspeito). Retomada via SendMessage ao mesmo agente.
- DECISÕES (AskUserQuestion) : (1) signup duplicado → resposta NEUTRA + confirmação de e-mail ; (2) bloqueio → ATRASO PROGRESSIVO por IP+conta ; (3) JVM enxuta (nativo depois) ; (4) migrations futuras referenciam Users_Client ; (5) CLOUD/main : PULAR a cloud, publicar só no novo backend (main continua segurado) ; (6) go_router (F1) DEPOIS da E6, ANTES da E7 ; (7) jurídico : CORRIGIR AGORA (A1 acte de caution em colocation, A2 solidariedade do bail único, A3 aviso de seguro/GLI), jurista valida depois ; (8) PRODUTO a implementar : « Tout marquer Bon état » no EDL, inventário da chambre no anúncio, endereço do locataire pedido mais cedo, prorata do dépôt e do 1º loyer.
- FILA ATUALIZADA : E4 (+E4b: signup neutro, atraso progressivo) → E5 dados → E6 cliente Flutter → F1 go_router → JURÍDICO (A1–A3) → PRODUTO (4 itens) → E7 QA + relatório completo → E8/E9/E10 → E11 (PARA e avisa).

## 2026-11-30T03:25:11+01:00 — E4 + E4b CONCLUÍDAS, REVERIFICADAS E COMMITADAS (4b2af11)
- 10 funções em POST /functions/v1/<nome> ; sem service_role (SET LOCAL ROLE authenticated somente-leitura + 14 funções app_fn.*) ; /signup neutro + confirmação de e-mail ; atraso progressivo por IP+conta.
- Reverificação do condutor : sandbox RECRIADO DO ZERO com 20-app-fn.sql (54 tabelas, RLS 54, 150 migrations) ; 9 testes SQL adversos PASS (inclui pg_t20_app_fn) ; mvn verify BUILD SUCCESS + coverage OK. Agente : 290 unit + 88 IT, cobertura 97,8 %, gotrue-dart 18/18, RAM api 145 MiB ocioso.
- Honestidade TDD : o 1º lote (shared, compte, edl, audit) teve código antes dos testes (testes adversos verdes, vermelho não capturado) ; demais lotes com vermelho registrado.
- PARA A E5 : contas importadas do dump precisam de email_confirmed_at preenchido, senão ninguém entra.
- DECISÕES PENDENTES DO USUÁRIO (BACKEND_SPRING.md § 9.8) : SET ROLE+app_fn no lugar de service_role ; fixação de senha no signup ; notify-edl restrito a locatário/preneur ; teto por conta contra ataque distribuído ; diferenças de comportamento (404 em alvo inexistente, set_password revoga sessões, evento desconhecido 400, horários Europe/Paris).

## 2026-11-30T07:29:56+01:00 — E5 CONCLUÍDA (agente) ; ciclo de reverificação do condutor EM EXECUÇÃO
- E5 (senior-database) : 54/54 tabelas public idênticas ao dump (contagem e md5), 9 usuários com ids/e-mails/hashes idênticos, 108 FKs sem órfãos, 0 gatilhos desativados, RLS 54/54, login real 200 com hashes importados (4 contas QA). Reverificação do condutor (só leitura) = « TUDO OK », 0 hash/segredo em arquivos. Storage para a E8 : 28 objetos (227 702 bytes).
- Ciclo end-to-end do condutor (esvaziar sandbox → mvn verify → restore_dump → verify_restore) INICIOU às ~07:29 (a sessão ficou pausada ~3 h 30 antes). Quando terminar : commitar E5 e subir para dev.
- DECISÕES DO USUÁRIO sobre a E4 (viram E4c, fila do backend-spring) : senha só depois da confirmação de e-mail (cadastro pede só o e-mail) ; notify-edl accepte/addition restritos a locatário/preneur ; teto por conta contra ataque distribuído ; backend SEM service_role (SET ROLE authenticated somente-leitura + app_fn.*) ACEITO.
- PENDENTE decidir : 2 testes legados (coffre_documents_rls, candidature_dossier_rls) vermelhos sobre dados reais → ajustar os testes para criarem seus próprios dados (recomendado).

## 2026-11-30T08:16:40+01:00 — E4c CONCLUÍDA, REVERIFICADA E COMMITADA (bcf67b6)
- Cadastro SÓ com e-mail ; /redeem k=confirmation → sessão LIMITADA (30 min) ; POST /auth/v1/password/set cria a 1ª senha ; notify-edl accepte/addition só locatário/preneur ; teto por conta (20 falhas/24 h, >= 3 IPs → 403 login_verification_required, desbloqueio login_unlock/mot de passe oublié).
- Reverificação do condutor : sandbox vazio → 10 suítes SQL PASS (inclui pg_t21) → mvn verify BUILD SUCCESS → dados recarregados → TUDO OK. Agente : 325 unit + 106 IT, JaCoCo 97,9 %, gotrue-dart 24/24, RAM api 146 MiB ocioso / 190 sob carga.
- IMPACTO E6 (obrigatório) : signUp do gotrue-dart exige password → POST HTTP direto em /signup ; remover campos de senha das 2 páginas de criar conta ; tratar k=confirmation e k=login_unlock no handler do link ; setSession SÓ com a sessão final devolvida por /password/set ; mapear login_verification_required em auth_error.dart. Detalhes: BACKEND_SPRING.md § 10.
- Decisões padrão (recomendadas pelo agente, aceitas por omissão) : MIN_IPS=3 ; login_unlock abre sessão por prova de caixa ; estado do desafio em memória (instância única). A DECIDIR pelo usuário : (4) manage-user-auth set_password (admin define a senha de outra pessoa) manter ou trocar por link de redefinição ; (5) criar Users_Client só após a confirmação + job de purga de contas nunca confirmadas (E10).

## 2026-11-30T08:22:40+01:00 — DECISÕES DO USUÁRIO sobre a E4c
- (4) Senha pelo admin : MANTER AS DUAS OPÇÕES e também o envio de e-mail para a pessoa trocar a própria senha — o super admin pode (a) definir a senha de outra pessoa (manage-user-auth set_password, revoga sessões), (b) enviar link de redefinição, e o usuário pode pedir « Mot de passe oublié » sozinho. Nada muda no app (_PasswordDialog mantém as 2 opções).
- (5) Contas pendentes : CRIAR Users_Client SÓ DEPOIS DA CONFIRMAÇÃO DO E-MAIL + LIMPEZA AUTOMÁTICA de contas nunca confirmadas. → etapa E4d (backend-spring + SQL) ANTES da E6 ; o agendador da purga entra na E10.
- Decididos por omissão (recomendação do agente) : MIN_IPS=3 ; login_unlock abre sessão por prova de caixa ; estado do desafio em memória.
- FILA : E4d → E6 → F1 go_router → JURÍDICO → PRODUTO → E7 + relatório completo → E8/E9/E10 → E11.

## 2026-11-30T08:43:52+01:00 — E4d CONCLUÍDA, REVERIFICADA E COMMITADA (34af6de) ; E6 LANÇADA
- E4d : Users_Client só na confirmação do e-mail (trigger em email_confirmed_at NULL→NOT NULL, idempotente, importados intactos) ; purge_unconfirmed_accounts (7 dias padrão, lote ≤ 1000) + UnconfirmedAccountPurgeTask (agendar na E10). Reverificação do condutor : 13 suítes SQL PASS (inclui t22, t23, t23b), mvn verify BUILD SUCCESS, dados recarregados TUDO OK. Agente : 331 unit + 110 IT, JaCoCo 97,9 %, gotrue-dart 24/24, 20 000 contas pendentes purgadas em 1,07 s.
- INCIDENTE DE PROCESSO (resolvido) : o verificador de segredos acusou um « hash bcrypt » em pg_t23_purge_nao_confirmadas.sql mas o commit seguiu (a varredura não era uma TRAVA). Conferido : é um valor SINTÉTICO (sequência alfabética) e 0 dos 9 hashes reais coincidem → nada vazou. A partir de agora a varredura BARRA o commit (abortar se houver alerta, salvo fixtures sintéticas conhecidas).
- FILA REORDENADA (E7 precisa de fotos e tempo real funcionando para testar o sistema completo) : E6 → E8 arquivos Garage → E9 realtime → E10 agendador (+ purga) → F1 go_router → JURÍDICO (A1–A3) → PRODUTO (4 itens) → E7 QA + RELATÓRIO COMPLETO → E11 (PARA e avisa).

## 2026-11-30T09:21:26+01:00 — E6 CONCLUÍDA, REVERIFICADA E COMMITADA (f30cd7a) ; E8a LANÇADA
- E6 : DbTarget.pg + gateway nginx (infra/docker/gateway, porta 54431) ; signup só e-mail ; redeem/password-set ; auth_error (login_verification_required, otp_expired, 429 Retry-After) ; notify-proprietaire só depois do password/set ; Realtime/Storage degradam no alvo pg. Reverificação do condutor : analyze limpo, 1742 testes OK (7 ignorados), sandbox TUDO OK. Agente : contrato 7/7 (gateway+api+PostgREST+Mailpit), build web pg OK (usar --no-wasm-dry-run nesta máquina: sem a flag o dry run de WASM passou de 10 min e ~12 GB), RAM gateway 18 MiB / api 178 MiB.
- ⚠ PERDA DE DADOS DE TESTE (verificada) : os BYTES dos 28 arquivos do Storage antigo (fotos de immeuble/chambre, documentos de EDL, coffre, assinaturas) foram perdidos com a remoção do Docker Desktop (o dump só tem metadados ; o Supabase local atual tem 0 objetos). Eram dados de teste. As referências no banco apontam para arquivos inexistentes → script de relatório/limpeza (somente leitura por padrão) na E8a ; a limpeza só com CONFIRMA_LIMPAR_REFS=sim e decisão do usuário.
- Decisões padrão aceitas : dual (senha nos alvos Supabase) até o E11 ; elevar API_RATELIMIT_* no .env de dev para a E7 (TRUST_PROXY=false → teto por conta não dispara em dev) ; nota do proprietaire no cadastro fica no aparelho (PendingSignupNote).
- E8a (backend-spring) : Garage + pacote fichier + URLs pré-assinadas + autorização equivalente às políticas de storage.objects. Depois E8b (StorageService no app) → E9 → E10 → F1 → JURÍDICO → PRODUTO → E7 + relatório completo → E11.

## 2026-11-30T13:18:25+01:00 — LIMITE (5 h) na E8a ; RETOMADA após o reset 12:50
- E8a (backend-spring) parou por rate_limit (reset 12:50). Trabalho parcial salvo (fichier, infra/docker/garage, scripts/pg/garage_*.sh, compose, gateway) : revisado, 0 segredo, 0 conteúdo suspeito. Retomada via SendMessage ao MESMO agente às ~13:20.
- A TRAVA DE SEGREDOS foi REFINADA : agora só chaves de segredo do .env (PASS/SECRET/KEY/TOKEN/JWT/SALT/PEPPER/CREDENTIAL/PRIVATE — 16 chaves) ; URLs, portas, regiões e nomes de bucket NÃO contam (falso positivo com S3_ENDPOINT).
- O cron disparou várias vezes enquanto a sessão esteve ocupada/pausada (prompts empilhados) ; não há ação duplicada.

## 2026-11-30T13:43:21+01:00 — E8a CONCLUÍDA, REVERIFICADA E COMMITADA (e4013e3) ; E8b LANÇADA
- E8a : Garage v2.6.0 (perfil storage), pacote fichier, upload em 2 etapas, 4 AreaPolicy = 11 políticas de storage.objects (StoragePolicyDriftIT), fotos públicas cache 1 ano, assinaturas no-store, cofre sem URL assinada. Reverificação do condutor : sandbox vazio → 13 suítes SQL PASS → mvn verify BUILD SUCCESS → dados recarregados TUDO OK ; Garage de pé. Agente : 457 unit + 138 IT, JaCoCo 98 %, smoke real (URL assinada expira em 62 s), RAM Garage 7 MiB / api 144–225 MiB (pico sob 480 MB de downloads, mem_limit 256m).
- A DECIDIR pelo usuário : (1) 28 referências a arquivos inexistentes (31 refs) — CONFIRMA_LIMPAR_REFS=sim ou deixar ; (2) mem_limit do api 256→320m se houver rajadas ; produção : S3_PUBLIC_ENDPOINT com TLS e importação de chaves pela API de administração do Garage (não implementada) ; Garage é AGPL-3.0 (uso sem modificação, não verificado juridicamente).
- Mudanças de contrato aceitas : gif sai ; fotos de EDL 10 MiB.
- FILA : E8b (StorageService no app) → E9 realtime → E10 agendador → F1 go_router → JURÍDICO → PRODUTO → E7 + relatório completo → E11.

## 2026-11-30T15:52:13+01:00 — E8b CONCLUÍDA (agente) ; REVERIFICAÇÃO DO CONDUTOR EM CURSO ; resposta do usuário sobre os arquivos
- E8b : StorageService no alvo pg (upload 2 etapas, cofre, assinaturas sem cache, PhotoUnavailable p/ refs quebradas), suíte 1805 OK (+63), contrato real 4/4 (35 passos), build web pg OK. Bugs de integração achados e fechados (storage_path do cofre, cache de URL assinada por conta no logout, TTL, assinatura JPEG→PNG). Reverificação do condutor (analyze + suíte + e8b_contract + verify_restore) em curso.
- O usuário perguntou se os 28 arquivos antigos podem ser copiados / um serviço no Coolify : RESPONDIDO — os bytes NÃO existem mais (disco do Docker Desktop apagado) ; só recuperáveis se o usuário tiver uma cópia de ~/.docker/desktop/vms/0/data/Docker.raw. O serviço de arquivos (Garage) vai ao Coolify na fase Coolify, SÓ com autorização expressa (domínio + TLS + uso do token em ~/.config/coolify). Aguardando resposta.
- Sessão ficou PAUSADA de novo (~2 h) ; flutter_tester órfão (2 h, 305 MB) encerrado. RAM apertada (9–9,7 GB) durante a suíte.

## 2026-11-30T15:54:36+01:00 — E8b CONCLUÍDA, REVERIFICADA E COMMITADA (327de8a) ; E9a LANÇADA
- E8b reverificada pelo condutor : analyze limpo, suíte 1805 OK (+63), contrato REAL de arquivos 4/4 (assinatura sem cache, terceiro 403, 6 preflights CORS), stack parada, dados recarregados TUDO OK. Agente : build web pg OK (42 s), RAM api 213/256 MiB, gateway 21 MiB, Garage 8 MiB.
- Pendências abertas p/ o usuário : (a) cópia de ~/.docker/desktop/vms/0/data/Docker.raw p/ recuperar os 28 arquivos? (b) preparar o Coolify agora (Garage + stack) ou só no fim? — exige domínio + TLS + autorização do token. (c) delete-account NÃO apaga os arquivos do cofre (dívida RGPD, agora no Garage). (d) PhotoUnavailable virou padrão também nos alvos Supabase. (e) flutter_cache_manager ^3.4.1 declarado no pubspec.
- E9a (backend-spring) : LISTEN/NOTIFY → SSE (`GET /realtime/v1/stream`), 3 tabelas, payload mínimo, filtro por destinatário sem consulta ao banco, medir RAM com 0/100/500 conexões. Depois E9b (RealtimeService no app) → E10 → F1 → JURÍDICO → PRODUTO → E7 + relatório completo → E11.

## 2026-11-30T15:57:40+01:00 — DECISÕES DO USUÁRIO (arquivos, Coolify, RGPD)
- ARQUIVOS ANTIGOS : « se não tem como, não precisa » → NÃO recuperar ; as 31 referências quebradas FICAM com o placeholder « Photo indisponible » ; os testes de inserção (fotos, documentos, assinaturas) serão REFEITOS na E7 com o sistema completo.
- COOLIFY (pergunta do usuário : quais apps guardam arquivos) : pelo catálogo oficial do Coolify existem serviços Garage e SeaweedFS ; o MinIO foi REMOVIDO do catálogo (sem manutenção) ; o recurso « S3 Storage » do Coolify é só destino de backups (outro assunto). Nosso caminho : Garage (já escolhido) — via serviço do catálogo OU via Docker Compose próprio (infra/docker-compose.pg.yml) com domínio + TLS (Traefik/Coolify). Detalhes do template Garage do Coolify NÃO verificados. Nada é feito no Coolify sem autorização expressa.
- RGPD : « o delete account pode ser como o RGPD pede » → delete-account passa a apagar os arquivos do usuário no Garage e os dados pessoais no banco ; retenção só do obrigatório (contratos arquivados, art. 17(3)(b)) ; bloqueio de quem tem contrato/EDL mantido ; à valider par un juriste. Entra na fila entre E9b e E10.
- CRON atualizado (4ccdfb5c → novo) : fila E9a → E9b → RGPD delete-account → E10 → F1 → JURÍDICO → PRODUTO → E7 + relatório → E11.

## 2026-11-30T16:56:19+01:00 — E9a CONCLUÍDA (agente) ; REVERIFICAÇÃO DO CONDUTOR EM CURSO
- E9a : gatilhos pg_notify nas 3 tabelas (payload mínimo, ≤ 4 UUID) ; GET /realtime/v1/stream (SSE) ; 1 conexão LISTEN com reconexão + resync ; revalida sessões a cada 30 s ; tetos 5/usuário e 500 total (429). Agente : 530 unit + 166 IT, bundle 98,1 %, run_pg_tests 15/15 (T24, T24b novos), 500 streams = api 220 MiB, latência p50 5,1 ms / p95 6,4 ms, 0 perdidos, sobreviveu a docker restart do Postgres.
- DECISÃO adotada (recomendação do agente) : -Xmx 96m→160m e mem_limit 256m→352m (API_JAVA_OPTS/API_MEM_LIMIT) — com 96m dava OOM com ≤ 100 streams. Total do api ≈ 163–220 MiB (< 810 MiB do Supabase antigo).
- Pendências E9b : reabrir o stream com o token atual a cada ~15 min ; não verificados : fetch real do Flutter web em streaming, buffering do proxy do Coolify, build nativo GraalVM.
- Reverificação do condutor (sandbox vazio → run_pg_tests → verify.sh → restore → verify_restore) INICIADA ~16:5x ; ao passar : commit + push dev + lançar E9b.

## 2026-11-30T16:59:29+01:00 — E9a REVERIFICADA E COMMITADA (be7e78d) ; E9b LANÇADA
- Reverificação do condutor : sandbox vazio → 15 suítes SQL PASS (T24, T24b novos) → mvn verify BUILD SUCCESS → dados recarregados TUDO OK. Push dev OK (327de8a..be7e78d).
- E9b (general-purpose) : RealtimeService do app no alvo pg via SSE (package:http streaming), resync, reabrir stream a cada ~15 min com token atual, 401/429/sessão limitada, alvos Supabase intactos, contrato real e9b_contract.sh.
- FILA : E9b → RGPD delete-account → E10 → F1 → JURÍDICO → PRODUTO → E7 + relatório → E11.

## 2026-11-30T18:26:39+01:00 — LIMITE (5 h) na E9b ; RETOMADA após o reset 18:10
- E9b (general-purpose) parou por rate_limit (reset 18:10) com pouco avanço : realtime_protocol.dart, sse_frame_parser.dart e testes do parser. Trabalho parcial revisado (0 segredo, 0 conteúdo suspeito). Retomada via SendMessage ao MESMO agente às ~18:30.
- Ambiente sadio : docker natif, qemu 0, RAM 7,2 Go, supabase 54/54, sandbox 54/54 (9 usuários), backup OK, 0 órfão, 0 secret suivi.
