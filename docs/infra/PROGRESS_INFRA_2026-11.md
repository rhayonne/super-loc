# Progresso — infra local + upgrade Flutter (iniciado 10/11/2026)

Arquivo de retomada: se a sessão for interrompida (fim de créditos), retomar daqui.

## Tarefa A — Supabase local (Docker) com a estrutura do prod, sem dados
Dono: sessão principal. Arquivos: `supabase/`, `.env*`, `frontend/lib/config/env_config.dart`, `frontend/lib/main.dart`, `docker*`.
- [x] Docker Desktop iniciado (VM limitada a ~3,8 GB)
- [x] Supabase CLI v2.122.0 em ~/.local/bin (checksum sha256 verificado)
- [x] 123 migrations do prod exportadas para `backend/supabase/migrations/` — md5 123/123 idênticos (não editar). Antigas em `backend/supabase/migrations_legacy/`
- [x] 6 migrations ponte + `20261110000000_parity_with_prod.sql` + `seed.sql` (só referência, mesmos ids do prod; aborta se houver usuários)
- [x] `supabase start` OK (Studio 54323, Mailpit 54324, edge runtime)
- [x] Paridade PROD == LOCAL == COOLIFY nas 12 categorias (com `set search_path to public, extensions`)
- [x] Tabelas de referência populadas (sem dados de negócio/usuários)
- [x] Super admin `superadmin@habitafrance.local` criado e login testado
- [x] `.env.dev`/`.env.prod` com 3 cibles: local (padrão dev) · online=Coolify · cloud (padrão prod até HTTPS no Coolify); deploy.yml escreve DB_TARGET='cloud'

## Tarefa C — Base no COOLIFY (pedido confirmado em 10/11)
Mesma estrutura do prod (sem dados) + super admin `superadmin@habitafrance.local` com a senha pedida.
- [x] Token em `~/.config/coolify/token` (memória: coolify-super-loc). Projeto "Super Loc", env prod estava vazio.
- [x] Serviço Supabase criado: uuid `cdunt9h2uwm6xa4thutzlco5` (recriado com Postgres 17.6.1.136 = mesma major do prod; o 1º, com PG 15.8, foi apagado vazio), URL `http://supabasekong-cdunt9h2uwm6xa4thutzlco5.51.255.163.204.sslip.io` (HTTP — HTTPS exige DNS no Cloudflare, ex. supabase.nov-aon.com → 51.255.163.204). GOTRUE_SITE_URL/ADDITIONAL_REDIRECT_URLS ajustados. Deploy lançado.
- [x] 131 migrations + seed aplicadas via `scripts/apply_migrations_remote.py` (Kong /pg/query, role postgres, registra schema_migrations)
- [x] Paridade por hash OK
- [x] Super admin criado e login testado (Coolify: 1 usuário, 0 dado de negócio)
- [x] `.env`: online = Coolify, cloud = Supabase cloud

## ⚠️ Segurança (achado 10/11)
`guard_roles_privilegies` deixa passar quando `auth.uid()` é nulo, e `handle_new_auth_user` aceita `type_code` dos metadados do signup → suspeita: signUp público com `type_code=super_admin` cria super admin. Testar SÓ no local; corrigir no prod só com aprovação do usuário.
- [x] Confirmado no local (super_admin/admin_systeme/admin_groupe via signUp público) - [x] Corrigido: migration `20261109234934_fix_signup_role_escalation` aplicada em LOCAL, PROD (MCP) e COOLIFY; prod sem sinal de exploração (1 super_admin de 20/05, 1 admin_groupe de 10/06)

## Tarefa D — Varredura de segurança COMPLETA + correções (pedido 10/11)
Na fila: começa quando uma vaga de agente liberar (máx. 2 simultâneos).
Escopo: app Flutter (frontend/lib/), banco (RLS, policies, RPC SECURITY DEFINER, triggers, grants, storage), edge functions (backend/supabase/functions), segredos no repo/histórico git, dependências (pub outdated/advisories), config Auth.
Inclui o achado do signup→super_admin. Corrigir: repo + local + Coolify; no Supabase cloud via MCP após testar no local.
- [x] Varredura feita (docs/infra/SECURITY_AUDIT_2026-11.md): C0 + 4 críticas (C1 resend→takeover, C2 redirect aberto, C3 Users_Client autoeditável) + 5 altas. Functions corrigidas no código (não deployadas); SQL → migration `20261110060000_security_fixes_audit_2026_11.sql`.
- [x] Migration aplicada no LOCAL; testes: C3 bloqueado, fluxos legítimos OK.
- [x] Revisão independente: 1 bloqueante (B1 redirect via injeção HTML) CORRIGIDO + §2 endurecido (datas impostas pelo servidor, caution fora) + IP de audit; retestado no local
- [x] Coolify: migration + 9 functions corrigidas (smoke OK). Local: idem (stack reiniciado).
- [ ] ⛔ PROD (cloud): apply_migration RECUSADO 2× na tela de permissão (a 2ª após o usuário escolher « Aplicar tudo » numa pergunta) — NÃO tentar de novo; o usuário aplica manualmente (SQL editor + `supabase functions deploy`) ou libera a permissão. Pendentes no prod: migration de segurança + deploy das 9 functions (C1 explorável lá).
- [ ] Ações do usuário: senhas fracas do prod (CREDENCIAIS.md), Auth leaked-password + mínimo 10, SMTP de teste após deploy

