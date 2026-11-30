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
| **Storage** | ✅ **desde a E8b (ver abaixo)**. *(Estado da E6, superado:)* `StorageService.upload/uploadDocument/resolveUrl(privado)` lançavam `StorageUnavailableException` → `userMessage` mostra « Les photos et documents seront disponibles bientôt »; `downloadBytes(privado)` → `null` (ícone « imagem quebrada » no `PrivateImage`); `delete` é no-op; miniaturas desligadas. **Consequência prática: fotos (imóvel/chambre/pièce/inventário/observação de EDL), cofre de documentos e a GRAVAÇÃO de assinaturas (EDL/bail) não funcionam até a E8.** URLs públicas já gravadas continuam abrindo enquanto o `supabase_storage` local estiver de pé (são URLs absolutas do Supabase). Volta com a E8. |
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

---

## E8b — arquivos no alvo `DB_TARGET=pg` (Garage S3 via gateway) — 30/11/2026

> **Nada commitado, nenhum push.** `backend/`, migrations e contêineres `supabase_*` intocados. Só `frontend/`, `scripts/api/` e documentação. Os alvos `local/online/cloud` seguem **exatamente** pelo mesmo caminho de código de antes (ramo `else` do `StorageService`, testado: com `DB_TARGET=local/cloud` nada chega ao novo backend).

### E8b.1 O que mudou (A — cliente de arquivos)
| Peça | Onde | Notas |
|---|---|---|
| **`PgStorageApi`** | `frontend/lib/data/datasources/pg_storage_api.dart` (novo) | Mesmo padrão do `PgAuthApi`: `http.Client` injetável, sem `Supabase.instance` (exceto `fromEnv`). `upload` = `POST upload-url` → `PUT` ao Garage **com exatamente os cabeçalhos devolvidos** (sem `Authorization`/`apikey`; corpo em **bytes**, senão o `http` acrescenta `; charset` e quebra o SigV4) → `POST commit`. `signedUrl` (≤ 600 s), `downloadPrivate` (GET em fluxo com a sessão; 403/404 → `null`), `fetchPublic`, `remove` (`DELETE` com `prefixes`, blocos de 100). Timeouts em tudo (20 s JSON/leitura, 4 min no PUT) → **nunca spinner infinito**. Um **401 → um único `refreshSession` e uma 2ª tentativa**. |
| **`PgStorageRules`** | idem | Espelho do contrato § 12.3: **20 Mo** fotos públicas · **10 Mo** fotos de EDL · **2 Mo** assinaturas (PNG) · **10 485 760 B** cofre (PDF/JPG/PNG). O tipo é deduzido dos **OCTETS** (`sniffMime`: JPEG/PNG/WebP/PDF), não da extensão; gif/HEIC/HTML disfarçado são recusados **no cliente, sem rede**, com frase FR. |
| **`PgStorageException`** | idem | Frase **em francês já pronta** por `code` do backend (`file_too_large` com `max_bytes`, `file_type_not_allowed`, `invalid_upload`, `upload_not_found`, `forbidden` — frase única, sem oráculo —, 429 com `Retry-After`, 503 « momentanément indisponible », `network`). Nunca repassa o corpo (HTML de proxy/XML do S3). `userMessage` a repassa. **Substitui** `StorageUnavailableException` e o texto « Les photos et documents seront disponibles bientôt » (removidos). |
| **`StorageService`** | `storage_service.dart` | **Mesma API pública.** `usesOwnBackend` → delega; senão, código antigo intacto. `upload` rende URL pública `base + public_path` (mesma forma que no Supabase → `_pathFromPublicUrl` e `thumbnail_url` continuam valendo) ou `doc:<caminho do servidor>`. `uploadDocument(path:, folder:?)`: o **dossiê** vem de `folder` ou é deduzido do caminho (`coffre/…`, `etat_de_lieux/<id>/signatures/…`); o caminho devolvido é **o do servidor**. `resolveUrl`: foto de EDL → `sign` (cache em memória até `expires_in − 30 s`); **assinatura/cofre → exceção local `presign_not_allowed`, o servidor nem é chamado**. `downloadBytes`/`delete` por `/storage/v1`. Compressão > 4 MB (`_compressPhoto`) inalterada (a 4 MB cabe em qualquer limite). Nova `clearSessionCaches()` chamada no **logout** (`my_app.dart`). |
| `EnvConfig` | `env_config.dart` | `storageAvailable` **removido** (o Storage existe em todos os alvos). `imageTransformEnabled` continua **falso em pg** mesmo com `IMAGE_TRANSFORM_PG=true` (testado). |

