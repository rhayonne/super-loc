# PATTERNS_BACKEND — como se escreve o backend (Java 25 / Spring Boot 4.2.0)

> Equivalente de `docs/PATTERNS.md` (front). Projeto: `backend/api/`. Decisão e medições: [infra/BACKEND_SPRING.md](infra/BACKEND_SPRING.md). Contrato de auth: [infra/MIGRATION_POSTGRES.md § 16](infra/MIGRATION_POSTGRES.md). **Atualize este arquivo em toda etapa.**

## 1. Como rodar (tudo em Docker; o host só tem Java 21)
| Tarefa | Comando |
|---|---|
| Qualquer goal do Maven | `sg docker -c "scripts/api/mvn.sh <goal>"` (imagem Maven + JDK 25 fixada por digest; cache no volume `habitafrance_m2`) |
| Portão completo (formatação + testes + ArchUnit + integração + JaCoCo) | `sg docker -c "scripts/api/verify.sh"` (exige o sandbox Postgres de pé) |
| Rápido, sem banco (hook de pré-commit, só se o sandbox estiver desligado) | `sg docker -c "scripts/api/verify.sh --quick"` |
| Corrigir formatação | `sg docker -c "scripts/api/mvn.sh spotless:apply"` |
| Subir o serviço | `sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml --profile mail up -d --build mailpit api"` |
| Smoke (curl + Mailpit) | `sg docker -c "scripts/api/smoke.sh"` |
| Contrato com o `gotrue-dart` real | `cd scripts/api/contract && dart pub get --offline && dart run gotrue_contract.dart http://127.0.0.1:54430/auth/v1` |
| Gate do hash bcrypt do dump | `sg docker -c "scripts/api/legacy_login_gate.sh"` |
| RAM | `sg docker -c "scripts/api/measure_ram.sh"` |
| Smoke das rotas `/functions/v1` (E4) | `sg docker -c "scripts/api/smoke_functions.sh"` (api + mailpit + sandbox de pé) |
| Testes SQL do papel `app_api` / `app_fn` (E4) | `sg docker -c "scripts/pg/run_pg_tests.sh"` (inclui `pg_t20_app_fn.sql`, `pg_t21_signup_senha_depois.sql` (E4c), `pg_t22_perfil_na_confirmacao.sql`, `pg_t23_purge_nao_confirmadas.sql` e `pg_t23b_purge_concorrencia.sh` (E4d)) |
| **Os ITs assumem o sandbox VAZIO**; com os dados reais (E5) carregados: `CONFIRMA_RECRIAR_SANDBOX=sim scripts/pg/rebuild_sandbox.sh` → testes → **no fim** `CONFIRMA_RESTORE=sim scripts/pg/restore_dump.sh` + `scripts/pg/verify_restore.sh` (« TUDO OK ») | (o `rebuild` também remove `api`/`mailpit`: suba de novo com `--profile mail up -d --build mailpit api`) |

Os testes de integração (`*IT`) usam o **sandbox Postgres** (`habitafrance_pg_db`) como o papel `app_api` — o mesmo de produção, **sem DML em tabelas**. Cada teste cria usuários com e-mail único e os apaga (`app_auth.user_delete`).

**Fixtures da E4 (`src/test/.../support/World.java`):** os ITs das funções precisam de EDL, recettes, visitas, super_admin e vínculos de entreprise, que `app_api` não pode criar. O `World` conecta como **`postgres`** (só em `src/test`; a senha chega por NOME em `DB_ADMIN_PASSWORD`, que `scripts/api/mvn.sh` lê de `POSTGRES_PASSWORD` do `.env` — nunca versionada), cria atores com **sessão e JWT reais** (`app_auth.session_create` + `AccessTokenIssuer`) e apaga tudo no `close()`. O código de produção continua só com `app_api`.

