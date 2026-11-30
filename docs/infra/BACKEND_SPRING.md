# Backend próprio — Java + Spring Boot (decisão de 29/11/2026)

> Substitui a escolha de **Deno** registrada em `MIGRATION_POSTGRES.md` § 12 (item 5). A parte SQL (schema `app_auth`, RLS, testes adversos) **não muda**: é independente da linguagem.

## 1. Decisão
- Backend em **Java + Spring Boot**, no **mesmo repositório** (pasta `backend/`).
- Substitui: **GoTrue** (login), as **10 edge functions**, o **Storage** e o **Realtime** do Supabase.
- **PostgREST fica** como API de dados (396 chamadas `.from(` no Flutter). Substituí-lo por endpoints Spring seria uma reescrita de meses, à parte — decisão do usuário, não feita.

## 2. Versões — CONFIRMADAS e FIXADAS na E3 (29/11/2026; ver § 8.1 para as fontes)
| Item | Fixado | Observação |
|---|---|---|
| Java | **25 LTS** (Temurin 25.0.1+8) | suporte premier até 09/2030, estendido até 09/2033. Java 27 (09/2026) é não-LTS. Boot 4.2 documenta Java 17 a 27 |
| Spring Boot | **4.2.0** (GA) | substitui o « 4.1.x » previsto: o 4.2.0 **já é GA** (Maven Central, default do start.spring.io). Fallback conservador: 4.1.3 (troca de 1 linha no `pom.xml`; **não testado**) |
| Maven | 3.9.11 (imagem `maven:3.9.11-eclipse-temurin-25@sha256:407c4423…`) | wrapper `mvnw` aponta para o mesmo 3.9.11 |
| Runtime | `eclipse-temurin:25.0.1_8-jre` | |
| JDK no PC | só Java 21 | build, testes e imagem **dentro de Docker** |

## 3. Escopo do backend
| Responsabilidade | Substitui |
|---|---|
| Auth: signup, token (senha/refresh), logout, user, recover, redeem, mudança de senha, convites, ban | GoTrue + `invite-locataire`, `manage-user-auth`, `delete-account` |
| JWT HS256, refresh com rotação e detecção de reuso, rate-limit | GoTrue |
| E-mails (convite, recovery, EDL, bail, quittance, rendez-vous) | `notify-edl`, `notify-proprietaire`, `notify-rendezvous`, `send-quittance`, `notify-activation` |
| Registros de auditoria (`signature_audit`, `connection_logs`) | `record-signature-audit`, `log-connection` |
| Arquivos: URLs pré-assinadas S3 (Garage) | Storage |
| Tempo real: Postgres LISTEN/NOTIFY → SSE/WebSocket | Realtime |
| Agendador (`@Scheduled`): relances de échéances | `pg_cron` |

## 4. Aviso honesto sobre RAM
Uma JVM custa mais que Deno. **Não medido ainda** — estimativas de ordem de grandeza (a confirmar pelo agente): Spring Boot sem ajuste ≈ 250–350 MiB; ajustado (`-Xmx`, GC série, CDS) ≈ 150–220 MiB; imagem nativa GraalVM ≈ 60–120 MiB (build mais lento e mais pesado). Mesmo assim, o conjunto Postgres + PostgREST + backend + Garage fica **bem abaixo** dos ~810 MiB do Supabase atual. O agente deve medir e reportar.

## 5. Monorepo — recomendação
**Sim: um só repositório** (já é o que está acontecendo). Backend, migrations SQL, compose/Coolify e app Flutter mudam juntos (um contrato de API muda nos três ao mesmo tempo, num único commit/PR, com um só CI).
**Mas não mover o Flutter agora.** Mover `frontend/lib/`, `frontend/pubspec.yaml`, `android/` etc. para `app/` quebra: `deploy.yml` (GitHub Pages), FVM, hooks de pré-commit, caminhos nos docs, agentes e memória. Faça isso **uma vez, depois do corte E11**, num commit só de movimentação.

Estrutura-alvo (depois do corte):
```
/
├── app/        # Flutter (hoje na raiz)
├── backend/    # Spring Boot (novo)
├── db/         # migrations SQL, seeds e testes SQL (hoje supabase/)
├── infra/      # docker-compose, Coolify, scripts, Garage
└── docs/
```
Agora: acrescentar `backend/` (e `infra/docker-compose.pg.yml`) ao lado do que existe.

## 6. Etapas (substituem E3, E4, E8, E9, E10 do plano)
| Etapa | Agente | Entrega |
|---|---|---|
| E2 | `senior-database` | schema `app_auth` + testes SQL adversos (já em curso) |
| E3 | `backend-spring` | projeto Spring Boot, auth completo, argon2id, JWT, e-mails (Mailpit), testes, RAM medida |
| E4 | `backend-spring` | as 10 edge functions portadas |
| E5 | `senior-database` | dados e usuários (hash bcrypt do dump continua válido) |
| E6 | (Flutter) | cliente: `DbTarget.pg`, `/redeem`, StorageService, RealtimeService |
| E7 | agentes QA | testes de navegador e relatório completo |
| E8 | `backend-spring` | arquivos no Garage (S3) com URLs pré-assinadas |
| E9 | `backend-spring` | Realtime próprio (LISTEN/NOTIFY → SSE) |
| E10 | `backend-spring` | agendador (relances) |
| E11 | condutor + usuário | corte local, depois Coolify |

## 7. Padrão de engenharia (exigência do usuário, 29/11/2026)
Mesmas técnicas do front-end: **TDD**, **MVC em camadas**, **orientado a objetos**, **bem organizado**. Regras completas no perfil do agente `backend-spring` e, a partir da E3, em `docs/PATTERNS_BACKEND.md`.

