# Arquitetura do front — proposta (29/11/2026)

## Diagnóstico (medido no código)
| Fato | Valor |
|---|---|
| Rotas nomeadas | **8** (`/`, `/profile`, `/proprietaire`, `/reset-password`…) + `onGenerateRoute` só para `/chambre` |
| Pacote de roteamento / estado | **nenhum** |
| Navegação interna | por **estado** (`_Section` em `proprietaire_profil.dart`); só **3** `Navigator.push` no app inteiro |
| UI chamando `*Datasource` direto | **74 de 180** arquivos |
| «Páginas deus» | `etat_de_lieux_page.dart` **13 495 linhas**, `locataire_profil.dart` 4 371, `agenda_page.dart` 2 108 |
Consequência: a URL não muda ao navegar (recarregar perde o lugar, não dá para compartilhar nem abrir uma tela por link). O e-mail de EDL/bail já sofre disso: o link aponta para a raiz (CLAUDE.md, «sem deep-link para Finances»).

## Proposta (3 decisões)
1. **Uma rota por tela** com `go_router`: URL por tela (`/proprietaire/immeubles/42`, `/locataire/finances`), botão voltar, recarregar mantém o lugar, links nos e-mails. `ShellRoute` mantém a barra lateral (convenção «fiche no frame lateral»). `redirect` centraliza as guardas (login, papel, conta inativa, `needs_completion`, recovery `?recovery=1`).
2. **Chamadas à API por funcionalidade, não por página.** Cada feature tem um *repository* (interface + implementação); a página fala com um *controller*, que fala com o repository; a UI **nunca** chama o datasource. Os endpoints continuam orientados a **recursos** e compartilhados (Immeubles é usado em 5 telas). «Um endpoint por tela» gera duplicação.
3. **Pastas por feature** (feature-first): `features/<feature>/{data,domain,presentation}`: auth, annonces, immeubles, chambres, edl, bail, finances, messagerie, agenda, documents, admin, profil. Quebrar as páginas deus por rota (cada aba/seção vira arquivo e rota).

## Por que isso casa com a migração de backend
O *repository* esconde se os dados vêm de PostgREST ou do Spring: na E6 só a implementação muda, e os testes usam *fakes* (TDD, como no backend).

## Ordem recomendada (sem big-bang)
| Passo | Quando | Risco |
|---|---|---|
| F1 `go_router`: tabela de rotas espelhando os `_Section`, páginas intactas | já, independente do backend | baixo; ganho imediato |
| F2 interfaces de repository + controllers, feature a feature | junto da **E6** | médio |
| F3 mover pastas (feature-first) e partir as páginas deus; mover `frontend/lib/` → `app/` | **depois do corte E11** | alto: um commit só de movimentação |

## Atenção (web)
Em GitHub Pages (`/super-loc/`) URLs por *path* dão 404 ao recarregar, a menos que haja `404.html` de fallback ou se use a estratégia por *hash*. No **VPS/Coolify** (nginx com `try_files`) o *path* funciona sem truque.

---

## E6 — cliente Flutter no NOVO backend (alvo `DB_TARGET=pg`) — 30/11/2026

> **Nada commitado, nenhum push.** `backend/`, nenhum contêiner/volume `supabase_*` e as migrations não foram tocados. Só `frontend/`, o gateway novo em `infra/` e esta documentação. Os alvos `local`/`online`/`cloud` **continuam funcionando** (mesmo código, ramificado por `EnvConfig.usesOwnBackend`).