## 2. Estrutura (pacote por funcionalidade; `shared/` = usado por 2+)
```
fr.habitafrance
├── ApiApplication
├── shared/                      # NUNCA depende de uma funcionalidade (ArchUnit)
│   ├── config/     AppProperties, RateLimitProperties, SharedConfig (beans)
│   ├── error/      ErrorCode, ApiException, ErrorBody, GlobalExceptionHandler (@RestControllerAdvice), ProblemWriter
│   ├── mail/       MailSender (porta), SmtpMailSender, BackgroundMailSender, LinkFactory, MailLayout, DurationFr
│   ├── model/      Email, InvalidEmailException (objetos-valor usados por 2+ funcionalidades)
│   ├── ratelimit/  RateLimiter (porta), InMemoryRateLimiter
│   ├── security/   SecurityConfig, BearerTokenFilter, RateLimitFilter, AccessTokenVerifier (porta), MinimumLatency
│   └── web/        ClientIpResolver, ApiVersionHeaderFilter, RequestSizeLimitFilter
├── auth/                        # substitui o GoTrue
│   ├── controller/ SignupController, TokenController, LogoutController, UserController, RecoverController, RedeemController,
│   │               PasswordChangeController, HealthController, AuthMapper (modelo -> DTO), RequestContexts
│   ├── service/    interfaces (PasswordLoginService…) + Default* ; portas: PasswordHasher, AccessTokenIssuer, TokenGenerator;
│   │               colaboradores: SessionOpener, SessionGuard, AuditTrail, RecoveryMailComposer
│   ├── repository/ UserRepository, SessionRepository, OneTimeTokenRepository, AuditRepository + Jdbc* (funções de app_auth)
│   ├── security/   ArgonBcryptPasswordHasher (+ Argon2Scheme, BcryptScheme, HashingGate), JwtAccessTokenService, SecureTokenGenerator
│   ├── model/      records imutáveis: UserId, SessionId, ClearPassword, PasswordHash, RefreshToken, OneTimeToken, AuthUser…
│   ├── dto/        entradas/saídas HTTP (records) — nunca o modelo
│   └── config/     AuthProperties, AuthConfig
└── invitation/                  # substitui o convite da edge function invite-locataire
    ├── service/    InvitationService, DefaultInvitationService, InvitationMailComposer
    └── model/      InviteCommand, ResendCommand, InviteResult
```
### Funcionalidades acrescentadas na E4 (as 10 edge functions Deno, portadas)
```
├── compte/            # perfis de negócio (Users_Client) e administração de contas
│   ├── model/         TypeCompte (enum: gestionnaire / administrateur / plateforme), Profil, Appelant, AdminAction
│   ├── repository/    ProfilRepository -> app_fn.profiles_get / profile_by_email
│   ├── service/       CallerResolver (JWT + SESSÃO VÁLIDA agora -> Appelant), AccountAdminPolicy (pura), AccountAdminService (manage-user-auth), AccountDeletionService (delete-account)
│   └── controller/    ManageUserAuthController, DeleteAccountController   (POST /functions/v1/...)
├── edl/               # états des lieux: o acesso é SEMPRE decidido pela RLS do chamador
│   ├── model/         EdlContext
│   ├── repository/    EdlRepository (visibilidade = leitura com os direitos do chamador; contexto = app_fn.edl_context)
│   └── service/       EdlAccess (visibleContext: 403 se a RLS não mostra a linha)
├── audit/             # log-connection e record-signature-audit
│   ├── model/         SignatureFingerprint (hash FORMATO-DENO, golden test), SignerRole, UserAgentInfo
│   ├── service/       ConnectionLogService, SignatureAuditService, SignerRoleResolver (papel deduzido do EDL, nunca do corpo)
│   └── repository/    ConnectionLogRepository, SignatureAuditRepository (só INSERT, por app_fn.*)
├── notification/      # notify-edl, notify-activation, notify-proprietaire (pública), notify-rendezvous, send-quittance
│   ├── service/       um serviço por função + um *MailComposer por e-mail (MailDocument: tudo escapado)
│   ├── repository/    VisiteRepository, RecetteMailRepository (claim/release 24 h), PlatformSettingsRepository
│   └── model/         NotifyResult, EdlEvent, EdlNotice, QuittanceDocument, ...
└── invitation/        # + invite-locataire (create / resend / del / test)
    ├── service/       InvitationPolicy (pura), InviteLocataireService (autorização + orquestração), InvitationService (cria conta + link + e-mail)
    └── controller/    InviteLocataireController
```
`shared/` ganhou: `repository/` (`CallerRights`, `JdbcCallerRights`, `UuidArrays`), `mail/` (`DevMailOverride`, `MailSubject`, `MailDocument`), `ratelimit/Throttle`, `web/FunctionsPath`.
`temps_reel/` (E9a, § 11). Futura: `planification/` (E10). Domínio em **francês** como o banco, técnico em inglês, **comentários em português**.