| Princípio | Como é verificado (não só declarado) |
|---|---|
| **TDD** (vermelho → verde → refatorar) | cada comportamento nasce de um teste que falha; JaCoCo com limite bloqueante (≥ 80 % linhas, 100 % em segurança/auth) |
| **MVC em camadas** | `controller` (HTTP) → `service` (regra de negócio) → `repository` (dados); `model` e `dto` separados; controller nunca chama repository — **teste ArchUnit quebra o build** se violar |
| **OO / SOLID** | interfaces e portas (`PasswordHasher`, `TokenIssuer`, `MailSender`, `FileStore`), injeção por construtor, objetos-valor imutáveis (`record`), sem classes utilitárias «deus» nem singletons estáticos |
| **Organização** | pacote por funcionalidade (`auth/`, `invitation/`, `notification/`, `fichier/`, `temps_reel/`, `planification/`), cada um com `controller|service|repository|model|dto`; domínio em francês como o banco, técnico em inglês, comentários em português |
| **Erros uniformes** | `@RestControllerAdvice` + `ProblemDetail` (RFC 9457), sem stack trace nem dado pessoal |
| **Qualidade automática** | `mvn verify` (testes + ArchUnit + JaCoCo + formatação) dentro de Docker e hook de pré-commit para `backend/` |

---

## 8. Relatório da E3 — backend Java/Spring Boot, auth completo (29/11/2026)

> Projeto: `backend/api/` (pacote `fr.habitafrance`). Como se escreve: [PATTERNS_BACKEND.md](../PATTERNS_BACKEND.md). **Nada commitado.** Nenhum contêiner/volume `supabase_*`, nem `frontend/`, nem Coolify/cloud tocados. O sandbox `habitafrance-pg` voltou a **0 linhas** em `app_auth.users`/`sessions`/`one_time_tokens`/`audit_log`/`Users_Client` ao final.

### 8.1 Passo 0 — versões (verificadas, não adivinhadas)
| Fonte (consulta de 29/11/2026) | Resultado |
|---|---|
| `repo.maven.apache.org/…/spring-boot-starter-parent/maven-metadata.xml` | `<release>4.2.0</release>`; 4.1.x vai até **4.1.3** |
| `start.spring.io/metadata/client` | `bootVersion.default = 4.2.0.RELEASE`; `javaVersion` oferece 17/21/25/27 |
| `docs.spring.io/spring-boot/system-requirements.html` (4.2.0) | « requires at least Java 17 and is compatible with versions up to and including Java 27 »; exige Spring Framework 7.1.0 |
| `api.spring.io/projects/spring-boot/generations` | 4.1.x: 30/06/2026, OSS até 31/07/2027 · 4.2.x: **initialReleaseDate 30/11/2026** (um dia **depois** de hoje — discrepância com o 4.2.0 já no Maven Central; registrada), OSS até 31/12/2027 |
| BOM do 4.2.0 | Spring Security 7.2.0 · Jackson 3.1.8 · Tomcat 11.0.27 · Postgres JDBC 42.7.14 · HikariCP 7.1.0 · JUnit 6.1.3 · Mockito 5.24.0 |
**Decisão:** Boot **4.2.0** + Java **25** (sem versões flutuantes: pom, digest da imagem Maven, tag do JRE). Risco: é uma versão « .0 » com poucas horas de Maven Central → o fallback 4.1.3 existe, **não foi exercitado**. Fixados à parte: BouncyCastle 1.87 (o BOM não o gerencia; o `Argon2PasswordEncoder` precisa), ArchUnit 1.5.1, JaCoCo 0.8.16, Spotless 3.12.0 + google-java-format **1.35.0** (a 1.37.0 e a 1.28.0 falham no JDK 25 com `InvocationTargetException`), GraalVM CE **25.0.2** (a imagem 25.0.1 falha: « reachability-metadata schema … update your GraalVM »).

### 8.2 O que foi entregue
| Item | Estado |
|---|---|
| Esqueleto Maven + `mvnw` (Maven 3.9.11), `Dockerfile` multi-stage (build → cache AOT → runtime), serviço **`api`** em `infra/docker-compose.pg.yml` (`127.0.0.1:54430`, papel `app_api`, `mem_limit 256m`, healthcheck) | feito |
| Config por ambiente; **nenhum segredo versionado** (varredura dos valores do `.env` nos arquivos versionáveis: 0 vazamentos); o serviço **recusa subir** com `AUTH_JWT_SECRET` ausente/< 64 bytes, mesmo com `lazy-initialization` (teste `FailFastIT`) | feito |
| ArchUnit (17 regras), JaCoCo (≥ 80 % no bundle, **100 % de linhas** em `auth.service`, `auth.security`, `shared.security`, `shared.ratelimit`), Spotless — tudo em `mvn verify` dentro do Docker; hook de pré-commit para `backend/api/` (Gate 0, **antes** do gate Flutter, que ficou intacto) | feito |
| Auth: `/signup`, `/token` (password e refresh_token), `/logout`, `/user` (GET/PUT), `/recover`, `/redeem`, `/password/change`, `/health` — só funções `SECURITY DEFINER` de `app_auth` (nenhum DML) | feito |
| Convite (`invitation/`): `create` + `resend` como **operação interna** (sem rota pública: a autorização do bailleur é da E4); e-mail FR com bailleur/bien/data/validade; `mailTo` só se igual a `DEV_TEST_EMAIL` | feito (testado por IT; **sem rota HTTP**) |
| E-mails (recovery e convite, FR) pelo Mailpit via `MailSender` | feito (smoke com Mailpit real) |
| Testes T10, T11, T12, T13, T14, T18, T19 + T9 e T5 em Java; contrato com o **`gotrue-dart` 2.27.3 real**; gate do bcrypt do dump; smoke curl | feito |
| RAM medida; GraalVM native avaliado | feito (§ 8.5) |