### E6.1 O que existe agora (A — alvo e gateway)
| Peça | Onde | Notas |
|---|---|---|
| `DbTarget.pg` | `frontend/lib/config/env_config.dart` | `--dart-define=DB_TARGET=pg` ou `DB_TARGET='pg'` no `.env`. Chaves **públicas** `SUPA_URL_PG` (URL do gateway) e `SUP_ANNON_KEY_PG` (JWT `role=anon`, público por construção) em `.env.dev`/`.env.prod` (gitignorados; `.env.prod` fica **vazio** até o E11). Getters novos: `usesOwnBackend`, `storageAvailable`, `realtimeAvailable` (falsos em pg), `imageTransformEnabled` falso em pg. Não lança com `.env` não carregado (testes). |
| **Gateway** | `infra/docker/gateway/nginx.conf` + serviço `gateway` em `infra/docker-compose.pg.yml` (perfil `gateway`, porta `GATEWAY_PORT`, padrão **54431**) | **Não existia nenhum** → criado: `nginx:1.27-alpine`, `/rest/v1/*` → PostgREST (prefixo removido), `/auth/v1/*` e `/functions/v1/*` → `api` (prefixo mantido), `/storage/v1` e `/realtime/v1` → **501 JSON** claro. **RAM medida: 18 MiB** (`mem_limit` 48 m). Resolver dinâmico: sobe mesmo com `api`/`rest` parados. |
| CORS | — | O gateway **não acrescenta nenhum cabeçalho CORS** (duplicar quebra no navegador). Verificado por *preflight* com os cabeçalhos reais do `supabase_flutter` (`apikey, authorization, x-client-info, x-supabase-client-platform(-version), x-retry-count, prefer, range, accept-profile, content-profile`): `/rest/v1` → PostgREST ecoa os cabeçalhos pedidos; `/auth/v1` e `/functions/v1` → backend (`Access-Control-Allow-Origin` da origem do app, sem duplicata). |
| `apikey` | — | O backend **não valida** `apikey`; o `Authorization: Bearer <anon>` do supabase_flutter é tolerado (provado). O PostgREST **exige** um JWT válido → a anon do `.env` (`AUTH_ANON_KEY`) vira `SUP_ANNON_KEY_PG`. |
| Rate-limit em dev | `API_RATELIMIT_*` | Pelo gateway TODOS os clientes do host chegam como **um só IP**: o balde de 30 auth/5 min estoura em QA. Eleve no `.env`/ao subir (`API_RATELIMIT_AUTHPER5MIN=300 …`). `TRUST_PROXY=false` ⇒ **o teto por conta (`MIN_IPS=3`) nunca dispara em dev** (todos colapsam em 1 IP); em produção atrás do proxy ligar `TRUST_PROXY=true`. |

### E6.2 Autenticação (B) — contrato final E4c/E4d implementado
**Arquivos novos:** `data/datasources/pg_auth_api.dart` (HTTP direto: `signup`, `redeem`, `password/set`, `password/change`; `PgAuthException` carrega `Retry-After`), `data/datasources/pg_auth_flow.dart` (orquestração testável sem rede nem Supabase; `consumeAuthLink`), `data/models/auth_link.dart` (`?ott=&k=`), `data/retry_after_tracker.dart` (`RetryAfterClient`), `data/pending_signup_note.dart`, `utils/browser_url*.dart` (`history.replaceState`), `presentation/users/signup_messages.dart`, `presentation/widgets/phone_missing_hint.dart`.

| # | Requisito | Como ficou |
|---|---|---|
| 1 | `signUp` sem senha | `AuthService.signUp`: em **pg** → `POST /auth/v1/signup` só com `{email, data}` (lista branca `signupData`: `full_name, phone, date_of_birth, age, type_code`), **sem `password`**; resposta **neutra** nunca lida. Páginas `creer_compte_*` **sem campos de senha em pg** (parâmetro `askPassword`, padrão = `!usesOwnBackend`) e diálogo « Vérifiez vos e-mails » **neutro** (`signupSuccessContent`: nunca diz que o e-mail existia/foi criado). **Em Supabase os campos continuam** (o GoTrue exige senha; remover quebraria os 3 alvos — decisão registrada abaixo). |
| 2 | Link do e-mail | `MyApp._handleOttLink` (só pg): lê `?ott=&k=` → **`history.replaceState` ANTES** do POST → `consumeAuthLink` (once-guard: um 2º POST daria `otp_expired` falso) → `POST /redeem`. `confirmation` → sessão **LIMITADA guardada só em memória** (nunca `setSession`: o `signedIn` dispararia Realtime/permissões/AuthGate, todos 401) → `/choisir-mot-de-passe` (**reusa `ResetPasswordPage(firstPassword: true)`** + `PasswordRules`) → `POST /password/set` → `setSession` **só com a sessão final**. `recovery` → sessão normal → `/reset-password` (→ `/password/change` sem senha atual, ≤ 15 min). `invite` (aceita também `invitation`) → `/completer-inscription`. `login_unlock` → sessão normal → `/profile` + aviso « changez votre mot de passe ». `otp_expired` → a página « lien expiré » certa por tipo. Decisão pura `routeForRedeemedLink` / `navigationForRedeemOutcome` (testadas). `routeForRecoverySession` e `isFailedRecoveryCodeExchange` **ficam** (caminho Supabase/PKCE) e são **ignoradas em pg** (`onError` pula a detecção PKCE). |
| 3 | `/password/change` → `user` | O objeto é ignorado de propósito; depois da troca o app chama `refreshSession()` (metadados frescos: `needs_completion` cai no convite). |
| 4 | `auth_error.dart` | + `login_verification_required` (confirmar por e-mail para continuar), `otp_expired`, 429 « Trop de tentatives, réessayez dans N s. » (`Retry-After` do POST direto **e** do login, via `RetryAfterClient` plugado em `Supabase.initialize(httpClient:)`, porque o gotrue-dart **descarta** os cabeçalhos); `email_not_confirmed` mantido. **Ramo « Database error saving new user → telefone » REMOVIDO** (com teste). |
| 5 | `notify-proprietaire` | **Não** é chamado no signup em pg. É chamado **depois do `password/set`** só para proprietaire (`AuthService._afterFirstPassword`: lê o perfil, confere o tipo). A « note » do formulário espera no aparelho (`PendingSignupNote`, SharedPreferences, 1 leitura, ≤ 2000) — **confirmando em outro navegador o aviso sai sem a nota**. Verificado contra o backend real: antes → `no_recent_signup`; depois → `sent:true`. |
| 6 | Telefone vazio | `PhoneMissingHint` em « Mon Profil » (locataire e proprietaire): « Ajoutez votre numéro de téléphone… » + botão « Ajouter ». |
| 7 | Admin | `_PasswordDialog` **intacto** (as 2 opções: definir senha + enviar link; decisão sua). |
| — | `Mon Profil` / troca de senha | em pg `ChangePasswordSection` faz **1 requisição** (`/password/change {current_password,new_password}`) em vez de « verificar via `/token` + `updateUser` » (o `PUT /user` com senha dá 422). Senha atual errada repetida logo → 429 (atraso progressivo também aqui, medido). |