## 2b. Como o backend fala com o banco (E4) — e por que NÃO existe `service_role`
| Operação | Mecanismo | Garantia |
|---|---|---|
| Auth (E3) | `app_auth.*` (SECURITY DEFINER, só `app_api`) | `app_api` sem DML |
| **Ler com os direitos do chamador** (« esse EDL é visível a ele? ») | `CallerRights.read(userId, db -> ...)`: `BEGIN READ ONLY; SET LOCAL ROLE authenticated; set_config('request.jwt.claims', ..., true)` — a mecânica do PostgREST | a **RLS decide**; transação somente-leitura; tudo `LOCAL` (nada vaza para a conexão do pool: IT prova `current_user='app_api'` e claims vazios depois de commit **e** de exceção) |
| **Operações de serviço** (perfil de OUTRO usuário, gravar `connection_logs`/`signature_audit`, marcar convite, ler preneurs/Recettes/Platform_Settings) | **funções `app_fn.*`** (SECURITY DEFINER, `search_path=''`, dono `app_fn_owner` NOLOGIN com privilégios mínimos por coluna, EXECUTE só `app_api`), chamadas **sem claims** (os triggers de guarda confiam em `auth.uid() IS NULL`) | uma operação por função; `pg_t20_app_fn.sql` prova: `app_api` sem privilégio em nenhuma tabela, não é `service_role`, não herda `authenticated` |
| Anti-spam de quittance | `public.claim_quittance_email / release_quittance_email` com EXECUTE concedido SÓ a `app_api` | reserva atômica 24 h |
`app_api` é membro de `authenticated` **com `INHERIT FALSE, SET TRUE`** (só pode trocar de papel, não herda). Script: `infra/docker/pg/post/20-app-fn.sql` (idempotente; **não** vai ao Supabase). **Antes de toda leitura com direitos do chamador o serviço valida a SESSÃO** (`CallerResolver` -> `SessionGuard`): o hook `pre_request` do PostgREST não roda aqui.

## 3. Regras de camada (o build FALHA se violar — `ArchitectureTest`)
- `controller → service → repository`, uma só direção. Controller **nunca** chama repository; **sem regra de negócio** no controller (só validação, mapeamento DTO e status).
- Acesso a banco (`java.sql`, `org.springframework.jdbc`) **só** em `repository` e `config`.
- `service` não conhece HTTP (`jakarta.servlet`, `org.springframework.web/http`): erros são `ApiException(ErrorCode)`; o status vem do código.
- `model` é puro (só `java.*`); `dto` não depende de `model`/`service`/`repository` (o mapeamento é no controller: `AuthMapper`).
- `shared` não depende de funcionalidade; sem ciclos entre pacotes de funcionalidade.
- Injeção **por construtor** (nada de `@Autowired` em campo); sem `System.out`/`java.util.logging`; sem `throw new RuntimeException()` genérica.
- **`@Transactional` PROIBIDO em `fr.habitafrance.auth..`** (§ 16.1 do contrato): `refresh_rotate` (REUSE) e `login_failed` só valem se a transação **comitar**; cada chamada a uma função de `app_auth` é autocommit e o `status` vira HTTP **depois**.
- Objetos-valor `record` imutáveis, com `toString` **mascarado** para segredos (`ClearPassword`, `PasswordHash`, `RefreshToken`, `OneTimeToken`, `AccessToken`, `Email`).

