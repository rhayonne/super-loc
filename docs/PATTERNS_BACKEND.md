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

Os testes de integração (`*IT`) usam o **sandbox Postgres** (`habitafrance_pg_db`) como o papel `app_api` — o mesmo de produção, **sem DML em tabelas**. Cada teste cria usuários com e-mail único e os apaga (`app_auth.user_delete`).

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
Futuras (E4+): `notification/`, `fichier/`, `temps_reel/`, `planification/` — cada uma com `controller|service|repository|model|dto`. Domínio em **francês** como o banco (`Immeuble`, `Chambre`, `EtatDesLieux`, `Recette`), técnico em inglês, **comentários em português**.

## 3. Regras de camada (o build FALHA se violar — `ArchitectureTest`)
- `controller → service → repository`, uma só direção. Controller **nunca** chama repository; **sem regra de negócio** no controller (só validação, mapeamento DTO e status).
- Acesso a banco (`java.sql`, `org.springframework.jdbc`) **só** em `repository` e `config`.
- `service` não conhece HTTP (`jakarta.servlet`, `org.springframework.web/http`): erros são `ApiException(ErrorCode)`; o status vem do código.
- `model` é puro (só `java.*`); `dto` não depende de `model`/`service`/`repository` (o mapeamento é no controller: `AuthMapper`).
- `shared` não depende de funcionalidade; sem ciclos entre pacotes de funcionalidade.
- Injeção **por construtor** (nada de `@Autowired` em campo); sem `System.out`/`java.util.logging`; sem `throw new RuntimeException()` genérica.
- **`@Transactional` PROIBIDO em `fr.habitafrance.auth..`** (§ 16.1 do contrato): `refresh_rotate` (REUSE) e `login_failed` só valem se a transação **comitar**; cada chamada a uma função de `app_auth` é autocommit e o `status` vira HTTP **depois**.
- Objetos-valor `record` imutáveis, com `toString` **mascarado** para segredos (`ClearPassword`, `PasswordHash`, `RefreshToken`, `OneTimeToken`, `AccessToken`, `Email`).

## 4. Como adicionar um endpoint com TDD (vermelho → verde → refatorar)
1. **Vermelho (comportamento):** escreva o teste do serviço (`*ServiceTest`, Mockito, sem Spring) que descreve a regra e **rode-o** — falha (não compila ou não passa). Guarde a saída.
2. **Vermelho (HTTP):** escreva/estenda o `*IT` (MockMvc + sandbox) com o contrato JSON e os códigos de erro; rode — falha.
3. **Verde:** o mínimo — interface do serviço + `Default…`, depois repository (função SQL de `app_auth`; **nunca** DML direto), depois DTO + controller fino.
4. **Refatore** com os testes verdes; `scripts/api/mvn.sh spotless:apply`; `scripts/api/verify.sh` (ArchUnit + JaCoCo bloqueantes).
5. Atualize este arquivo e `docs/infra/BACKEND_SPRING.md`.
Pirâmide: unitários (serviços/domínio) > fatia (`@WebMvcTest`: `TokenControllerTest`) > integração (`*IT` no sandbox) > smoke/contrato (curl, `gotrue-dart`).

## 5. Modelo de erro
`@RestControllerAdvice` (`GlobalExceptionHandler`) devolve **`ProblemDetail` (RFC 9457)** com as chaves extras que o `gotrue-dart` lê: `code`, `error_code`, `msg`, `message` (+ `weak_password.reasons` quando for o caso), mais `x-supabase-api-version: 2024-01-01` em **toda** resposta (inclusive erro, inclusive 401/429 escritos por filtros via `ProblemWriter`). Regras: nunca stack trace, nunca texto de exceção interna, nunca dado pessoal; o log leva só a **classe** da exceção. **5xx = retentável pelo cliente** (não desloga); qualquer 4xx num refresh desloga → falha interna **nunca** vira 4xx.

## 6. Segurança (resumo; detalhes no relatório da E3)
argon2id (`m=19456 KiB, t=4, p=1`, ~31 ms medidos) + bcrypt legado só para verificar; semáforo de 2 hashes (`HashingGate`) e **hash fictício** para igualar o tempo; JWT HS256 (chave do `.env`, ≥ 64 bytes; só HS256; `aud`, `role`, `session_id` obrigatórios) **e** checagem de sessão em toda rota (`SessionGuard`); tokens opacos de 32 bytes, só o SHA-256 vai ao banco; rotação de refresh com detecção de reuso; rate limit por IP (filtro) e por e-mail (serviço); CORS por lista (`ALLOWED_ORIGINS`), sem credenciais; cabeçalhos (nosniff, frame DENY, CSP `default-src 'none'`, HSTS, no-referrer, no-store); corpo ≤ 16 KiB; e-mail de recovery em segundo plano + piso de latência de 40 ms; **o link do e-mail nunca aparece em resposta nem em log**; `redirect_to` só de origem permitida (`LinkFactory`).

## 7. Configuração
Tudo por ambiente (`.env` → compose → `application.yml`); **nenhum segredo versionado**. Chaves em `.env.example`. Obrigatórias: `APP_API_PASSWORD`, `AUTH_JWT_SECRET` (≥ 64 bytes; é a mesma do `PGRST_JWT_SECRET`). O serviço **recusa subir** com segredo fraco ou ausente.