### E8b.2 Armadilhas encontradas (e fechadas)
1. **`DocumentsLocataireDatasource.upload` ignorava o retorno de `uploadDocument`** e gravava `storage_path = DocumentRules.pathFor(...)` — em pg o servidor escolhe o nome, a linha apontaria para um arquivo inexistente (e o `purge`/limpeza de órfão apagaria o caminho errado). Agora grava `pathOfRef(ref)` (neutro para o Supabase: devolve o caminho dado). Provado no contrato real (o `documents_locataire_path_chk` aceita a linha).
2. **Cache de URLs assinadas por caminho, não por conta** (preexistente, achado pelo contrato real): depois de um logout, outro compte no mesmo navegador reutilizaria a URL assinada de uma foto de EDL. `clearSessionCaches()` + teste.
3. **Cache de URL assinada com TTL de 3600 s** era maior que o `expires_in` máximo do servidor (600 s): em pg a URL expiraria antes do cache. TTL = `expires_in − 30 s`.
4. **Assinatura importada da galeria** (`_addImage` → `uploadPng`) mandava um JPEG rotulado `image/png`; em pg (assinatura = PNG ≤ 2 Mo verificado nos octets) seria recusada. `SignaturesDatasource.normalizeSignatureImage` (só em pg): PNG conforme passa intacto (transparência), JPEG/WebP viram PNG reduzido por degraus (1600 → 300 px) até caber em 2 Mo.
5. **Mensagem de erro `Impossible d'ouvrir ce document.`** do visualizador do cofre → `Document indisponible : le fichier est introuvable.` (também para exceções de download).

### E8b.3 Referências quebradas (os 28 arquivos que não existem mais) — item 5
Novo widget **`PhotoUnavailable`** (`presentation/widgets/photo_unavailable.dart`): « Photo indisponible » com ícone, **só o ícone** em vignettes < 96×64 px, rótulo para leitor de tela sempre. Usado como **`errorWidget` padrão de `PublicPhoto`** (antes: `SizedBox.shrink`, um buraco invisível — vale também nos alvos Supabase, decisão registrada abaixo), em `PrivateImage` (« Signature indisponible » para assinaturas) e no visualizador do cofre. Sem imgproxy (pg) `PublicPhoto` faz **uma só requisição** por foto (original), sem « miniatura falha → original » (testado). **Limite honesto:** o navegador continua registrando o `404` de rede de cada referência quebrada no console — nenhum código do app consegue suprimir isso; o que some é o erro do Flutter e o spinner.

### E8b.4 Verificação (números medidos em 30/11/2026)
| Medida | Resultado |
|---|---|
| `fvm flutter analyze` (projeto inteiro, inclui `tool/`) | **No issues found** |
| Suíte Flutter (`--concurrency=2`, `systemd-run -p MemoryMax=5G`) | **1805 passaram, 7 ignorados conhecidos, 0 falhas** (1742 → **+63**: `pg_storage_api` 30, `storage_service_pg` 24, `photo_unavailable` 13, `signature_png` 4, `env_config` +1; − 9 do antigo `storage_unavailable`) |
| TDD | testes escritos antes (compilação vermelha: `PgStorageApi`/`clearSessionCaches`/`normalizeSignatureImage` inexistentes); **mutação**: removida a guarda « assinatura/cofre nunca viram URL » em `_resolveUrlPg` → 1 teste vermelho (restaurada) |
| **Contrato real** `scripts/api/e8b_contract.sh` (gateway + api + Garage + PostgREST + Mailpit; código real do app) | **4/4 verde, 35 passos OK** — foto → URL pública anônima (`max-age=31536000, immutable`) → remoção; gif/HTML recusados; assinatura sem cache (`no-store`, sem URL, só o dono, 401 sem token); cofre via `DocumentsLocataireDatasource.upload` real (caminho do servidor), dono lê, outro locataire e bailleur sem vínculo **403 com corpo idêntico ao de inexistente**, EDL sem assinatura do locataire 403 (anti-colheita), com assinatura 200, bailleur não apaga nem recebe URL (403/400), **substituição atômica** (antigo purgado, 403 ao bailleur), remoção; foto de EDL com URL assinada curta lida direto no S3, terceiro 403; **6 preflights CORS** com a origem do app (`upload-url`, `commit`, `sign`, GET `documents`, DELETE `photos`, PUT no S3 público) |
| Contrato E6 (`e6_contract.sh`) | **7/7** (o passo « Storage = 501 » foi atualizado: Storage → 401 sem token; Realtime continua 501) |
| `fvm flutter build web --dart-define=ENV=dev --dart-define=DB_TARGET=pg --no-wasm-dry-run` | **OK**, compilação JS **42,1 s** |
| RAM (`docker stats`, após o contrato) | api **213 MiB / 256** · gateway 21,5 MiB · Garage 7,8 MiB · PostgREST 30,5 MiB |
| Estado final | `api`, gateway e Mailpit **parados** (`compose stop`); Garage de pé (perfil `storage`); sandbox **restaurado com os dados reais**: `restore_dump.sh` + `verify_restore.sh` → **« TUDO OK »** (54/54 RLS). Objetos do Garage antes/depois do contrato: **18 (photos) / 16 (documents) → 18 / 16** (o teste apaga o que cria) |