### Regras da E4 (também no `ArchitectureTest`)
- `shared` não depende de `compte/edl/audit/notification/invitation`; sem ciclos (`invitation → compte,edl,auth`; `notification → compte,edl,auth`; `audit → compte,edl`; `compte → edl,auth`).
- **JDBC só em `..repository..`/`..config..`** — também `shared.repository`.
- **Migrations futuras: novas tabelas devem referenciar `public."Users_Client"(id)`, NUNCA `auth.users`** (decisão 30/11/2026): `auth.users` virou `app_auth.users`, privada, e some de vez no corte (E11); `Users_Client.id` é o mesmo UUID (FK em cascata já existente) e é o que as políticas RLS e o PostgREST enxergam. Código novo também não deve citar `auth.users` em SQL/funções.

## 4. Como adicionar um endpoint com TDD (vermelho → verde → refatorar)
1. **Vermelho (comportamento):** escreva o teste do serviço (`*ServiceTest`, Mockito, sem Spring) que descreve a regra e **rode-o** — falha (não compila ou não passa). Guarde a saída.
2. **Vermelho (HTTP):** escreva/estenda o `*IT` (MockMvc + sandbox) com o contrato JSON e os códigos de erro; rode — falha.
3. **Verde:** o mínimo — interface do serviço + `Default…`, depois repository (função SQL de `app_auth`; **nunca** DML direto), depois DTO + controller fino.
4. **Refatore** com os testes verdes; `scripts/api/mvn.sh spotless:apply`; `scripts/api/verify.sh` (ArchUnit + JaCoCo bloqueantes).
5. Atualize este arquivo e `docs/infra/BACKEND_SPRING.md`.
Pirâmide: unitários (serviços/domínio) > fatia (`@WebMvcTest`: `TokenControllerTest`) > integração (`*IT` no sandbox) > smoke/contrato (curl, `gotrue-dart`).

### 4b. Rotas `/functions/v1/<nome>` (substitutas das edge functions)
Compatibilidade com o `functions_client` 2.7.1 (lido em `~/.pub-cache`): (1) só decodifica o corpo se `Content-Type == application/json` → nestas rotas **o erro é `application/json`** (não `problem+json`) com a chave **`error`** (o app faz `data['error'] as String`) + as chaves RFC 9457 de sempre; (2) o `Jackson` global é **snake_case**, as funções são **camelCase** → todo DTO de função usa `@JsonProperty("camelCase")` e os ITs afirmam as chaves exatas (`emailSent`, `documentHash`, `activationLinkIsPlaceholder`...); (3) `smtpError` nunca traz o texto cru do SMTP: mensagem fixa. Segurança: rota exige o NOSSO JWT (401 sem ele) **e** sessão válida; a única pública é `notify-proprietaire` (limite por IP e por e-mail). Cada `controller` só faz parse/validação de entrada/mapeamento; a decisão (quem pode) está em classes **puras** (`AccountAdminPolicy`, `InvitationPolicy`, `SignerRoleResolver`) com 100 % de cobertura.

## 5. Modelo de erro
`@RestControllerAdvice` (`GlobalExceptionHandler`) devolve **`ProblemDetail` (RFC 9457)** com as chaves extras que o `gotrue-dart` lê: `code`, `error_code`, `msg`, `message` (+ `weak_password.reasons` quando for o caso), mais `x-supabase-api-version: 2024-01-01` em **toda** resposta (inclusive erro, inclusive 401/429 escritos por filtros via `ProblemWriter`). Regras: nunca stack trace, nunca texto de exceção interna, nunca dado pessoal; o log leva só a **classe** da exceção. **5xx = retentável pelo cliente** (não desloga); qualquer 4xx num refresh desloga → falha interna **nunca** vira 4xx.