### 8.3 TDD: vermelho → verde (saídas guardadas; resumo)
| # | Comportamento | Vermelho (antes do código) | Verde |
|---|---|---|---|
| 1 | Regras de arquitetura (camadas, ciclos, sem `@Transactional` em `auth`…) | 7 falhas (« failed to check any classes », camadas vazias) — prova também que o ArchUnit lê bytecode Java 25 | `ArchitectureTest` 17/17 |
| 2 | Objetos-valor, hasher argon2id/bcrypt, JWT, gerador, `HashingGate` | 5 erros de compilação (classes inexistentes) | 44 testes |
| 3 | Rate limiter, IP do cliente, `LinkFactory`, SMTP, `ErrorBody` | 82 erros de compilação | 22 testes, verde (1 ajuste: `Retry-After` arredondava para cima errado: 301 s > 300 s) |
| 4 | 8 serviços de auth (login, signup, refresh, logout, user, recover, redeem, password change) | 96 erros de compilação | 47 testes Mockito |
| 5 | Contrato HTTP completo (`AuthFlowIT`, 15 casos) | contexto Spring não sobe (15/15 erros) | 15/15 |
| 6 | Convite | 60 erros de compilação | 14 testes + 3 IT |
| 7 | Sem `UserDetailsService` padrão (o Boot imprimia **uma senha gerada no log**) | 1 falha (`ContextHardeningIT`) | exclusão do auto-config |
| 8 | Fail-fast do segredo com `lazy-initialization` | 2 falhas (a partida **aceitava** segredo fraco com lazy-init) | `@Lazy(false)` nas beans de segurança |
| 9 | Piso de latência no `/recover` | mediana existente 7,4 ms × inexistente 1,5 ms (distinguível) | 43,3 × 43,6 ms |
Armadilha encontrada no TDD: `.properties()` do `SpringApplicationBuilder` tem a **menor** precedência (o `application.yml` ganhava) — o « vermelho » do item 8 só foi real depois de passar as propriedades como argumentos.

### 8.4 Números de qualidade (medidos em `mvn clean` + hook de pré-commit)
| Medida | Valor |
|---|---|
| Testes unitários/fatia/ArchUnit (surefire) | **156**, 0 falhas |
| Testes de integração no sandbox Postgres (failsafe) | **47 + 1 « desabilitado por desenho »** (`LegacyBcryptLoginIT`, só roda pelo gate do bcrypt), 0 falhas |
| Cobertura de linhas (JaCoCo) | **96,4 %** (1305/1354); as 30 classes sob a regra de 100 %: **0 linhas perdidas** (a regra é bloqueante: antes de eu cobrir o resto, o build falhava em 5 classes) |
| Código | 132 arquivos main (4 386 linhas) · 4 464 linhas de teste |
| Tempo do portão completo (`verify`, Docker, cache do Maven em volume) | ≈ 2 min (não cronometrado com precisão) |

### 8.5 Medições
**Argon2id** (`m = 19 456 KiB`, `p = 1`; JVM aquecida, CPU AMD Ryzen AI 9 HX 370; n = 30):
| t | hash | verify |
|---|---|---|
| 2 (contrato original, mínimo OWASP) | 17,0 ms | 16,3 ms |
| 3 | 23,7 ms | 24,7 ms |
| **4 (adotado)** | **31,4 ms** | **30,6 ms** |
Justificativa: o alvo do contrato era 30–80 ms e `t = 2` dá só ~17 ms nesta máquina; `t = 4` com a mesma memória (19 MiB) é **mais forte** que o mínimo OWASP (m = 19 MiB, t = 2) e cabe no alvo. Semáforo de **2** hashes simultâneos (teto transitório ≈ 2 × 19 MiB) com espera máxima de 2 s e depois 429. Hashes antigos continuam válidos (os parâmetros ficam no próprio hash PHC). Num VPS mais lento o tempo sobe — **reavaliar com a medição do servidor**.
**Tempo de login (T14):** senha errada **38,7 ms** × e-mail inexistente **36,7 ms** (mediana de 9; o inexistente gasta um argon2id contra um hash fictício calculado na partida). **Recover (T11/T19):** existente **43,3 ms** × inexistente **43,6 ms** (piso de 40 ms; o e-mail sai em thread virtual).
**Login HTTP no contêiner enxuto (C1-only):** mediana **94 ms** (15 logins sequenciais), JVM; **87 ms** no nativo.