### E8b.5 O que funciona agora no alvo `pg` × o que não
| Área | Estado |
|---|---|
| Fotos de imóvel/chambre/pièce/inventário/observação de EDL (upload, exibição, remoção) | ✅ |
| Cofre de documentos (upload PDF/JPG/PNG, leitura pelo dono e pelo bailleur ligado, substituição atômica, remoção), import DossierFacile (PDF) | ✅ (via contrato real) |
| Assinaturas (gravação, cópia para o EDL, leitura sem cache, PDFs) | ✅ |
| Referências antigas quebradas | placeholder « indisponível » ✅ (as 28 continuam sem arquivo; ver decisão 1) |
| Miniaturas | ❌ não existem (Garage sem imgproxy): original servido (limite 20 Mo por foto, mas o app comprime a ≤ 4 MB) |
| **Realtime** | ✅ desde a **E9b** (SSE, ver seção abaixo) *(estado da E8b: desligado)* |
| **UI no navegador** | ⚠️ **não verificada** (regra: sem agente de navegador). CORS provado por preflight com os cabeçalhos exatos do app, **não** por um `fetch` real do Flutter web |

### E8b.6 Diferenças de contrato, riscos e decisões que dependem de você
1. **As 28 referências**: continuam quebradas (placeholder). `CONFIRMA_LIMPAR_REFS=sim scripts/pg/report_dangling_storage_refs.sh` (E8a) anularia as das tabelas de EDL/imóvel/chambre; `user_signatures` (4) e `Documents_Locataire` (3 linhas) continuam decisão sua.
2. **`PhotoUnavailable` como padrão também nos alvos Supabase** (`PublicPhoto` sem `errorWidget` mostrava um buraco): mudança visual deliberada e pequena; fácil de restringir a `pg` se preferir paridade estrita.
3. **gif e HEIC**: gif recusado só em pg (limite do contrato E8a); nos alvos Supabase `_mimeType` não foi tocado. HEIC que o picker não converta → « Format non accepté » (frase FR) em pg.
4. **Subida do `commit`**: `upload-url` + PUT sem `commit` deixa um objeto em `incoming` (expira em 1 dia no Garage — **expiração ainda não observada**, E8a). O contrato deixa 1 desses por execução (o slot do preflight do PUT).
5. **`pubspec.yaml`**: `flutter_cache_manager ^3.4.1` declarado como dependência direta (já vinha por `cached_network_image`; lock 3.5.0): `PublicPhoto` expõe um `BaseCacheManager` (`@visibleForTesting`) para simular fichiers perdidos sem rede.
6. **Não verificado**: fetch real do Flutter web (CORS), PUT atrás de um proxy de produção que reescreva o corpo, fotos > 10 Mo de EDL vindas de câmeras que a compressão não consiga ler, `Retry-After` real do 429 em UI.
7. Dívida preexistente (RGPD, F1): `delete-account` continua sem apagar os arquivos do cofre — agora em Garage (o backend de E8a não cobre).


---

## E9b — tempo real no alvo `DB_TARGET=pg` (SSE do backend, E9a) — 30/11/2026