## 6. Segurança (resumo; detalhes no relatório da E3)
argon2id (`m=19456 KiB, t=4, p=1`, ~31 ms medidos) + bcrypt legado só para verificar; semáforo de 2 hashes (`HashingGate`) e **hash fictício** para igualar o tempo; **atraso progressivo no login por (IP + conta)** (1 s, 2 s, 4 s... teto 300 s; `ProgressiveLoginDelay`) em vez de bloquear a conta — o dono entra de outro IP; **`/signup` neutro** (200 idêntico para e-mail novo/existente, piso de latência 120 ms, 429 por e-mail) com **confirmação de e-mail obrigatória** (link de uso único; `email_not_confirmed` só depois da senha CERTA); JWT HS256 (chave do `.env`, ≥ 64 bytes; só HS256; `aud`, `role`, `session_id` obrigatórios) **e** checagem de sessão em toda rota (`SessionGuard`); tokens opacos de 32 bytes, só o SHA-256 vai ao banco; rotação de refresh com detecção de reuso; rate limit por IP (filtro) e por e-mail (serviço); CORS por lista (`ALLOWED_ORIGINS`), sem credenciais; cabeçalhos (nosniff, frame DENY, CSP `default-src 'none'`, HSTS, no-referrer, no-store); corpo ≤ 16 KiB; e-mail de recovery em segundo plano + piso de latência de 40 ms; **o link do e-mail nunca aparece em resposta nem em log**; `redirect_to` só de origem permitida (`LinkFactory`).

## 7. Configuração
Tudo por ambiente (`.env` → compose → `application.yml`); **nenhum segredo versionado**. Chaves em `.env.example`. Obrigatórias: `APP_API_PASSWORD`, `AUTH_JWT_SECRET` (≥ 64 bytes; é a mesma do `PGRST_JWT_SECRET`). O serviço **recusa subir** com segredo fraco ou ausente.
E4/E4b: `FORM_NEW_PROPRIETAIRE` (destino do aviso de novo proprietaire, vazio = super admin), `AUTH_LOGIN_DELAY_BASE_SECONDS` (1) e `AUTH_LOGIN_DELAY_MAX_SECONDS` (300) — **substituem** `AUTH_LOGIN_MAX_ATTEMPTS`/`AUTH_LOGIN_LOCK_SECONDS` (o bloqueio de 15 min deixou de existir); `api.auth.signup-min-millis` (120). Só nos testes: `DB_ADMIN_PASSWORD` (= `POSTGRES_PASSWORD`, passado por nome pelo `mvn.sh`).