**RAM do contêiner `api`** — `docker stats` (cgroup, inclui cache de arquivos) e, entre parênteses, VmRSS do processo; carga = 4 threads × 30 s de login argon2id + `GET /user` (limite de taxa elevado só neste teste); « req » = requisições atendidas em 30 s:
| # | Flags da JVM (contêiner de 320 MiB, salvo #9) | Ocioso (30 s) | Carga | Pico cgroup | req |
|---|---|---|---|---|---|
| 1 | sem ajuste (ergonomia do cgroup: G1, heap máx ≈ 80 MiB) | 183 (207) | 274 (295) | 280 | 1474 |
| 2 | `SerialGC -Xmx128m -Xss512k` | 175 (199) | 269 (290) | 276 | 1524 |
| 3 | #2 + cache **AOT** (JEP 514) | 187 (218) | 281 (309) | 286 | 1564 |
| 4 | #3 com `-Xmx64m` | 184 (216) | 213 (241) | 217 | **738** (GC pressiona o argon2) |
| 5 | `-Xmx96m`, só C1 (`TieredStopAtLevel=1`), AOT | 144 (174) | 196 (221) | 200 | 946 |
| 6 | `-Xmx96m`, AOT | 182 (214) | 243 (271) | 248 | 1324 |
| 7 | #6 + `-XX:-UsePerfData` + `lazy-initialization` | 155 (187) | 247 (276) | 252 | 1250 |
| **8** | **#7 + só C1 (adotado)** | **113 (142)** | **191 (216)** | **195** | 928 |
| 9 | sem ajuste e **sem limite** de contêiner (2 GiB) | 285 (309) | 528 (547) | 595 | 2574 |
Leitura honesta: (a) o ganho vem de **GC série + heap curto + só C1 + lazy-init** (ocioso 285 → 113 MiB, −60 %; sob carga 528 → 191 MiB); (b) o **cache AOT não reduz RAM** (mapeia um arquivo de 61 MiB: +4–12 MiB de cache); só encurta a partida (1,9 s → 0,9–1,3 s no contêiner; « Started … in 0,77 s »); (c) o preço é **vazão sob saturação** (928 × 2574 req/30 s) e um login ~3× mais lento que o C2 aquecido (≈ 94 ms ponta a ponta): irrelevante para um login a cada alguns segundos, relevante se houver rajadas — por isso o `HashingGate` responde 429 em vez de empilhar; (d) a primeira medição (58 req) estava **inválida** (o limite de taxa de 30 logins/5 min cortou a carga) e foi refeita. Imagem final no compose (#8, `mem_limit 256m`, medida no contêiner de produção do compose): **143 MiB ocioso** (RSS 170; o healthcheck já carrega a pilha web), **186 MiB** depois do smoke completo (HWM 213). O contêiner de 320 MiB do #8 nunca chegou perto do teto.

**GraalVM native-image 25.0.2** (`Dockerfile.native`, `-Os`, `-J-Xmx4g`): build **67 s** (1 min 19 s com o Maven), imagem **233 MB** (JVM: 573 MB), partida **0,158 s**, RAM **51 MiB ocioso / 49 MiB depois da carga / 113 MiB de pico** (o pico do cgroup inclui o cache de arquivo do binário), 954 req/30 s, login mediana 87 ms. **Passa** os 14 testes do `gotrue-dart` e o smoke completo (signup, login, refresh, logout, recover com e-mail no Mailpit, redeem, troca de senha, JWT aceito pelo PostgREST), 0 linhas de erro no log. **Ganho medido:** RAM ociosa **51 MiB** contra **113 MiB** da JVM enxuta recém-iniciada e sem requisições (−55 %) ou contra **143 MiB** da mesma JVM já com o healthcheck do compose carregando a pilha web (−64 %); o nativo foi medido depois do teste de contrato, logo já com a pilha carregada (a comparação mais justa é a de 143). **Não verificado:** os 203 testes rodando **contra o binário nativo** (rodam na JVM; `native:test` não foi executado), o caminho de convite no nativo (não há rota HTTP), e a estabilidade das dicas de reflexão a longo prazo (qualquer biblioteca nova pode exigir `RuntimeHints`). **Recomendação:** JVM enxuta agora (testada ponta a ponta); nativo como otimização da E11, **depois** de rodar a suíte contra o binário.

### 8.6 Segurança — o que foi verificado (não só declarado)
- **T9 escalada:** `type_code` hostil (`super_admin`) no signup → `locataire` (lido no banco real via PostgREST, `Users_Client`→`User_Types_Reference`); `PUT /user` com `type_code`/`needs_completion` ignorado; JWT `service_role`/`anon`/assinatura errada/`alg=none`/`aud` errado/expirado → **401 `bad_jwt`** no backend **e** no PostgREST (`PostgrestCompatIT`).
- **T10 refresh:** reuso dentro da janela de 10 s aceito (devolve novo filho); reuso fora da janela → `400 refresh_token_already_used` e a **sessão inteira fica revogada, persistindo após a exceção** (`RefreshReuseIT`: `GET /user` com o access novo → 403, refresh novo → `refresh_token_not_found`).
- **§ 16.1 `@Transactional`:** nenhum no `auth`; **ArchUnit proíbe** (classe, método e `PlatformTransactionManager`). Testes obrigatórios: após `reuse` a sessão continua revogada ✔; após **5 logins errados o 6º com a senha CERTA é recusado** ✔ (`AuthFlowIT`) e `locked_until` preenchido (`JdbcRepositoriesIT`).
- **T11:** o 5º login do mesmo IP em 5 min → 429 + `Retry-After` (outro IP não é afetado); signup divide o balde do login; refresh e redeem têm o seu; `recover` 1/60 s por e-mail (**429 idêntico** para conta existente e inexistente) e 10/h por IP.
- **T12/T13:** troca de senha exige a atual (403 `reauthentication_needed`), recusa igual (`same_password`) e fraca (`weak_password`), revoga as outras sessões; só a sessão de **convite** zera `needs_completion` (recovery e `PUT /user` não).
- **Contrato com o cliente real:** `scripts/api/contract/gotrue_contract.dart` roda o `gotrue-dart` 2.27.3 (14 verificações: signUp, getUser, signOut, signIn, erros `invalid_credentials`/`user_already_exists`/`AuthWeakPasswordException`, refresh, `resetPasswordForEmail` existente e inexistente, `updateUser`) contra a **imagem final** (C1 + lazy-init) nos fluxos **PKCE** (padrão do `supabase_flutter` 2.x; o app não define `authFlowType`) e **implicit**: 14/14 nos dois. O backend ignora `code_challenge`.
- **T19:** `recover` e login não distinguem conta (corpo idêntico, tempo igual). **`/signup` duplicado devolve 422 `user_already_exists`** (contrato atual do app) — **decisão sua** (§ 8.8).
- **CORS:** só `ALLOWED_ORIGINS`, preflight de origem alheia → 403 sem `Access-Control-Allow-Origin`, `Allow-Credentials` ausente. **Achado:** o `supabase_flutter`/`gotrue-dart` também enviam `x-supabase-client-platform`, `x-supabase-client-platform-version` e `x-retry-count` (lidos do código dos pacotes): o Spring **filtra** `Access-Control-Allow-Headers` em vez de recusar, então o navegador falharia no pedido real sem nenhum erro no servidor — adicionados à lista e coberto por teste (vermelho → verde). Cabeçalhos do PostgREST (`prefer`, `range`, `accept-profile`…) não são desta API. **Cabeçalhos** em toda resposta (inclusive erro): `nosniff`, `X-Frame-Options: DENY`, CSP `default-src 'none'; frame-ancestors 'none'`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, `Permissions-Policy`, HSTS (só em requisição segura), `x-supabase-api-version`. Corpo > 16 KiB → 413.
- **Logs:** teste captura a saída da aplicação durante signup/login/falhas/recover/redeem e **prova** que não há senha, JWT, refresh, ott, hash argon2 nem e-mail. Erros: nunca stack trace; o log leva só a **classe** da exceção (a mensagem do `PSQLException` traz `Key (email)=…`).
- **Link de e-mail** só sai por e-mail; `redirect_to` só de origem permitida (senão cai em `APP_URL`); `mailTo` só se igual a `DEV_TEST_EMAIL` (senão o link de ativação iria a um endereço do atacante).
- **Achado:** o Spring Boot gerava um usuário padrão com **senha impressa no log**; removido e coberto por teste.

### 8.7 Gate do bcrypt do dump (E1 gate (a) agora também no backend)
`scripts/api/legacy_login_gate.sh`: cria um Postgres **descartável** (`habitafrance_pg_scratch`, sem porta no host) com as 150 migrations + `app_auth` + os `auth.users` do dump (**9/9 hashes `$2a$10$`**), roda `LegacyBcryptLoginIT` e destrói tudo. Resultado: **as 4 contas QA entram com HTTP 200** (login, `GET /user`, refresh) e a senha errada é recusada. As senhas vêm de um arquivo temporário (`chmod 600` em diretório `700`, apagado ao final; o contêiner roda com o mesmo uid); só status/contagens foram impressos, **nunca hash nem senha**. (Uma primeira versão do script deixava o arquivo em 644 — corrigido e o gate **re-executado** com 600/700: mesmo resultado.)

### 8.8 Decisões que dependem de você
1. **Enumeração no `/signup` (T19) — RESOLVIDO em 30/11 (E4b, § 9.6): resposta neutra + confirmação de e-mail.** (texto original da E3:) hoje `422 user_already_exists` (é o que o app trata). Neutralizar (200 igual + e-mail « vous avez déjà un compte ») exige **confirmação de e-mail ligada** e mudar o app — recomendo manter até a E6 e decidir lá.
2. **Janela de reuso do refresh = 10 s:** dentro dela dois refresh tokens válidos coexistem (só guardamos hashes) até a próxima rotação. Pode-se reduzir (ex.: 3 s) se o cliente não tiver corridas.
3. **Rate limit em memória, instância única:** reiniciar zera os contadores; acima de 50 000 chaves rastreadas ele deixa passar (fail-open consciente). Redis só se houver 2+ instâncias.
4. **`AUTH_REHASH_ON_LOGIN`:** a chave existe no `.env.example`, mas **não está implementada** (comportamento = falso, correto para o *soak* de 2 semanas). Implementar na E11 (cuidado: `password_set` revoga as outras sessões; precisa de uma função própria de rehash).
5. **`apikey` não é validado** (a anon key é pública; o Kong fazia isso no Supabase). Se quiser, comparar com `AUTH_ANON_KEY` custa 5 linhas e não protege nada de verdade.
6. **Argon2 `t = 4`** (contrato dizia 2): aceita? Reavaliar com o tempo medido no VPS.
7. **RESOLVIDO em 30/11 (E4b, § 9.7): atraso progressivo por IP + conta no lugar do bloqueio.** (texto original da E3:) **Bloqueio de conta por falhas (5 → 15 min)** permite a um terceiro **travar a conta de outro** de propósito (DoS de conta). Mitigação possível: bloquear por (conta, IP). Mantive o contrato.
8. **Boot 4.2.0 vs 4.1.3** (§ 8.1) e **JVM enxuta vs nativo** (§ 8.5).
9. **Rate limit por IP atrás de proxy / pela porta publicada:** medido — pela porta `127.0.0.1:54430` do Docker **todo cliente do host chega como o gateway da rede (`172.19.0.1`)**, ou seja, **um balde só** (30 logins/signups por 5 min). Em QA no navegador (E7) e no app (E6) isso gera 429: o compose expõe `API_RATELIMIT_AUTHPER5MIN`/`_REFRESHPER5MIN`/`_REDEEMPER5MIN` para elevar **só em dev**. Em produção atrás de proxy (Traefik/nginx) o proxy **tem de** acrescentar `X-Forwarded-For` e o backend subir com **`TRUST_PROXY=true`** (usa o último elemento); sem isso o site inteiro divide 30 logins por 5 min.

### 8.9 Desvios do contrato § 16 e impacto no `frontend/lib/` (para a E6)
| Ponto | Contrato | Implementado | Impacto |
|---|---|---|---|
| Argon2 | `t = 2` | `t = 4` | nenhum no app |
| `POST /password/change` | `{user}` | o **objeto `user`** direto (mesmo formato do `GET /user`) | E6 decide como ler |
| `PUT /user` com e-mail | « recusado » | `422 validation_failed` (senha: `422 reauthentication_needed`) | idem |
| Link de e-mail | `<APP_URL>/?ott=…&k=…` | idem; o `redirect_to` permitido (ex. `…/?recovery=1`) vira a base: `…/?recovery=1&ott=…&k=…` | a SPA lê `ott`/`k`, mostra « Continuer » e chama `POST /auth/v1/redeem {token, kind}`. **O evento `passwordRecovery` do `gotrue-dart` não existirá** (vinha do `/verify` do GoTrue): o app precisa sintetizar o fluxo de `routeForRecoverySession` a partir de `kind` + `needs_completion` |
| `/health` | « 200, sem dados » | `{"status":"ok"}`, **sem** consultar o banco (liveness) | — |
| 429 do hash | — | `HashingGate` responde 429 após 2 s de espera por vaga | o app deve tratar 429 como « réessayez » |
| HSTS | — | o app só emite HSTS em requisição segura; atrás de proxy TLS **o proxy** deve emitir (o backend não confia em `X-Forwarded-Proto`) | configurar no proxy (E11) |
| Realtime/Storage | — | **não existem ainda** (E8/E9) | — |
| `/functions/v1/*` | — | **existem desde a E4** (§ 9) | o app só troca a base URL |
| `/signup` | `200 sessão` | **E4b: `200` neutro SEM sessão** + confirmação de e-mail (§ 9.6) | E6: tela « vérifiez votre e-mail »; `/redeem` com `k=confirmation` |
| Bloqueio de conta | 5 falhas → 15 min | **E4b: atraso progressivo (IP + conta)** → `429` com `Retry-After` (§ 9.7) | E6: tratar 429 do login como « réessayez dans N s » |

### 8.10 Riscos restantes
- **Banco fora do ar:** devolve 500 genérico (retentável pelo cliente); **não testado** com o Postgres parado.
- **Concorrência do `ott_redeem`** foi provada no SQL (T3); em Java só há o teste sequencial (2º uso → `otp_expired`).
- `audit_log` guarda IP e User-Agent (dado pessoal); a retenção de 90 dias **só vale quando o agendador da E10 existir**.
- Antivírus/prefetch: o resgate é `POST` (não consome o token num GET), como previsto no § 3.7; **não** exercitado com um cliente de e-mail real.
- O nativo (§ 8.5) e a imagem JVM usam `lazy-initialization`: erros de configuração fora das beans de segurança só aparecem na **primeira requisição** (o healthcheck a provoca logo na partida).
- `TRUST_PROXY=true` é OBRIGATÓRIO atrás de proxy (item 9 de § 8.8) e só atrás do **nosso** proxy: o backend usa o **último** elemento de `X-Forwarded-For`.

---

## 9. Relatório da E4 — as 10 edge functions portadas + decisões de 30/11 (E4b) — 30/11/2026

> **Nada commitado, nenhum push.** Nenhum contêiner/volume `supabase_*`, nem `frontend/`, nem Coolify/cloud tocados. Sandbox: sobe com `app_fn` aplicado (`infra/docker/pg/post/20-app-fn.sql`); as linhas de teste são apagadas ao fim de cada IT (0 `w-*`/`inv-*` restantes).

### 9.1 Decisão de arquitetura que pede o seu aval: como o backend lê/escreve `public` SEM `service_role`
As edge functions usavam `service_role` (BYPASSRLS + DML em tudo). O Java **não** o recebe (isso seria o « `app_api` com DML amplo »). Escolhi (e provei por testes):
1. **« Com os direitos do chamador »** (notify-edl, notify-rendezvous, send-quittance, record-signature-audit): `app_api` é membro de `authenticated` **`WITH INHERIT FALSE, SET TRUE`**. `JdbcCallerRights` abre `BEGIN READ ONLY; SET LOCAL ROLE authenticated; set_config('request.jwt.claims', …, true)` — a mecânica do PostgREST (contrato § 3.2). A **RLS decide**; a transação é somente-leitura; tudo é `LOCAL`. IT: depois de commit **e** de exceção (12 voltas, cobrindo o pool) `current_user='app_api'` e claims vazios.
2. **Operações de serviço** (ler o perfil de OUTRO usuário, gravar `connection_logs`/`signature_audit`, marcar convite, ler preneurs/Recettes/`Platform_Settings`): **14 funções `app_fn.*`** `SECURITY DEFINER`, `search_path=''`, dono `app_fn_owner` (NOLOGIN, privilégios mínimos **por coluna**), `EXECUTE` só para `app_api`, chamadas sem claims. `claim_/release_quittance_email` ganharam `EXECUTE` só para `app_api`.
3. **Prova:** `scripts/pg/tests/pg_t20_app_fn.sql` (`PASS`): `app_api` sem **nenhum** privilégio de tabela em `public`; não é `service_role`; não herda `authenticated`; toda função de `app_fn` é DEFINER + `search_path` fixo + dono certo; `app_fn_owner` sem INSERT/UPDATE/DELETE em Notifications/Recettes/EDL/Immeubles/Chambres/Messages/Documents/Archives. `pg_t2_t15` (T2i) ajustado: `app_api` pode **trocar** para `authenticated`, nunca herdar. Os 9 testes SQL passam.
**Risco assumido:** quem controla `app_api` (o próprio backend, que já guarda o segredo do JWT) pode agir **como qualquer usuário, somente leitura**, via `SET ROLE`. É o mesmo poder que o PostgREST tem com o `authenticator`. A alternativa (reescrever cada RLS como função com `uid` explícito) não foi feita.

### 9.2 Tabela: função → rota → testes → diferenças
Todas em `POST /functions/v1/<nome>` (mesmo caminho do `functions.invoke`), mesmo JSON de entrada/saída (camelCase, chaves afirmadas nos ITs) e mesmos códigos HTTP, **salvo** as diferenças da última coluna. Autenticação: o JWT **do próprio backend** + **sessão válida agora** (logout/ban/delete derrubam o JWT na hora: IT `jwt_forjado_ou_de_sessao_revogada_e_401`). Erro = `application/json` + chave `error` + campos RFC 9457 (§ PATTERNS 4b).
| Função | Testes (unit / IT adversos) | Diferenças de comportamento |
|---|---|---|
| `delete-account` | 2 (+ 6 de `AccountCommandsTest`) / 2: sem contrato apaga e o JWT morre; **com contrato → 400** e a conta fica | contagem de contratos por função de serviço (não por leitura RLS: mesmo resultado, imune a RLS); apagar = hard delete em cascata (como o GoTrue) |
| `log-connection` | 3 + `UserAgentInfo` / 2: nome e tipo vêm do **perfil**, nunca do corpo (corpo hostil `user_type=super_admin` ignorado) | IP pelo `ClientIpResolver` (`TRUST_PROXY`), não por `cf-connecting-ip`; **novo** limite 30/min/usuário; JSON de corpo inválido → 400 (Deno ignorava) |
| `manage-user-auth` | 7 (policy) + 3 (serviço) + 6 (comandos) / 6: locataire/proprietaire → 403; admin_groupe só locataire/proprietaire **da própria entreprise**, nunca outro admin; conta inativa → 403; auto-alvo → 403; ban derruba as sessões na hora | alvo inexistente → **404** (Deno: 500); `set_password` **revoga todas as sessões e links pendentes** (GoTrue não revogava); senha ≥ 8 como antes |
| `invite-locataire` | 7 (policy) + 10 (orquestração) + 4 (reset/telefone) + 8 + 2 (convite/e-mail) / 7 + smoke: só gestor ATIVO; `proprietaireId` do corpo só vale para super_admin; **`mailTo` fora de `DEV_TEST_EMAIL` ignorado**; resend só pelo bailleur que convidou (conta pendente) / super_admin / admin_groupe da entreprise; e-mail de destino do resend = o REAL da conta (corpo ignorado); link antigo morre; link só por e-mail (nunca na resposta); `del` só convite pendente sem contrato; `test` só super_admin e sem criar conta | o convite grava `invited_by_proprietaire_id` (a E3 não gravava), telefone e nascimento; duplicado → **400** « Un compte avec cet e-mail existe déjà. » (como o Deno; a E3 dava 422); resend de conta **já ativada** → e-mail de redefinição (link `recovery`); **sem rotação de senha** no resend (não existem links legados `?temp=`); `invited_by_name` de contas antigas **não é completado**; `del` checa a autoridade **antes** de revelar « ativada/com contratos »; e-mail diz « Date de l'état des lieux » (não « d'entrée prévue »); `redirectTo` só de `ALLOWED_ORIGINS`/`APP_URL` (o Deno aceitava qualquer `localhost` e um domínio fixo do GitHub Pages) |
| `notify-activation` | 5 / 1: só super_admin/admin_systeme; conta inativa → 400; conteúdo 100 % do servidor | exige também chamador **ativo**; limite 30/min |
| `notify-edl` | 14 / 4: **EDL lido com os direitos do chamador → 403 se a RLS não o mostra**; `a_signer` vetado ao locataire; um envio por destinatário (sem expor colocatários); conta `needs_completion` → aviso **sem link e sem gerar token**; `mailTo` fora do gate ignorado; HTML escapado; limite 30/min → 429 | evento desconhecido → **400** (Deno tratava como `accepte`); nome do remetente vem do **perfil** (o do corpo só se o perfil não tem nome); `accepte`/`addition` continuam aceitos de qualquer pessoa que veja o EDL (igual ao Deno — ver § 9.8) |
| `notify-proprietaire` (**pública**) | 7 / 1: nome/telefone relidos da conta; só conta proprietaire inativa criada < 15 min; tudo o mais → `no_recent_signup` idêntico; nota ≤ 2000 e escapada | **novo** limite 10/h por IP e 3/15 min por e-mail (→ 429); sem o « 2º tentativa após 600 ms » (o trigger agora é síncrono) |
| `notify-rendezvous` | 8 / 1: só o dono (RLS de `Visites`); `notified_at` só se enviou | horários em **Europe/Paris** (o Deno usava o fuso do servidor, UTC); limite 30/min |
| `record-signature-audit` | 5 + 5 (modelo/golden) / 3: papel **deduzido** do EDL (locataire declarando « proprietaire » → 403 e nada gravado); EDL alheio → 403; preneur de EDL `commune` assina como locataire; membro da entreprise assina como bailleur | hash **idêntico** ao do Deno (golden test calculado fora do Java: `ccd67c6f…c64e`); mesma impressão digital para os mesmos dados |
| `send-quittance` | 7 / 2: só o dono da linha ou super_admin ativo; linha lida pela RLS; destinatário derivado da linha; **1 envio/24 h** por (linha, documento) com reserva atômica **devolvida se o SMTP falha**; e-mail **sem montante nem IBAN**; conta pendente sem link | limite 30/min |
Comuns: e-mails por um único `MailDocument` (todo texto dinâmico escapado; assunto sem quebra de linha nem `<>`; botão só com `http(s)`) — o **layout HTML mudou** (casca `MailLayout`), o conteúdo e as regras não. `smtpError` é sempre a frase fixa « L'e-mail n'a pas pu être envoyé. » (o Deno devolvia o texto do SMTP).