> **Nada commitado, nenhum push.** `backend/`, migrations, contêineres `supabase_*` e Coolify não foram tocados. Só `frontend/`, `scripts/api/e9b_contract.sh` e esta documentação. Os alvos `local`/`online`/`cloud` mantêm **exatamente** o caminho Supabase (`_tables`, canais `postgres_changes`, `enabled`).

### E9b.1 O que mudou
| Peça | Onde | Notas |
|---|---|---|
| Parser SSE **puro** | `lib/data/cache/sse_frame_parser.dart` (`parseSse`) | `\n`/`\r\n`/`\r`, `data:` multilinha, `id:`/`retry:`, comentários (`: hb`), BOM, UTF-8 multi-byte cortado entre chunks. **Sem `async*`** de propósito: cancelar um gerador suspenso num `await` só propagaria o cancelamento no próximo `yield` (nunca, num fluxo silencioso) |
| Sinais + decisões puras + backoff | `lib/data/cache/realtime_protocol.dart` | quadro → `RealtimeChange/Resync/Ready/Bye`; `prefixesToInvalidate(signal, tables)`; `RealtimeBackoff` 1→30 s, jitter equilibrado (½–1×); 429: piso 30 s, até 5 min, respeita `Retry-After`, jitter só para cima |
| Cliente do fluxo | `lib/data/cache/realtime_sse_client.dart` (`RealtimeSseClient`) | `package:http` (fetch/ReadableStream no web), `Authorization: Bearer`, `Accept: text/event-stream`, `Last-Event-ID`. Um `http.Client` novo por conexão; geração (`_gen`) invalida callbacks de conexões substituídas; `runZonedGuarded` por conexão (AbortError do navegador não vira erro não capturado). Tudo temporal é injetável |
| Serviço | `lib/data/cache/realtime_service.dart` | `transportFor(DbTarget)`: `pg` → SSE, resto → Supabase. `change` → `_invalidate({prefixo})` (mesmo comportamento de antes); `resync`/`ready resumed:false` → os 3 prefixos com **uma** subida da revisão global + uma por entidade (uma tela que observa várias entidades não recarrega 3×). Singleton agora substituível em teste (`debugInstance`, `RealtimeService.custom`) e `Supabase.instance` só é tocado nos caminhos Supabase/token |
| `EnvConfig.realtimeAvailable` | `config/env_config.dart` | verdadeiro em **todos** os alvos |
| **Correção de um defeito latente do mixin** | `realtime_refresh_mixin.dart` | `addPostFrameCallback` **não agenda quadro**: numa tela ociosa o refresh ficava preso até o próximo gesto. Agora também chama `scheduleFrame()` (o teste de fluxo ficou vermelho sem isso). Vale também para os alvos Supabase (só melhora) |

### E9b.2 Comportamento resiliente (decisões)
- **Jeton**: sempre o **atual** (`currentSession`; renovado se expira em < 30 s). Reabertura **proativa 20 s antes do `exp`** (de `ready.expires_at`), reabertura imediata em `tokenRefreshed` (`onAuthStateChange`) e **imediata** em `bye token_expired` (fluxo normal a cada ~15 min). Com `Last-Event-ID` o servidor rejoga o que faltou.
- **`ready resumed:true` NÃO invalida o cache** (interpretação do contrato § 13.2: o servidor já reenviou; invalidar a cada rotação do jeito anularia o anel de replay). Invalida: `resync`, `ready resumed:false` (conexão nova ou cursor não retomado) e `change` ilegível. `resync` também zera o cursor local.
- **Backoff só zera após conexão estável** (≥ 5 s depois do `ready`), não no `ready` em si — desvio deliberado do texto « zerar depois de um ready », para que um servidor que aceita e fecha na hora não seja chamado a cada 1 s.
- **401**: uma renovação de sessão (`refreshSession`) e nova tentativa na hora; 2º 401 seguido ou renovação falha → **para** (`unauthorized`; o fluxo `onAuthStateChange`/« session expirée » existente cuida do resto — não há `signOut` aqui). **429**: espera longa (≥ 30 s + jitter, `Retry-After`), crescente. **404/501**: para (`unsupported`). **5xx/rede**: backoff.
- **Sessão limitada** (« définir mot de passe »): `PgAuthFlow` nunca a entrega ao `setSession`, logo `currentSession == null` → o provedor devolve `null` → **nenhuma requisição**. Provado também no contrato real (token limitado → 401 → para).
- **Veilador de silêncio**: 45 s sem nenhum byte (heartbeat é de 15 s) → derruba e reconecta (conexão meio-aberta / proxy que tampona). Timeout de conexão (20 s) só nos cabeçalhos, nunca no corpo.
- **Logout/`stop()`**: cancela assinatura, fecha o cliente, limpa timers e curso (o próximo `start()` pode ser de outra conta), `DataCache.clear()`. Parada interna (sem sessão/401/501) devolve o serviço a « parado »: um novo `start()` tenta de novo.
- Nenhum jeton em log, em mensagem de erro ou em URL.