## 8. E4c — convenções acrescentadas (30/11/2026)
- **Cadastro sem senha.** `SignupService.signup(email, meta, redirect, ctx)` não conhece senha (`SignupRequest` não tem o campo: o Jackson descarta qualquer `password`). A primeira senha é `PasswordSetService` (`POST /auth/v1/password/set`), que só aceita a sessão **limitada** (`SessionOrigin.CONFIRMATION`, `isSetupOnly()`). A regra « uma vez, só sem hash » mora no SQL (`app_auth.password_first_set`), nunca só em Java.
- **Duas checagens de sessão, por desenho.** `SessionGuard.requireValid` = sessão NORMAL (a limitada é recusada; é a base de `CurrentUserService.current`, logo de **toda** rota `/functions/v1/*` via `CallerResolver`); `requireValidForSetup` aceita também a limitada e só serve a `GET /user` (`currentOrSetup`) e `/password/set`. **Nova rota autenticada = `current`/`requireValid`, nunca `currentOrSetup`.** O mesmo vale no banco: `session_valid` (hook do PostgREST + backend) × `session_valid_setup`.
- **Teto por conta** (`AccountFailureCap`, `InMemoryAccountFailureCap`, `AccountUnlockService`): conta TODA falha de login pela string do e-mail (exista a conta ou não); desafio dispara uma vez; só o link `login_unlock`/`recovery` o desfaz (`DefaultRedeemService` chama `cap.clear`). O trabalho de enviar o link roda no `backgroundExecutor` (bean em `SharedConfig`), nunca na thread da requisição.
- **Propriedades novas** em `ProtectionProperties` (`api.auth.protection.*`; não mexa em `AuthProperties`, construída por posição nos testes): `setupSessionTtlSeconds`, `failureCap`, `minDistinctIps`, `failureWindowSeconds`. Env: `AUTH_SETUP_SESSION_TTL_SECONDS`, `AUTH_ACCOUNT_FAILURE_CAP`, `AUTH_ACCOUNT_FAILURE_MIN_IPS`, `AUTH_ACCOUNT_FAILURE_WINDOW_SECONDS`.
- **`notify-edl`**: `accepte`/`addition` exigem `caller ∈ edl.tenantIds()`; a recusa usa `EdlAccess.DENIED_MESSAGE` (a mesma de « a RLS não mostra o EDL »: nunca crie uma mensagem de recusa nova que distinga os casos).
- **SQL das etapas**: `infra/docker/pg/post/` roda `10` → `20` → `30` em ordem, cada um idempotente; função que **muda de colunas de retorno** precisa de `DROP FUNCTION IF EXISTS` (senão o `10`, reexecutado antes do `30`, quebra). Funções novas em `app_auth` repetem o laço de privilégios do fim do arquivo (o `T15` pega o esquecimento).
- **TDD desta etapa:** o IT adverso é o que acha o erro de configuração (o vazamento da sessão limitada em `/functions/v1/*` só apareceu no IT, não nos unitários): para toda regra de acesso nova escreva primeiro o IT « quem NÃO deve entrar » e só depois o caminho feliz.

## 9. E4d — convenções acrescentadas (30/11/2026)
- **`Users_Client` só nasce quando o e-mail está confirmado** (`40-auth-e4d.sql`): dois gatilhos em `app_auth.users` (INSERT já confirmado; UPDATE `email_confirmed_at` NULL → NOT NULL) chamam `public.handle_new_auth_user()`, **idempotente** (perfil existente = `RETURN`, nunca `ON CONFLICT DO UPDATE`). **Código novo nunca assume que o perfil existe logo após o `/signup`**; quem precisa dele deve ter passado pelo `/redeem`. Convite/admin (`create_user(..., p_confirmed => true)`) continuam com perfil imediato. Gatilhos novos em `app_auth.users` ficam **`tgenabled='O'`** (a restauração do dump roda sob `replica`; `ENABLE ALWAYS` a quebraria).
- **Telefone em conflito** só é descartado na confirmação (UPDATE), nunca no INSERT de convite/admin; o evento de auditoria **não guarda o número**. Não crie resposta/mensagem que distinga « telefone usado » no `/signup` ou no `/redeem`.
- **Tarefas periódicas = `shared.scheduling.ScheduledTask`** (`name`, `every`, `run`). A classe só delega a um serviço; **ninguém agenda** até a E10 (sem `@Scheduled`/`@EnableScheduling`/`pg_cron`). Serviço de manutenção: logue **só contagens** (nunca e-mail/id).
- **Purga** (`UnconfirmedAccountPurge`): janela `AUTH_PURGE_UNCONFIRMED_DAYS` (padrão 7, **< 1 → a subida falha**; o banco também recusa), lote `AUTH_PURGE_BATCH_SIZE` (padrão 500, 1..1000). Em SQL: nunca toca conta confirmada/importada/convidada, com senha, com `Users_Client` ou com link válido.
- **Privilégio mínimo para funções de `app_fn` que tocam `app_auth`:** `GRANT` por coluna ao `app_fn_owner` (e só o que a função lê/apaga) + teste `T23g` provando que nada além disso foi concedido. Não conceda INSERT/UPDATE nem acesso a `sessions`/`refresh_tokens`.
- **`verify_integrity.sql`:** o 1:1 `Users_Client` × `app_auth.users` vale **entre contas confirmadas**; pendentes sem perfil são legítimas e só contadas.
- **TDD desta etapa:** vermelho observado nas duas direções (a função antiga **travava a confirmação** com telefone duplicado; testes antigos que afirmavam o comportamento velho foram reescritos de propósito). Para uma purga/regra destrutiva, **mutação**: apague cada cláusula de segurança e confira que o teste cai — a conta « confirmou, ainda sem senha, sem perfil » só apareceu depois de a mutação do critério « e-mail não confirmado » passar despercebida.