### 9.3 TDD: vermelho → verde nesta etapa
| Lote | Vermelho (antes do código) | Verde |
|---|---|---|
| `notification/*` (5 serviços + composers + `ActivationStatus` + `MailDocument`) | testes escritos primeiro: **196 erros de compilação** (« cannot find symbol »); depois 2 falhas de comportamento reais (assunto com `<script>`; `Mockito.never` contaminado) corrigidas | 5 + 14 + 7 + 8 + 7 + 4 + 1 testes |
| `invitation` (policy + orquestração + reset + telefone) | idem (compilação) e 1 falha (`doThrow` vs `when`) | 7 + 10 + 4 (+ os da E3 ajustados) |
| Atraso progressivo (`ProgressiveLoginDelay`) | teste antes: 8 erros de compilação | 7 testes de unidade + 2 ITs |
| `/signup` neutro | teste reescrito antes: 54 erros de compilação | 11 testes + 6 ITs + `HardeningIT` T19 (tempo) |
| **Honestidade:** o lote 1 (`shared`, `compte`, `edl`, `audit`: delete-account, log-connection, manage-user-auth, record-signature-audit) teve o **código escrito antes dos testes** (eu o escrevi na sequência, sem rodar um vermelho). Os testes dele são adversos e rodaram verdes; o vermelho verdadeiro não foi capturado. |