## Tarefa B — Flutter latest + FVM + material_ui + WASM
Dono: agente em background. NÃO toca nos arquivos da tarefa A.
- [x] baseline analyze/test (0/0/0 · 447 ✓ 3 skip)
- [x] FVM 4.3.2 + Flutter 3.47.9 / Dart 3.13.7 (`frontend/.fvmrc`; deploy.yml lê `frontend/.fvmrc`)
- [x] breaking changes 3.45–3.47: nenhuma afeta o código · ⚠️ `material_ui` NÃO migrado: flutter_form_builder ^10 exige tipos do material do framework (plano em docs/infra/FLUTTER_UPGRADE.md, alvo 3.50)
- [x] analyze/test verdes (0/0/0 · 447 ✓)
- [x] `flutter build web --wasm` OK (deploy ainda em JS até teste manual)

## Tarefa B2 — Migração real para `material_ui` (na fila, DEPOIS da Tarefa D — ambas editam frontend/lib/)
Verificado no pub.dev em 10/11: `flutter_form_builder` 11.0.0 e `form_builder_extra_fields` 13.0.0 JÁ dependem de `material_ui ^1.0.0`. Único bloqueio: `form_builder_phone_field` 3.1.1 (prende flutter_form_builder ^10) → substituir por PhoneField próprio (FR) sobre FormBuilderField.
Passos: auditar cada dependência que expõe/usa Material (sidebarx, printing/PdfPreview, flutter_map*, carousel_slider, responsive_framework, flutter_markdown→flutter_markdown_plus, flutter_localization…), subir form builders, `dart fix --apply --code=migrate_design_widgets`, analyze/test, checar tema escuro (Theme.of dentro de widgets de pacotes ainda em flutter/material), build web + wasm.
- [x] Fase 1 (10/11 ~05h): PhoneField próprio (sem form_builder_phone_field; 23 testes; corrige `06…`→`+3306…` e onChanged/Wero nunca salvo), auditoria de deps em FLUTTER_UPGRADE.md. analyze 0 · test 473 ✓.
- [x] Fase 2 (10/11): material_ui 1.8.0, 161 arquivos, frontend/lib/theme/app_theme_legacy.dart + LegacyMaterialScope para pacotes ainda em flutter/material; goldens claro/escuro idênticos; analyze 0 · test 485 ✓ 7 skip. Build --wasm completo precisa ~5 GB (OK na CI); `dart compile wasm` isolado OK.: cupertino_icons→^1.0.9, flutter_form_builder ^11 + extra_fields ^13, remover override keyboard_visibility, `dart fix --apply --code=migrate_design_widgets` (160 arquivos), my_app.dart (delegates material_ui + bridge), nouvelle_facture_page (_searchBoxDecoration), mitigações de tema (SidebarXTheme, PdfPreview, MarkdownBody styleSheet), QA claro/escuro, build web+wasm.

## Tarefa E — Edge functions no Coolify + local (lançada 10/11 ~05h)
`scripts/deploy_functions_coolify.py` (bind+content no compose do serviço; re-executar após correções da Tarefa D), `backend/supabase/functions/.env` local → Mailpit, verify_jwt por função.
- [x] Coolify  - [x] Local  - [x] Re-deploy após Tarefa D (API_EXTERNAL_URL e GOTRUE_SITE_URL=/super-loc/ corrigidos)

## Timer de créditos
- [x] CronCreate horário (:17) recriado após a queda → deletar ao concluir tudo

## ⚠️ Regras de RAM (a sessão de 10/11 00h caiu por falta de memória — exit 137)
Máquina: 15 GB RAM + zram 8 GB (já ~5 GB usados). VS Code, navegador e Docker Desktop consomem o resto.
- Todo comando pesado roda num cgroup com teto, p. ex.:
  `systemd-run --user --scope -p MemoryMax=3G -p MemorySwapMax=512M -- fvm flutter analyze`
  (se estourar, só esse comando morre — a sessão sobrevive).
- Tetos: analyze 3G · test 3G com `--concurrency=2` · build web 4G · `supabase start` roda dentro da VM Docker (já limitada).
- Antes de um comando pesado: `free -m` → se "available" < 2500 MB, esperar/não lançar outro.
- No máximo 2 agentes simultâneos. Nunca 2 comandos pesados ao mesmo tempo.

## Histórico
- 10/11 ~00h: 1ª tentativa caiu (OOM). Agente Flutter não chegou a alterar nada. CLI instalado.
- 10/11: migrations antigas do repo movidas para `backend/supabase/migrations_legacy/` (divergiam do prod).
- 10/11: `supabase init` feito; config.toml enxuto (analytics/vector off, site_url localhost:44785). Fingerprints do prod em scratchpad/parity_prod.txt (query: scratchpad/parity.sql).
- 10/11: agente de export das migrations (md5) + agente Flutter relançados (com regras de RAM).
- 10/11: `scripts/create_superadmin.py` (GoTrue admin API + promoção + teste de login real), serve para local e Coolify.
- Chaves do Supabase Coolify (anon, service, senha postgres, login Studio): `~/.config/coolify/supabase-habitafrance.env` (chmod 600).
- 10/11 ~03h: créditos de 5 h esgotados durante a Tarefa D (agente de segurança); retomado às 04:29 após renovação. Tarefas A e C concluídas antes disso; docs/infra/DEV_LOCAL.md escrito.
- 10/11 ~10h: EnvConfig corrigido (fallback avaliado sempre → maybeGet ??) + frontend/test/config/env_config_test.dart; CLAUDE.md (Ambientes + Auditoria) e memória atualizados. Restam só ações do usuário (prod cloud, SMTP Coolify, DNS HTTPS, testes manuais, commit).
- 10/11 ~10h30: teste E2E do app real contra a base local (login super admin OK no navegador, painel carregado); FormBuilderLocalizations registrado (validações em francês); DEV_LOCAL.md com ressalva de paridade do cloud. **Timer de créditos APAGADO** — trabalho dos agentes concluído; restam só ações do usuário.