## 10. E8a — arquivos (`fichier/`, Garage/S3) — convenções acrescentadas (30/11/2026)
```
fichier/
├── model/       ObjectPath (caminho validado), BucketName, FileType (+ assinatura binária), StorageArea (limites/tipos), StorageObject (área + dono + cache), UploadDestination (pasta lógica -> nome do SERVIDOR), UploadTicket…
├── dto/         UploadUrlRequest/Response, CommitRequest/Response, SignRequest/Response, RemoveRequest, RemovedFile
├── service/     FileAuthorizer + PolicyFileAuthorizer (uma AreaPolicy por área), TicketCodec/HmacTicketCodec, Upload/Download/RemovalService (Default*)
├── repository/  FileStore (PORTA) + S3FileStore (AWS SDK v2), FileAccessRepository + Jdbc* (predicados SQL com os direitos do chamador)
├── controller/  StorageController (/storage/v1/object/…)
└── config/      StorageProperties, StorageConfig (beans, @Lazy(false) na chave de recibos), StorageAvailabilityFilter (503 sem configuração)
```
- **Quem pode o quê = `AreaPolicy`**, uma por prefixo (as 11 políticas de `storage.objects` viram 4 classes). **Nova área/prefixo = nova `StorageArea` + nova `AreaPolicy` + IT « quem NÃO deve »**; área sem política é negada. `StoragePolicyDriftIT` falha se uma política SQL de `storage.objects` mudar.
- **Nomes de objeto são do servidor** (`<pasta>/<uid do JWT>/<hex>.<ext>`); o cliente só escolhe a pasta lógica. Todo caminho que chega passa por `ObjectPath`/`StorageObject.parse` (nada de `String` solta); id de EDL só numérico (≤ 18 dígitos) antes de qualquer predicado SQL.
- **Upload = `upload-url` + PUT direto + `commit`** (staging privado `incoming`; o commit valida tamanho, tipo e assinatura binária e COPIA; nunca sobrescreve). **Nunca** ponha o staging em bucket público.
- **O SDK da AWS só existe em `repository`/`config`** (ArchUnit); o serviço fala com a porta `FileStore` (testes de serviço usam `InMemoryFileStore`; o adaptador é provado contra o Garage real em `S3FileStoreIT`).
- Assinaturas e cofre: **sem URL assinada**, só leitura em fluxo com `no-store`. Download é fluxo em blocos (`InputStreamResource`), nunca `readAllBytes` (heap de 96 MiB).
- **Rodar**: `sg docker -c "scripts/pg/garage_up.sh"` (volume + bootstrap idempotente) · `sg docker -c "scripts/api/smoke_storage.sh"` (gateway → api → Garage) · `sg docker -c "scripts/api/measure_storage_ram.sh"`. O `verify.sh` completo exige o Garage de pé (rede `habitafrance-pg_default`).
- Regra de cobertura nova: `fichier.service.*` e `fichier.model.*` com **100 %** de linhas (bloqueante).