### E6.3 Dados e funções (C)
PostgREST (`/rest/v1/*`), RLS e `functions.invoke` (`/functions/v1/<nome>`) **funcionaram sem mudança de código** pelo gateway (mesmos caminhos, `error` em JSON, DTOs camelCase). Todas as **10** funções que o app invoca existem no backend (`delete-account, invite-locataire, log-connection, manage-user-auth, notify-activation, notify-edl, notify-proprietaire, notify-rendezvous, record-signature-audit, send-quittance`).

**Teste de contrato com o cliente REAL** (`supabase_flutter`/`gotrue` + nosso código; fora da suíte normal, sem rede nos testes de unidade): `scripts/api/e6_contract.sh` → `frontend/tool/contract/pg_contract_test.dart` (**7 testes, 100 % verde**): gateway/501 do Storage · anon lê `/rest/v1` · **signup neutro** (e-mail novo × já cadastrado) · **ciclo completo** (signUp → e-mail no Mailpit → `redeem(confirmation)` → `password/set` → `setSession` → leitura REST **só da própria linha (RLS)** → `functions.invoke(log-connection)` 200 → login → senha errada 400 e logo em seguida **429 « dans 1 s »** → troca de senha) · **recuperação** (`resetPasswordForEmail` → `redeem(recovery)` → `password/change` sem senha atual → login) · **proprietaire** (`notify-proprietaire` antes/depois do `password/set`; perfil inativo, tipo proprietaire) · **convite** (Camille QA → `invite-locataire` → `redeem(invite)` → `needs_completion` verdadeiro → `password/change` → baixa).

### E6.4 Storage e Realtime em pg (D) — o que funciona e o que NÃO
| Área | Estado em `DB_TARGET=pg` |
|---|---|
| Login, cadastro, confirmação, senha, recuperação, convite, logout | ✅ (contrato acima) |
| Leitura/escrita de dados (PostgREST + RLS), as 10 funções | ✅ |
| **Realtime** | ❌ desligado (`RealtimeService.available` falso; `start()` não assina nada). Notificações/mensagens **não atualizam sozinhas**: cache (5 min) + recarga na ação/navegação. Volta com a E9. |
| **Storage** | ❌ `StorageService.upload/uploadDocument/resolveUrl(privado)` lançam `StorageUnavailableException` → `userMessage` mostra « Les photos et documents seront disponibles bientôt »; `downloadBytes(privado)` → `null` (ícone « imagem quebrada » no `PrivateImage`); `delete` é no-op; miniaturas desligadas. **Consequência prática: fotos (imóvel/chambre/pièce/inventário/observação de EDL), cofre de documentos e a GRAVAÇÃO de assinaturas (EDL/bail) não funcionam até a E8.** URLs públicas já gravadas continuam abrindo enquanto o `supabase_storage` local estiver de pé (são URLs absolutas do Supabase). Volta com a E8. |
| PDFs com foto/assinatura | ⚠️ sem as imagens ainda não migradas. |