### 9.4 Números (medidos; `scripts/api/verify.sh` verde, Docker)
| Medida | E3 | **E4 + E4b** |
|---|---|---|
| Testes unitários/fatia/ArchUnit (surefire) | 156 | **290**, 0 falhas |
| Testes de integração no sandbox (failsafe) | 47 (+1 desabilitado) | **88** (+1 desabilitado), 0 falhas |
| Testes SQL (`run_pg_tests.sh`) | 8 | **9** (`pg_t20_app_fn`), todos PASS |
| Cobertura de linhas (JaCoCo, bloqueante ≥ 80 %) | 96,4 % | **97,8 %** (2919/2984) |
| 100 % de linhas (regra bloqueante) | 30 classes de auth/segurança | + `compte.service`, `compte.model`, `audit.service`, `edl.service`, `invitation.service`, `shared.repository`, `notification.service.Default*` |
| Código | 132 arquivos / 4 386 linhas main | **244 arquivos / 9 210 linhas main**; 9 776 de teste |
| ArchUnit | 17 regras | 17 (lista de `shared` estendida a `compte/edl/audit`) |
Contrato com o **`gotrue-dart` 2.27.3 real**: **18/18** nos fluxos PKCE e implicit (o script foi reescrito para o signup neutro: lê o link no Mailpit, faz `/redeem`). Smoke (`smoke.sh`, `smoke_functions.sh`): OK.