## 11. E9a — tempo real (`temps_reel/`, LISTEN/NOTIFY → SSE) — convenções acrescentadas (30/11/2026)
```
temps_reel/
├── model/       Entite, Operation, Audience, RealtimeEvent (interno) × ClientEvent (o que o cliente vê), EventId, Resume, ResyncReason, CloseReason, SessionRef, Frame (sealed: Change/Resync/Ready/Heartbeat/Bye — cada quadro sabe escrever a si mesmo)
├── service/     EventBus (porta) + DefaultEventBus (índice usuário→assinantes + anel de replay), Subscriber/Subscription, ConnectionPump (1 por conexão: fila limitada, heartbeat, vencimento do token), ConnectionRegistry (tetos) + Lease, SessionWatchdog (revalidação em lote), PayloadParser, EventRouter, StreamService + DefaultStreamService, EventSink/SinkClosedException
├── repository/  EventSource (porta) + PostgresEventSource (LISTEN, reconexão), SourceListener, ListenConnectionFactory, SessionStatusRepository + Jdbc*
├── controller/  RealtimeController (GET /realtime/v1/stream) + ServletEventSink (adaptador da resposta HTTP)
└── config/      RealtimeProperties (api.realtime.*), RealtimeConfig (beans), RealtimeLifecycle (SmartLifecycle, fase máxima)
```
- **Camadas respeitadas sem exceção:** o `service` não conhece HTTP (fala com a porta `EventSink`; o controller a adapta); o driver `org.postgresql` só existe em `repository`/`config`; `temps_reel` depende só de `shared` (ArchUnit). O callback `SourceListener` vive em `repository` e é **implementado** pelo `EventRouter` (service → repository, a direção permitida).
- **Regra de ouro do barramento:** `Subscriber.onChange/onResync` são chamados **com o barramento travado** — nunca bloqueiam nem fazem E/S. Quem escreve no socket é a **thread da requisição** (virtual), drenando a fila do `ConnectionPump`. Fila cheia = `resync`, nunca espera.
- **Nada de dado de negócio no fio nem no log:** o cliente recebe `{table, op, id}`; a audiência (UUID) não sai do servidor; log só com contagens/classe da exceção.
- **Nova tabela no tempo real** = (1) acrescentar ao `50-realtime.sql` (`audience` + gatilho + caso no `pg_t24`), (2) `Entite` + `PayloadParserTest`, (3) mapa `_tables` do app. **A audiência tem de ser exatamente quem a RLS deixa ler.**
- **Rotas de stream novas:** `authenticated` no `SecurityConfig`, validação de `exp` e de sessão **normal** (`stillValid`, nunca a limitada), admissão pelo `ConnectionRegistry`, erros **antes** do 1º byte (o `ServletEventSink` só fixa os cabeçalhos SSE no primeiro quadro) e `Content-Type` de erro explícito (o `Accept: text/event-stream` daria 406 numa negociação normal).
- **Como testar:** unitário (`Fakes.java`: `Recorder`, `RecordingSink`, `FakeSessions`) para a regra; `RealtimeStreamIT` (`@SpringBootTest(RANDOM_PORT)` + `SseClient`) para o fio; `PostgresEventSourceIT` para o LISTEN; `pg_t24*` para os gatilhos. IT de stream **sempre** com `@Timeout` e `api.realtime.*` pequenos via `properties`.
- **Rodar:** `sg docker -c "scripts/api/smoke_realtime.sh"` (`RESTART_PG=1` derruba o Postgres de verdade) · `sg docker -c "scripts/api/measure_realtime.sh"` (`STAGES`, `USERS`, `EVENTS`). Ambos usam `scripts/api/realtime_harness.py` (stdlib; **nunca** imprime token/segredo/UUID).
- **SQL:** `infra/docker/pg/post/50-realtime.sql` roda depois do `40`; funções novas em `app_auth` repetem o laço de privilégios (T15). O schema `app_rt` não tem USAGE para ninguém de API.