### E6.5 Verificação (números medidos em 30/11/2026)
| Medida | Resultado |
|---|---|
| `fvm flutter analyze` (projeto inteiro, inclui `tool/`) | **No issues found** |
| Suíte Flutter (`--concurrency=2`, sob `systemd-run -p MemoryMax=5G`) | **1742 passaram, 7 ignorados conhecidos, 0 falhas** (linha de base 1634 → **+108** testes novos/ajustados: `pg_auth_api` 16, `pg_auth_flow` 20, `auth_link` 11, `consume_auth_link` 3, `pending_signup_note` 4, `password_service_pg` 2, `storage_unavailable` 9, `creer_compte_pages` 8, `phone_missing_hint` 4, + `env_config` / `recovery_route` / `auth_error` / `password_recovery` ampliados) |
| Contrato real (gateway + api + PostgREST + Mailpit) | **7/7** — `scripts/api/e6_contract.sh` (~1 min, só nomes de passos e códigos na saída) |
| `fvm flutter build web --dart-define=ENV=dev --dart-define=DB_TARGET=pg --no-wasm-dry-run` | **OK** — compilação JS **42,5 s**; o asset `.env.dev` embarca `SUPA_URL_PG`. ⚠️ **Sem `--no-wasm-dry-run`** o Flutter 3.47 compila também o *dry run* de WASM: > 10 min e ~12 GB de RAM na máquina (matei e refiz). Use a flag nesta máquina. |
| RAM (`docker stats`) | gateway **18 MiB** (limite 48) · api **178 MiB** (limite 256) · PostgREST 24,6 MiB · Mailpit 9,3 MiB |
| Estado final | `api`, Mailpit e gateway **parados** (`compose stop`, nunca `down`); sandbox **com os dados reais** recarregados: `restore_dump.sh` + `verify_restore.sh` → **« TUDO OK »** (54/54 tabelas, 989 linhas, 9 usuários, 9 hashes bcrypt `$2a$10$` intactos, 108 FK sem órfão, RLS 54/54). O contrato deixa lixo (`e6-*@example.fr`, `last_sign_in_at`, notificações a super admins): por isso o restore final. |

**Como reproduzir:** `API_RATELIMIT_AUTHPER5MIN=300 API_RATELIMIT_REDEEMPER5MIN=300 API_RATELIMIT_REFRESHPER5MIN=300 sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml --profile mail --profile gateway up -d --build mailpit api gateway"` → `sg docker -c scripts/api/e6_contract.sh` → `compose stop gateway api mailpit` → `CONFIRMA_RESTORE=sim scripts/pg/restore_dump.sh && scripts/pg/verify_restore.sh`.

### E6.6 Diferenças, riscos e decisões que dependem de você
1. **Senhas no cadastro × Supabase.** Para não quebrar `local/online/cloud` os campos de senha só somem em pg (`askPassword`). Remover para todos exigiria um GoTrue que aceite signup sem senha (não existe). **Decisão:** manter o dual até o corte E11, depois apagar o ramo Supabase.
2. **Ramo « telefone » do `authErrorMessage` removido** como pedido: nos alvos Supabase, onde o trigger de unicidade ainda existe, o erro « Database error saving new user » agora aparece como mensagem genérica (sem a dica de telefone).
3. **`PendingSignupNote`**: a nota do proprietaire só chega ao admin se a pessoa confirmar **no mesmo navegador**. Alternativa: a lista branca do `/signup` aceitar `note` (backend) — pede decisão/mudança fora da E6.
4. **Falha de rede no `redeem`** (não é `otp_expired`): o `ott` já saiu da URL (regra do pedido); o diálogo « Lien non traité » manda **reabrir o link do e-mail** (o jeton não foi consumido). Um recarregamento da página perde o `ott`.
5. **Backend `/password/change` com senha atual errada** aplica atraso progressivo: errar e tentar de novo em < N s dá « Trop de tentatives, réessayez dans N s » — correto, mas aparece em « Mon Profil ».
6. **`login_unlock`/`recovery` abrem sessão** (decisões do backend § 10.6) — o app apenas segue.
7. **`.env.prod`** tem `SUPA_URL_PG=''`: `DB_TARGET=pg` em build prod só depois do domínio/HTTPS (E11). **GitHub Pages** não consegue chamar o gateway local.
8. Não verificado: **UI no navegador** (regra: sem agente de navegador nesta etapa) — o build web compila e o contrato Dart cobre a camada de rede, mas as telas novas (`/choisir-mot-de-passe`, diálogos) só têm teste de widget.