### E9b.3 Verificação (números medidos em 30/11/2026)
| | |
|---|---|
| Testes novos | parser 16 · protocolo 17 · cliente SSE 30 (relógio e servidor falsos) · serviço 13 · fluxo ponta a ponta com a sonda de messagerie 1 · env/storage atualizados. Mutação: remover a trava « 1 renovação por 401 » derrubou o teste de 401 |
| `fvm flutter analyze` | **No issues found** |
| Suíte completa (`--concurrency=2`) | **1882 verdes, 7 ignorados** (era ≥ 1805) |
| Contrato REAL (`scripts/api/e9b_contract.sh`, gateway + api + PostgREST + Mailpit + sandbox, 3 testes) | **3/3** : A (o app, `RealtimeService.instance` com o fio padrão e a sessão do `Supabase.instance`) recebe o `Messages` inserido por Camille via PostgREST sob RLS (cache `messages:` invalidado, `notifications:` intacto, revisão global +1); **C só recebe o seu** (1º `change` de C = a Notification dele; A e Camille não recebem o de C); `Demandes_Contact` UPDATE → A e Camille, não C; `reconnectNow()` → `ready resumed:true`; `stop()` → nada mais chega; sessão limitada e token ruim → 401 e para; sem sessão → nenhuma requisição; 6ª conexão do usuário → 429 e espera longa |
| `build web --dart-define=DB_TARGET=pg --no-wasm-dry-run` | **OK**, 41,6 s |
| Estado final | `api`, gateway e Mailpit **parados**; Garage e PostgREST de pé; sandbox **com os dados** : `verify_restore.sh` → « TUDO OK » |

### E9b.4 O que passa a funcionar ao vivo no alvo `pg` × o que não está provado
- ✅ Messagerie (fil de discussão e pastilhas), notificações do dashboard e demandes se atualizam sozinhas, só para quem a RLS deixa ler (os eventos chegam por destinatário; o conteúdo continua vindo do PostgREST).
- ⚠️ **Não verificado**: `fetch`/`ReadableStream` real do Flutter **web** contra este servidor (sem agente de navegador; o contrato roda no Dart VM com `IOClient`; o build web só prova que compila); proxy do Coolify/Traefik com *buffering* de SSE ou *idle timeout* < 15 s; reconexão sob queda real da rede (o teste usa relógio falso; o `docker restart` do Postgres da E9a prova o lado do servidor).
- A `MessagerieView` real não monta num teste sem Supabase: a cadeia SSE → serviço → cache → `RealtimeRefreshMixin` → tela é provada com uma **sonda** que replica o contrato dela (`watchedEntities {'demandes','messages'}`, leitura via `DataCache`); o contrato real cobre o serviço com o fio padrão.

### E9b.5 Riscos e decisões que dependem de você
1. **Hot restart do Flutter** em < 15 s pode dar 429 (teto 5 conexões/usuário, `Retry-After` 10 s no servidor; o cliente espera ≥ 30 s). Mudar para « expulsa a mais antiga » é no backend (§ 13.8.7).
2. `ready resumed:false` na 1ª conexão invalida os 3 prefixos → **uma releitura extra** logo após o login (inofensiva; cobre o intervalo entre a carga inicial e o stream).
3. Um `tokenRefreshed` reabre o fluxo (mesma conta, cursor mantido); abas múltiplas somam conexões (cada aba conta nas 5 do usuário).
4. Backoff « zera após estável » (§ E9b.2) e « `resumed:true` não invalida » interpretam o contrato § 13.2/13.7 — me diga se prefere a leitura literal.