### 9.5 RAM do `api` depois da E4 (`docker stats`; JVM enxuta, `mem_limit 256m`, **nativo NÃO adotado** — decisão sua de 30/11)
| Momento | RAM | E3 |
|---|---|---|
| ocioso (compose, depois do healthcheck) | **145,5 MiB** (RSS 178) | 143 MiB |
| depois dos 2 smokes (auth + 10 funções) | **181,7 MiB** (HWM 213; pico cgroup 187) | 186 (HWM 213) |
| `measure_ram.sh 8` (30 s ocioso → 4 threads × 30 s de login+`GET /user`) | ocioso 144 · carga **195** · pico **200** MiB; 920 req/30 s | 113 · 191 · 195; 928 req |
Conclusão medida: as 10 funções e o resto custaram **~2 MiB ociosos e ~4 MiB sob carga**; o teto de 256 MiB continua com folga. (A linha « ocioso 144 » do `measure_ram.sh` é maior que a da E3 (113) porque aquela medição era de um contêiner recém-iniciado sem requisição e esta já carrega o healthcheck/beans — a comparação justa é a do compose: 145,5 × 143.)

### 9.6 E4b-1 — `/signup` neutro + confirmação de e-mail obrigatória (decisão de 30/11)
- **Comportamento:** `POST /signup` devolve **sempre `200`** com um `user` de fachada (id **aleatório**, sem metadata, sem sessão) — igual para e-mail novo e já cadastrado. Conta nova nasce **sem `email_confirmed_at`** e recebe o e-mail de confirmação (link de uso único `?ott=…&k=confirmation`); e-mail já cadastrado recebe **outro** e-mail (« Vous avez déjà un compte », **sem token**). Conta existente mas **nunca confirmada**: o último cadastro redefine a senha e reenvia o link. Login: senha errada → `invalid_credentials` de sempre; senha **certa** em conta não confirmada → **`400 email_not_confirmed`** (só quem sabe a senha vê isso). `ott_redeem` agora também confirma o e-mail no `recovery` (quem recupera a senha provou a caixa).
- **Anti-enumeração medida (T19):** corpo com as mesmas chaves; **tempo: conta nova 123,4 ms × e-mail existente 123,6 ms** (piso de latência de 120 ms; o hash é calculado nos dois caminhos). Anti-bombardeio da caixa alheia: **1 e-mail/60 s e 3/h por endereço → 429 idêntico** para existente ou não.
- **Teste T19 ajustado** (antes exigia `422 user_already_exists`); contrato § 16.4 e `MIGRATION_POSTGRES.md § 16.9` atualizados.
- **Impacto no cliente (E6, `frontend/lib/` — NÃO tocado):** (1) `signUp` devolve `AuthResponse.session == null`: mostrar « vérifiez votre e-mail » em vez de entrar; (2) ao abrir `…/?ott=…&k=confirmation` a SPA chama `POST /auth/v1/redeem` (já previsto) e inicia a sessão com o resultado; (3) `authErrorMessage`: mapear `email_not_confirmed`, e `over_email_send_rate_limit` no signup; **`user_already_exists` nunca mais volta do signup** (remover o tratamento); (4) o formulário « proprietaire » segue chamando `notify-proprietaire` logo após o `signUp` (funciona: a conta existe, não confirmada); (5) `emailRedirectTo` chega como `redirect_to` e só vale se a origem estiver em `ALLOWED_ORIGINS`.
- **E5 (migração de dados) — ATENÇÃO:** as contas importadas do dump **têm de ter `email_confirmed_at` preenchido** (no GoTrue já têm); senão **ninguém consegue entrar**. As contas de convite (`create_user(... p_confirmed=true)`) já nascem confirmadas.
- **Risco residual (decisão sua):** quem cadastra o e-mail de OUTRA pessoa pode fixar a senha até o dono confirmar (o último cadastro vence). Mitigações já presentes: o link só vai à caixa do dono, limite por e-mail. Se quiser fechar: pedir « choisir un mot de passe » **depois** da confirmação (como no convite).

### 9.7 E4b-2 — atraso progressivo no lugar do bloqueio de 15 min (decisão de 30/11)
- **Regra:** por par **(IP, conta)**: falhas consecutivas → próxima tentativa só após **1 s, 2 s, 4 s, 8 s… até 300 s** (`AUTH_LOGIN_DELAY_BASE_SECONDS`/`_MAX_SECONDS`); dentro da espera a requisição é recusada **antes** de gastar hash com `429 over_request_rate_limit` + `Retry-After` (igual para conta existente ou não); sucesso zera; 1 h sem falha esquece. A conta **nunca** fica travada (o dono entra de outro IP). O `/password/change` com senha atual errada usa o mesmo atraso (uma sessão roubada não vira oráculo).
- **Provado:** `ProgressiveLoginDelayTest` (7: dobra, teto, janela, isolamento por IP/conta, esquecimento, memória limitada), IT `atacante_e_desacelerado_mas_o_dono_de_outro_ip_continua_entrando` e `a_espera_dobra_a_cada_falha…` (Retry-After 1 → 2 s medidos por HTTP). O teste da E3 « 5 erros → o 6º com a senha CERTA recusado » foi **invertido** de propósito.
- **Limites honestos:** em memória (instância única; reiniciar zera); atacante com **muitos IPs** não é freado por este mecanismo (só pelo custo do argon2id e pelo limite de 30 logins/5 min/IP); usuários atrás do mesmo NAT que errem a MESMA conta se atrasam entre si; atrás de proxy exige `TRUST_PROXY=true`. As colunas `failed_attempts/locked_until` e a função `login_failed` ficam sem uso (podem sair na E11).

### 9.8 Pontos que dependem de você
1. **§ 9.1 — aceita o desenho `SET ROLE authenticated` (somente leitura) + `app_fn.*` no lugar do `service_role`?** (alternativa mais restritiva = reescrever as RLS como funções com `uid` explícito: dias de trabalho.)
2. **Risco residual do signup (§ 9.6):** fixar senha antes do dono confirmar — fechar já (senha só **depois** da confirmação) ou aceitar como o GoTrue?
3. **notify-edl `accepte`/`addition`:** qualquer pessoa que **veja** o EDL pode disparar o e-mail ao proprietário (igual ao Deno). Restringir ao locataire/preneur do EDL? (recomendo.)
4. **Atraso por IP+conta** não cobre ataque distribuído: quer um segundo teto por **conta** (ex.: > 50 falhas/h de IPs distintos → exigir link de recuperação)? Hoje não existe, de propósito (reabriria o DoS de conta).
5. **`GraalVM`:** mantido fora (decisão 30/11). **Boot 4.2.0 vs 4.1.3** e o `.env` de produção (`FORM_NEW_PROPRIETAIRE`, `AUTH_LOGIN_DELAY_*`) seguem na E11.
6. **Não verificado:** rebuild do sandbox **do zero** com `20-app-fn.sql` (só reaplicado 3× por cima — idempotente); backend com o Postgres parado; concorrência de `claim_quittance_email` em Java (só no SQL); envio por SMTP real (só Mailpit).
