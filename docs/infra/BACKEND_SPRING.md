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
- **Risco residual — FECHADO na E4c (§ 10.1):** o `/signup` deixou de receber senha; ela só nasce depois da confirmação. (texto da E4b:) quem cadastra o e-mail de OUTRA pessoa podia fixar a senha até o dono confirmar.

### 9.7 E4b-2 — atraso progressivo no lugar do bloqueio de 15 min (decisão de 30/11)
- **Regra:** por par **(IP, conta)**: falhas consecutivas → próxima tentativa só após **1 s, 2 s, 4 s, 8 s… até 300 s** (`AUTH_LOGIN_DELAY_BASE_SECONDS`/`_MAX_SECONDS`); dentro da espera a requisição é recusada **antes** de gastar hash com `429 over_request_rate_limit` + `Retry-After` (igual para conta existente ou não); sucesso zera; 1 h sem falha esquece. A conta **nunca** fica travada (o dono entra de outro IP). O `/password/change` com senha atual errada usa o mesmo atraso (uma sessão roubada não vira oráculo).
- **Provado:** `ProgressiveLoginDelayTest` (7: dobra, teto, janela, isolamento por IP/conta, esquecimento, memória limitada), IT `atacante_e_desacelerado_mas_o_dono_de_outro_ip_continua_entrando` e `a_espera_dobra_a_cada_falha…` (Retry-After 1 → 2 s medidos por HTTP). O teste da E3 « 5 erros → o 6º com a senha CERTA recusado » foi **invertido** de propósito.
- **Limites honestos:** em memória (instância única; reiniciar zera); atacante com **muitos IPs** não é freado por este mecanismo (só pelo custo do argon2id e pelo limite de 30 logins/5 min/IP); usuários atrás do mesmo NAT que errem a MESMA conta se atrasam entre si; atrás de proxy exige `TRUST_PROXY=true`. As colunas `failed_attempts/locked_until` e a função `login_failed` ficam sem uso (podem sair na E11).

### 9.8 Pontos que dependem de você
1. **§ 9.1 — aceita o desenho `SET ROLE authenticated` (somente leitura) + `app_fn.*` no lugar do `service_role`?** (alternativa mais restritiva = reescrever as RLS como funções com `uid` explícito: dias de trabalho.)
2. **RESOLVIDO em 30/11 (E4c, § 10.1):** a senha só nasce **depois** da confirmação do e-mail. (texto original:) risco residual do signup (§ 9.6): fixar senha antes do dono confirmar.
3. **RESOLVIDO em 30/11 (E4c, § 10.2):** `accepte`/`addition` só do locatário/preneur do EDL. (texto original:) qualquer pessoa que **veja** o EDL podia disparar o e-mail.
4. **RESOLVIDO em 30/11 (E4c, § 10.3):** teto por conta contra ataque distribuído, com confirmação por e-mail (sem bloqueio por tempo). (texto original:) o atraso por IP+conta não cobre ataque distribuído.
5. **`GraalVM`:** mantido fora (decisão 30/11). **Boot 4.2.0 vs 4.1.3** e o `.env` de produção (`FORM_NEW_PROPRIETAIRE`, `AUTH_LOGIN_DELAY_*`) seguem na E11.
6. **Não verificado:** rebuild do sandbox **do zero** com `20-app-fn.sql` (só reaplicado 3× por cima — idempotente); backend com o Postgres parado; concorrência de `claim_quittance_email` em Java (só no SQL); envio por SMTP real (só Mailpit).

---

## 10. Relatório da E4c — as 3 decisões de segurança de 30/11/2026 (antes do cliente Flutter, E6)

> **Nada commitado, nenhum push.** Nenhum contêiner/volume `supabase_*`, nem `frontend/` (só **leitura** para o impacto), nem Coolify/cloud tocados. Estado final do sandbox: **dados reais do dump recarregados** (`restore_dump.sh` + `verify_restore.sh` « TUDO OK », 9 usuários, 9 hashes bcrypt intactos, 0 conta não confirmada). Sequência: rebuild do zero (prova o caminho « fresco » de `10`/`20`/`30`) → testes → restore.

### 10.1 Decisão 1 — a senha só nasce depois de confirmar o e-mail

**Contrato final (para a E6):**
| Passo | Chamada | Resultado |
|---|---|---|
| 1 | `POST /auth/v1/signup` `{email, data:{full_name, phone, date_of_birth, age, type_code}}` (+ `?redirect_to=`) | **200 neutro**, sem sessão, `user` de fachada. **`password`, se vier, é descartada na desserialização** (nunca lida, calculada, gravada nem logada). Conta nova: **sem hash e sem `email_confirmed_at`**; e-mail FR com o link `<base>?ott=…&k=confirmation` |
| 2 | `POST /auth/v1/redeem` `{token, kind:"confirmation"}` | confirma o e-mail e devolve uma sessão **LIMITADA** (mesmo formato do `/token`) + `kind:"confirmation"` + **`password_setup_required:true`** |
| 3 | `POST /auth/v1/password/set` `{password}` com o `access_token` da sessão limitada (**endpoint novo**, em vez de adaptar `/password/change`: « primeira senha » e « troca com senha atual » são regras diferentes e a primeira tem de ser atômica e única) | **200 + sessão NORMAL nova** (formato do `/token`). A sessão limitada e todos os links pendentes morrem. Erros: `422 weak_password`; **`403`** (sessão normal, replay, conta que já tem senha); `403 session_not_found` (sessão limitada expirada/revogada) |
| 4 | `POST /token?grant_type=password` | só agora funciona. Antes do passo 3 qualquer senha → `400 invalid_credentials` (`email_not_confirmed` ficou **inalcançável** para contas novas: ninguém tem senha antes de confirmar) |
Quem já tinha conta (com senha) recebe o e-mail « vous avez déjà un compte » (**sem link**). Conta existente **sem senha** (nunca confirmou, ou confirmou e abandonou): novo link, o anterior morre. Banida: só o aviso. Contas importadas (E5, confirmadas e com hash) e convites **não mudam** (`create_user` intacta; o gate bcrypt do dump continua verde: 4 contas autenticadas, 9/9 hashes `$2a$10$`).

**Sessão LIMITADA (o ponto que o desenho exigia provar):** `sessions.origin='confirmation'`. `app_auth.session_valid` passou a **recusar** essa origem, e ela é a função usada pelo hook `pre_request` do PostgREST **e** pelo `SessionGuard` do backend → vale **nos dois lugares sem código duplicado**. Só passam: `GET /user`, `POST /logout` e `POST /password/set` (`session_valid_setup`). Vida **1800 s** (`AUTH_SETUP_SESSION_TTL_SECONDS`), não 30 dias; o refresh preserva a origem (continua limitada); a promoção é **uma sessão nova** (a limitada é revogada), então não há TTL « herdado ».
**Atomicidade:** `app_auth.password_first_set(user, session, hash)` faz `UPDATE … where password_hash is null` sob `FOR UPDATE`; recusa se a sessão não é a limitada do próprio usuário, se o e-mail não está confirmado ou se já há senha; revoga todas as sessões e supersede todos os links. `password_set` (troca por recovery/convite) agora também supersede links de `confirmation`.
**Invariante « ninguém loga com a senha escolhida por outra pessoa »:** (a) `/signup` não recebe senha; (b) a única escrita de senha em conta sem hash exige sessão aberta por um link enviado à caixa do dono; (c) **migração de estado:** `30-auth-e4c.sql` apaga o hash de qualquer conta **não confirmada** (resquício da E4b; 0 linhas no dump). Teste: `T21j` (invariante) e IT `a_senha_do_atacante_enviada_no_signup_nunca_entra…`.

**Testes (vermelho → verde):**
| Camada | Vermelho mostrado | Verde |
|---|---|---|
| SQL `pg_t21_signup_senha_depois.sql` (T21a–j: lista branca, estados new/pending/existing/banida, sessão limitada, `password_first_set` única, telefone, privilégios, invariante) | `ERROR: function app_auth.signup_pending(text, jsonb) does not exist` | PASS (rebuild do zero e sobre os dados reais) |
| `pg_http_pre_request.sh` (+1) | — | sessão `confirmation` → **401 no PostgREST real** |
| Unitários (`SignupServiceTest` reescrito, `PasswordSetServiceTest`, `RedeemAndPasswordTest`+4, `SessionServicesTest`+3, `SessionOpenerTest`+1) | **186 erros de compilação** (tipos/assinaturas inexistentes) | 325/325 |
| IT adverso `SignupSenhaDepoisIT` (8): senha do atacante nunca entra; sessão limitada **401 no PostgREST, 401 em `/functions/v1/*`, 403 em `PUT /user` e `/password/change`**, 200 em `GET /user`, refresh a mantém limitada, TTL 30 min; `password/set` única/replay/sessão normal; link de uso único/tipo errado não consome; abandono → novo link; link velho depois de recovery → `otp_expired`; corpos neutros iguais | **o IT achou um vazamento REAL no meu primeiro verde:** `/functions/v1/log-connection` devolvia **200** para a sessão limitada (o `CallerResolver` reutilizava `CurrentUserService.current`, que eu tinha afrouxado para o `GET /user`) — corrigido separando `current` (sessão normal, base de todas as rotas de função) de `currentOrSetup` (só `GET /user`) + teste de unidade | 106 ITs |
**Medido (T19):** conta nova **123,4 ms** × e-mail existente **123,7 ms** (mediana de 9, piso de 120 ms; agora **sem hash em nenhum dos dois caminhos**, só o piso iguala). Log: o IT estendido prova que senha, link `ott`, access/refresh (inclusive os **limitados**) e e-mail não aparecem.

### 10.2 Decisão 2 — `notify-edl`: `accepte`/`addition` só do locatário ou preneur DO EDL
`DefaultEdlNoticeService`: depois de `visibleContext` (RLS), os eventos `accepte`/`addition` exigem `caller ∈ edl.tenantIds()` (privatif = `locataire_id`; commune = preneurs). Quem só **vê** o EDL (bailleur, super_admin, membro da entreprise, outro locatário com leitura) → **403 com a MESMA mensagem de « a RLS não mostra o EDL »** (`EdlAccess.DENIED_MESSAGE`, constante única). Os eventos do lado bailleur (`a_signer`, `bail_a_signer`, `bail_signe`) **não mudaram**.
- **Vermelho comportamental** (não só compilação): `EdlNoticeServiceTest` 16 testes, **1 falha** (« Expecting code to raise a throwable »: o bailleur conseguia disparar `accepte`/`addition`). Verde: 16/16.
- **IT adverso** (`NotificationFunctionsIT`, +2): bailleur, super_admin, membro da entreprise e locatário de **outro** EDL → 403 com **corpo byte-idêntico** (sem `instance`), idêntico também ao de um id **inexistente**; nenhum e-mail saiu; o locatário legítimo e o preneur de EDL `commune` continuam podendo; o bailleur no `commune` → 403.
- **Cliente (E6) — conferido por grep em `frontend/lib` (só leitura):** `notifyAccepte` (`data/datasources/etat_de_lieux.dart:1607`) só é chamado por `locataireAccepter` (l. 1020), e este só pelos fluxos de assinatura **do locatário** (`etat_de_lieux_page.dart:8177` e `:10916`, precedidos de `runLocataireSignatureFlow`; `locataire_profil.dart:2234`; `bail_requirements_dialog.dart:117`); `notifyAddition` (l. 1648) só em `etat_de_lieux_page.dart:12027`, dentro de `if (_isLocataire)`. **O proprietaire não chama nenhum dos dois**: nenhuma mudança necessária (e ambas as funções são best-effort, um 403 seria engolido). Não verifiquei com o app rodando.

### 10.3 Decisão 3 — teto por conta contra ataque distribuído
**Regra (defaults justificados):** `AUTH_ACCOUNT_FAILURE_CAP=20` falhas de login **somadas** em `AUTH_ACCOUNT_FAILURE_WINDOW_SECONDS=86400` (24 h) **vindas de no mínimo `AUTH_ACCOUNT_FAILURE_MIN_IPS=3` IPs diferentes**. 20/dia ≈ 4× o limite antigo de 5 e um dono real quase nunca erra tanto num dia; os 3 IPs fazem com que o erro de digitação do dono (1 IP, no máximo 2) **nunca** dispare — um IP isolado já é freado pelo atraso progressivo (§ 9.7). Disparou → a conta fica **« em desafio »**: o login recusa **tudo, inclusive a senha certa**, com `403 login_verification_required` (mensagem neutra: « …Si ce compte existe, un e-mail de confirmation lui a été envoyé… »), **sem hash e sem ler o banco** (nenhum oráculo de tempo nem sorvedouro de CPU). **Não expira com o tempo** (esperar não ajuda o atacante e **não** trava o dono): o dono desfaz com o **link do e-mail** (`?ott=…&k=login_unlock`, uso único, 24 h) **ou** com « Mot de passe oublié » (resgatar `recovery` também desfaz). **Reenvio:** cada tentativa de login em desafio **pede um novo link** (segundo plano, mesmo tempo de resposta, **no máximo 1/h por endereço**, nada para conta inexistente/banida/sem senha; o link anterior morre: um ativo por vez) — quem perdeu o 1º e-mail ou deixou o link vencer sempre tem saída, e o atacante só consegue forçar ≈ 1 e-mail/h ao dono. Achado do revisor, corrigido: a 1ª versão só enviava o link na falha que disparava o desafio e a mensagem de 403 dizia « envoyé » mesmo sem e-mail novo (vermelho: `PasswordLoginServiceTest` « Wanted but not invoked »; IT `conta_em_desafio_reenvia_o_link…`).
- **Sem oráculo de existência:** a chave é o **texto do e-mail normalizado**, exista a conta ou não; o 20º erro de um e-mail inventado dispara igual, a resposta é byte-idêntica (IT), e **nada é enviado** a endereço inexistente/banido/sem senha. O envio roda numa **thread virtual** (a requisição só enfileira: mesmo tempo com ou sem conta), só para a caixa **real** (o `mailTo` de dev não existe aqui), **1/h por endereço**.
- **O atacante não vence nem ganha informação:** senha certa durante o desafio não o desfaz nem entra; o desafio dispara **uma vez** até o dono agir (no máximo 1 e-mail por ciclo); o link **abre uma sessão normal** (senão o atacante, que continua batendo, re-dispararia o desafio antes de o dono conseguir logar) — equivale ao poder do `recovery` (prova de caixa). Cada ciclo custa ao atacante 20 tentativas e ao dono **um clique**: é incômodo, não bloqueio.
- **Testes:** `InMemoryAccountFailureCapTest` (9: abaixo do teto, soma de IPs, **1 IP nunca dispara**, normalização, janela, `clear`, sem expiração, memória limitada/fail-open, registro por IP e não por falha), `AccountUnlockServiceTest` (5), `PasswordLoginServiceTest` (+4), `RedeemAndPasswordTest`, `LoginUnlockMailComposerTest`; **IT adverso `TetoPorContaIT`** (5, teto 4/2 IPs): ataque distribuído dispara; a senha certa de IP novo é recusada e continua recusada; o dono recebe o link, resgata (200, sessão normal, uso único) e volta a logar; conta **inexistente** responde byte-idêntico e **não** recebe e-mail; 12 falhas de **um IP** não disparam; `recover` também desfaz; **log sem link, senha, e-mail nem IP**. Vermelho: compilação (tipos novos) e `login_unlock` ilegível no helper; verde 5/5.
- **Limites honestos:** estado **em memória** (reiniciar o backend zera os contadores e os desafios — fail-open, como o resto), **20 000 contas rastreadas** (acima disso o par novo passa sem registro), **atrás de proxy exige `TRUST_PROXY=true`** (senão todos os IPs colapsam em um e o teto de 3 IPs nunca dispara). Um atacante com 1–2 IPs **não** dispara o teto (só o atraso progressivo, ≈ 290 tentativas/dia/IP no pior caso): `AUTH_ACCOUNT_FAILURE_MIN_IPS=1` conta tudo, ao custo de o dono que erra 20× no dia ser desafiado (**decisão sua**). `/password/change` com senha atual errada não conta para o teto (só para o atraso).

### 10.4 Números (medidos; `scripts/api/verify.sh` verde em Docker, sandbox vazio)
| Medida | E4/E4b | **E4c** |
|---|---|---|
| Testes unitários/fatia/ArchUnit | 290 | **325**, 0 falhas (ArchUnit 17/17) |
| Testes de integração no sandbox | 88 (+1 desab.) | **106** (+1 desab.), 0 falhas |
| Testes SQL (`run_pg_tests.sh`) | 9 | **10** PASS (`pg_t21`), no sandbox vazio **e** sobre os dados reais |
| Cobertura de linhas (JaCoCo, ≥ 80 % bloqueante) | 97,8 % | **97,9 %** (3096/3162); **100 %** em `auth.service` (471/471), `auth.security` (192/192), `shared.security` (109/109) e nas demais classes sob a regra |
| Contrato `gotrue-dart` 2.27.3 real (PKCE e implicit) | 18/18 | **24/24** nos dois (reescrito ao novo fluxo; inclui a receita `setSession` da E6) |
| Smoke (`smoke.sh`, `smoke_functions.sh`) | OK | OK (smoke cobre limitada: GET /user 200, PostgREST 401, /functions 401, `password/set` 200 e 2ª vez 403) |
| T14 login (senha errada × e-mail inexistente) | 38,7 × 36,7 ms | 38,9 × 37,8 ms |
| RAM `api` (compose, JVM enxuta) | 145,5 MiB ocioso | 143,5 MiB ocioso · **190 MiB** depois dos 2 smokes + contrato (E4: 181,7) |
Arquivos: `infra/docker/pg/post/30-auth-e4c.sql` (novo: `signup_pending`, `session_valid_setup`, `password_first_set`, tipo `login_unlock`, limpeza do estado E4b); `10-app-auth.sql` (lista branca extraída para `signup_meta`, `session_valid` recusa a sessão limitada, `password_set` supersede `confirmation`); novos tipos Java: `PasswordSetService`, `AccountFailureCap`/`InMemoryAccountFailureCap`, `AccountUnlockService`, `LoginUnlockMailComposer`, `ProtectionProperties`, `SignupOutcome`/`SignupStatus`. Variáveis novas (`.env.example`, compose, `application.yml`): `AUTH_SETUP_SESSION_TTL_SECONDS`, `AUTH_ACCOUNT_FAILURE_CAP`, `AUTH_ACCOUNT_FAILURE_MIN_IPS`, `AUTH_ACCOUNT_FAILURE_WINDOW_SECONDS`.

### 10.5 Impacto EXATO no cliente (E6; `frontend/lib/` lido, **não** alterado)
1. **`data/datasources/auth_service.dart` `AuthService.signUp` (l. 120–143):** o `gotrue-dart` 2.27.3 **exige** `password` em `signUp` (assinatura `required String password`, lida no pub-cache). Recomendado: **POST HTTP direto** `{base}/auth/v1/signup` com `{email, data}` e `?redirect_to=` (o app já usa HTTP direto em `password_service.dart` `verifyCurrentPassword`); alternativa: passar um valor descartável (o backend o ignora). A resposta continua sem sessão (`creer_compte_locataire_page` já trata `session == null` com o diálogo « Vérifiez vos e-mails »).
2. **`creer_compte_locataire_page.dart` e `creer_compte_proprietaire_page.dart`:** **remover** os campos `password`/confirmação e `values['password']`; textos dos diálogos de sucesso: « confirmez votre adresse e-mail, puis choisissez votre mot de passe ». ~~O `notify-proprietaire` logo após o signup continua válido~~ — **corrigido na E4d (§ 11.5.2): deixou de funcionar** (o perfil só nasce na confirmação).
3. **`presentation/my_app.dart`:** o handler do link `?ott=…&k=…` (já previsto na E6 para recovery/invite) ganha 2 ramos além de `routeForRecoverySession(needsCompletion:)`: **`k=confirmation`** → `POST /redeem` → se `password_setup_required` mostrar « Choisissez votre mot de passe » (reutilizar o formulário/`PasswordRules` de `reset_password_page.dart`) → `POST /password/set` **por HTTP direto com o `access_token` limitado** → `auth.setSession(refresh_token, accessToken:)` com a resposta (receita validada no contrato) → `/profile`. **Não** chamar `setSession` com a sessão limitada: o `AuthGate` leria `Users_Client` pelo PostgREST e receberia 401. **`k=login_unlock`** → `POST /redeem` → `setSession` → `/profile` (sugerir « Changer le mot de passe »).
4. **`utils/auth_error.dart`:** acrescentar `login_verification_required` (403) → « Par sécurité, la connexion est suspendue. Si ce compte existe, un e-mail de confirmation lui a été envoyé (vérifiez aussi vos courriers indésirables). »; `email_not_confirmed` e `user_already_exists` ficam **inalcançáveis** a partir do signup/login (podem ficar, sem efeito); 429 continua « réessayez dans N s ».
5. **`login_dialog` / `AuthService.signIn`:** nenhuma mudança de chamada; sem senha ainda (conta pendente) o erro é o genérico `invalid_credentials` — convém uma dica « Vous n'avez pas encore choisi de mot de passe ? Utilisez « Mot de passe oublié » » (o recovery de conta sem senha confirma o e-mail e deixa definir a senha por `/password/change` sem senha atual).
6. **`completer_inscription_page.dart` (`updateUser(password:)`)** e **`password_service.dart` `updateUser(password:)`:** já listados na E6 (o backend responde `422 reauthentication_needed` ao `PUT /user` com senha): usar `POST /password/change` (convite/recovery: sem senha atual até 15 min).

### 10.6 Decisões que dependem de você (E4c)
1. **`MIN_IPS=3`** (padrão) × **`1`**: com 3, atacantes de 1–2 IPs ficam só com o atraso progressivo; com 1, o dono que erra 20× num dia é desafiado. Recomendo manter 3 e medir em produção.
2. **O link `login_unlock` abre uma sessão** (login só por prova de caixa, igual ao `recovery`). Alternativa mais rígida: não abrir sessão (o atacante pode re-disparar antes do login do dono). Recomendo manter.
3. **Estado do desafio em memória** (reiniciar zera). Persistir no banco só se houver 2+ instâncias ou deploys frequentes sob ataque.
4. **`manage-user-auth set_password`** (admin define a senha de OUTRA pessoa) contraria o espírito da decisão 1, mas é ação de gestor autenticado e já revoga sessões/links: manter ou trocar por « enviar link de redefinição »? (a UI já tem os dois botões).
5. **(RESOLVIDA na E4d — ver § 11.)** Contas pendentes passavam a criar `Users_Client` na hora, disparar a notificação aos super admins e reservar o telefone; nada as purgava. Agora `Users_Client` e o aviso só nascem na confirmação do e-mail, o telefone duplicado já não é oráculo no `/signup`, e a purga existe (`app_fn.purge_unconfirmed_accounts`).
6. **`gotrue-dart`:** o `signUp` do cliente seguirá exigindo `password` no Dart — adotar o POST direto (§ 10.5.1).

---

## 11. Relatório da E4d — `Users_Client` só depois da confirmação + purga de contas nunca confirmadas (30/11/2026)

**Decisão do usuário (30/11):** contas que se cadastram e NUNCA confirmam o e-mail não criam lixo nem disparam avisos. Isto resolve a decisão pendente do § 10.6 item 5. **Só trilho Postgres** (`infra/docker/pg/post/40-auth-e4d.sql`, novo, idempotente); **nenhuma migration editada** (o trilho Supabase legado continua criando o perfil no INSERT de `auth.users`).

### 11.1 O que mudou
| Peça | Antes | **Agora** |
|---|---|---|
| Perfil `Users_Client` | gatilho `on_auth_user_created` no INSERT de `app_auth.users` | **dois gatilhos**, ambos `tgenabled='O'`: `on_auth_user_created` (`AFTER INSERT … WHEN email_confirmed_at IS NOT NULL`: convite, administração, importação, view `auth.users`) e `on_auth_user_confirmed` (`AFTER UPDATE OF email_confirmed_at … WHEN old IS NULL AND new IS NOT NULL`: o `ott_redeem`) |
| `public.handle_new_auth_user()` | `ON CONFLICT (id) DO UPDATE` (reescrevia perfil existente), `search_path=public` | **idempotente**: se o perfil existe, `RETURN` antes de qualquer INSERT (o `ON CONFLICT DO NOTHING` sozinho não bastaria: o gatilho de unicidade de telefone é `BEFORE INSERT`, roda antes da arbitragem); `search_path=''`; `EXECUTE` revogado de API |
| Metadados do cadastro | lidos no INSERT | ficam em `app_auth.users.raw_user_meta_data` (lista branca `signup_meta`: só `locataire`/`proprietaire`) até a confirmação |
| Aviso `nouveau_proprietaire` | disparava no cadastro | dispara **só na confirmação** (é `AFTER INSERT` em `Users_Client`, que agora só nasce nela); nome com escape de Markdown, inalterado |
| Cadastro com telefone de outro locataire ativo | `23505` → « Database error saving new user » (**oráculo de existência de telefone**) | `/signup` 200 neutro; **na confirmação** o perfil nasce **sem o telefone**, a confirmação conclui, e um evento `profile_phone_dropped` (**sem o número**) vai para `app_auth.audit_log`; o dono preenche o telefone em « Mon Profil ». Resposta HTTP do `/redeem` com as mesmas chaves de uma confirmação normal (IT). **Só no UPDATE de confirmação**: num INSERT já confirmado (convite/admin) o `23505` continua (quem convida está presente → `PhoneAlreadyUsed`) |
| Purga | — | `app_fn.purge_unconfirmed_accounts(p_older_than interval, p_limit int default 500)` + serviço Java + gancho do agendador |

### 11.2 Purga — critérios (todos, ao mesmo tempo)
`email_confirmed_at IS NULL` **e** `password_hash IS NULL` **e** `created_at < now() - p_older_than` **e** sem linha em `Users_Client` (um perfil arrastaria dado de negócio pelo `CASCADE`: nunca se toca) **e** sem link de uso único ainda válido (quem acabou de pedir novo link não é purgado). **Nunca** entram: contas confirmadas, convidadas (confirmadas, mesmo sem ativar — EDL as referencia; por isso `needs_completion` **não** é critério), importadas pela E5 (todas confirmadas). O banco recusa janela `< 1 dia` (`22023`; o link de ativação vale 24 h) e limita o lote a 1..1000 — **não confia no Java**. Devolve **só a contagem**. Remove sessões, refresh tokens e links por FK em cascata e **apaga explicitamente** `audit_log` (sem FK). Concorrência: o `DELETE` reavalia `email_confirmed_at IS NULL` sob o lock da linha (teste de corrida: confirmação aberta + purga → a conta sobrevive, a purga esperou 1,5 s no lock).
- **Privilégios (T15/T2 intactos):** a função fica em `app_fn` (dono `app_fn_owner`, `search_path=''`, `EXECUTE` só `app_api`). O dono ganhou o **mínimo por coluna** em `app_auth` (`USAGE`; `SELECT (id, email_confirmed_at, password_hash, created_at)` + `DELETE` em `users`; `SELECT (user_id)` + `DELETE` em `audit_log`; `SELECT (user_id, consumed_at, superseded_at, expires_at)` em `one_time_tokens`) — **nenhum** INSERT/UPDATE, nada em `sessions`/`refresh_tokens`, `email`/`token_hash`/metadata ilegíveis (T23g). Nenhum papel de API ganhou nada.
- **Java (`auth`):** `PurgeProperties` (`api.auth.purge`; **`AUTH_PURGE_UNCONFIRMED_DAYS` padrão 7, mínimo 1 — a subida FALHA com menos**; `AUTH_PURGE_BATCH_SIZE` padrão 500, 1..1000), `AccountPurgeRepository`/`JdbcAccountPurgeRepository` (`22023` → `IllegalArgumentException`), `UnconfirmedAccountPurge`/`DefaultUnconfirmedAccountPurge` (repete lotes enquanto vierem cheios, teto 20 rodadas = 10 000 contas; log só com a contagem), `UnconfirmedAccountPurgeTask implements shared.scheduling.ScheduledTask` (`name()`, `every()` = 1 dia, `run()`). **Nada é agendado**: sem `@Scheduled`, sem `@EnableScheduling`, sem `pg_cron`; a E10 coleta os beans `ScheduledTask`. `.env.example`, compose e `application.yml` atualizados.
- **Removido (código morto):** o `catch PhoneAlreadyUsedException` do `DefaultSignupService` e a tradução de 23505 em `registerPending` (o cadastro não toca mais em `Users_Client`). A exceção continua viva no caminho do convite.

### 11.3 TDD e testes (vermelho → verde, com mutação)
- **Vermelho SQL:** `pg_t22` contra a função antiga → `ERROR: Ce numéro de téléphone est déjà utilisé…` (a confirmação desfazia o `ott_redeem`: **conta travada para sempre**); depois do `40-…sql`, verde. `pg_t21` mudou de propósito (T21a4/T21h: perfil só na confirmação; telefone já não é oráculo no signup) — vermelho observado antes de editar. Java: `PurgePropertiesTest`/`UnconfirmedAccountPurgeTest`/`…TaskTest`/`JdbcAccountPurgeRepositoryIT` escritos antes (vermelho = erro de compilação), depois o código.
- **Mutação (o teste da purga morde):** removi uma a uma as cláusulas « sem perfil », « sem link válido », « sem senha », « e-mail não confirmado », « piso de 1 dia », « apaga audit » — **todas** derrubaram `pg_t23` (as duas últimas — confirmado/senha — só caíram depois de acrescentar a conta « confirmou, ainda sem senha »; a falha do 1º desenho foi achada assim) e a corrida `pg_t23b` falha se o `DELETE` não reavaliar.
- **SQL adverso novo:** `pg_t22_perfil_na_confirmacao.sql` (T22a–h: 0 perfil e 0 aviso antes da confirmação; depois, aviso == nº de super admins ativos; replay/reenvio/UPDATE sem transição não duplicam; `type_code` hostil → locataire; nome `[x](http://evil)` escapado; INSERT já confirmado cria perfil; perfil pré-existente com telefone em conflito **não** quebra nem muda; telefone alheio descartado + primeira senha ainda funciona; bailleur mantém o número; 2 gatilhos, `tgenabled='O'`), `pg_t23_purge_nao_confirmadas.sql` (T23a–g: confirmada/importada/convidada/« confirmou sem senha »/nova/link válido/com perfil/com hash **intactas**; janelas `0`, `1 h`, `23 h`, negativa, nula → recusadas; lote `1`/`0`/enorme; idempotência; recadastro após purga = `created`; privilégios), `pg_t23b_purge_concorrencia.sh`.
- **Java novo:** `PerfilNaConfirmacaoIT` (HTTP de ponta a ponta: sem perfil/aviso antes; proprietaire inativo e **1 aviso por super admin** com o nome escapado depois; telefone duplicado: mesmas chaves do `/redeem`, perfil sem telefone, define a senha e **loga**), `JdbcAccountPurgeRepositoryIT`.

### 11.4 Números (medidos, sandbox vazio; `scripts/api/verify.sh` verde em Docker)
| Medida | E4c | **E4d** |
|---|---|---|
| Testes unitários/fatia/ArchUnit | 325 | **331**, 0 falhas (ArchUnit 17/17) |
| Testes de integração (sandbox) | 106 (+1 desab.) | **110** (+1 desab.), 0 falhas |
| Testes SQL (`run_pg_tests.sh`) | 10 | **13** PASS (`pg_t22`, `pg_t23`, `pg_t23b`) |
| Cobertura de linhas | 97,9 % | **97,9 %** (3130/3197); **100 %** em `auth.service` (489/489), `auth.security` (192/192) |
| Contrato `gotrue-dart` 2.27.3 | 24/24 | **24/24** |
| Purga: 20 000 contas pendentes (cada uma com sessão), lotes de 1000 | — | **1 074 ms** no total (SQL puro, transação revertida) |

### 11.5 Impacto EXATO no cliente (E6; `frontend/lib/` **não** alterado)
1. **O app só encontrará `Users_Client` depois de confirmar o e-mail** (e, para entrar, depois de criar a senha). Nada no cliente deve ler/escrever `Users_Client` entre o `signUp` e o `/redeem`; a sessão limitada continua recusada pelo PostgREST, então na prática o primeiro acesso a `Users_Client` é depois do `password/set`. O `AuthGate` já trata perfil ausente? **Verificar na E6** (perfil existe no 1º `GET` após `password/set`: ele nasceu no `/redeem`).
2. **`notify-proprietaire` (corrige § 10.5.2): deixa de funcionar na prática.** O app o chama logo depois do `signUp`, quando **ainda não há perfil** → a rota responde `no_recent_signup` e **nenhum e-mail** sai. A notificação **in-app** aos super admins continua (agora na confirmação). Ver decisão 1 abaixo.
3. **Telefone descartado em silêncio** se pertencer a outro locataire ativo: o formulário de cadastro não pode prometer que o número foi guardado; em « Mon Profil » vazio o app deve sugerir « Ajoutez votre numéro de téléphone » (o `PUT`/`UPDATE` com número já usado continua devolvendo `23505`).
4. **`utils/auth_error.dart`:** o ramo « Database error saving new user → telefone » do **signup** fica **morto** (o cadastro nunca mais devolve isso); pode ser removido ou mantido (inofensivo).
5. Contas que nunca confirmarem **desaparecem** após `AUTH_PURGE_UNCONFIRMED_DAYS` (7): quem clicar num link antigo recebe `otp_expired` e precisa se cadastrar de novo (o e-mail fica livre).

### 11.6 Decisões que dependem de você (E4d)
1. **E-mail ao admin do novo proprietaire:** hoje morto (item 11.5.2). Opções: **(a)** o backend envia o e-mail no momento do `/redeem` de um proprietaire (exige uma porta entre `auth` e `notification`, que o ArchUnit hoje proíbe — criar um evento/interface em `shared`); **(b)** aceitar só a notificação in-app; **(c)** o app chama `notify-proprietaire` de novo depois do `password/set` (a rota exigiria « conta criada há < 15 min », hoje contada a partir de `Users_Client.created_at` = confirmação — passaria). Recomendo **(c)** (zero backend; 1 chamada no E6) ou (a) se quiser que independa do cliente.
2. **Janela de 7 dias** (`AUTH_PURGE_UNCONFIRMED_DAYS`): o link de ativação vale 24 h; 7 dias dão folga e mantêm o recadastro simples. Mais curto = menos lixo, mais cliques perdidos.
3. **Perfis legados de contas não confirmadas** (só existem em bases criadas antes da E4d; **0** nos 9 usuários importados): a purga os **pula** de propósito (não arrasta dado de negócio). Se existirem em algum ambiente, limpar à mão.
4. **Agendar a purga** fica para a E10 (um `ScheduledTask` pronto). Até lá, nada a remove automaticamente.

---

## 12. Relatório da E8a — arquivos no Garage (S3) com URLs pré-assinadas (30/11/2026)

> **Nada commitado, nenhum push.** Nenhum contêiner/volume `supabase_*`, nem `frontend/` (a E8b ajusta o `StorageService`), nem Coolify/cloud tocados. Garage `dxflrs/garage:v2.6.0` (nó único). Estado final: `api`/gateway/Mailpit **parados**; Garage no perfil `storage` (mantido de pé); sandbox **com os dados reais** (« TUDO OK »).

### 12.1 Desenho (e o que o consultor apontou antes do código)
| Decisão | Por quê |
|---|---|
| **Upload em 2 etapas com staging privado** (`incoming`): (1) `upload-url` → o SERVIDOR escolhe o nome final, confere tipo/tamanho/permissão e assina um PUT para uma chave de staging; (2) `commit` relê o objeto, valida **tamanho, tipo e assinatura binária** e só então **copia** para o nome final (nunca sobrescreve) | o Garage não confere conteúdo; o `Content-Type`, o `Cache-Control` e o `Content-Length` **vão dentro da assinatura** (medido: trocar qualquer um → 403), mas um HTML disfarçado de PNG passaria. O staging **não** pode ser o bucket `photos` (o modo website serve qualquer chave dele em público) |
| **Leitura pública das fotos = modo « website » do Garage atrás do gateway** (`/storage/v1/object/public/photos/<caminho>` → `photos.web.garage`); `Host` fixo no nginx, só GET/HEAD | o Garage não tem ACL; **a forma da URL pública não muda** em relação ao Supabase (`StorageService._pathFromPublicUrl` continua valendo). O `Cache-Control` gravado no objeto (`public, max-age=31536000, immutable`) é devolvido (verificado no smoke) |
| **Dois endpoints S3**: interno (`S3_ENDPOINT=http://garage:3900`: HEAD/cópia/remoção/leitura em fluxo) e **público** (`S3_PUBLIC_ENDPOINT`, `server` próprio do gateway na porta `S3_PUBLIC_PORT`=54433, **sem reescrita de path**, Host repassado, `client_max_body_size 20m`, só GET/HEAD/PUT) | o SigV4 cobre host e path: assinar para `garage:3900` deixaria o navegador sem acesso; reescrever o prefixo no nginx quebraria a assinatura. CORS do bucket (origens = `ALLOWED_ORIGINS`) só no Garage; o gateway não acrescenta CORS aqui (não duplica) |
| **Assinaturas e cofre nunca têm URL reutilizável**: só leitura **em fluxo pelo api** (`GET /object/documents/<caminho>`, `Cache-Control: no-store`, a RLS é revalidada a CADA leitura); `sign` para eles → 400 `presign_not_allowed` (depois de autorizar: quem não pode vê 403) | preserva « assinaturas nunca em cache » e « o acesso do bailleur acaba com o contrato ». Fotos de EDL (não sensíveis) recebem URL assinada de 60–600 s |
| **Nomes gerados pelo servidor**: `<pasta>/<uid do JWT>/<32 hex aleatórios>.<ext>`; EDL: `etat_de_lieux/<id>/<tipo>/<uid>/<hex>.<ext>`. O dono é SEMPRE o do JWT; o caminho recebido é validado por `ObjectPath` (segmentos `[A-Za-z0-9._-]`, sem `.`/`..`/vazio/barra) | sem path traversal e sem sobrescrita; satisfaz `documents_locataire_path_chk` (`coffre/<owner_id>/%`); o « dono » de um arquivo de EDL (exigido por `documents_edl_delete`) está no próprio caminho, sem tabela de metadados |
| **Recibo do commit = HMAC-SHA256** (`STORAGE_SIGNING_KEY`, domínio separado do JWT), 15 min, forma canônica (sem bits sobrando no base64), campos revalidados ao decodificar | sem estado no servidor; o commit só confia no que ele mesmo assinou |
| **O app não vê `service_role`**: os predicados SQL existentes rodam com os direitos do chamador (`CallerRights`: `BEGIN READ ONLY; SET LOCAL ROLE authenticated; claims`) | mesmo mecanismo da § 9.1 |

### 12.2 Infra
| Peça | Arquivo | Notas |
|---|---|---|
| Serviço `garage` (perfil `storage`, `mem_limit 128m`, S3 só em `127.0.0.1:GARAGE_S3_PORT`=54432 para administração) | `infra/docker-compose.pg.yml`, `infra/docker/garage/garage.toml` | **nenhum segredo no arquivo**: `GARAGE_RPC_SECRET`/`GARAGE_ADMIN_TOKEN` vêm do `.env`. Volume `habitafrance_garage_data` **`external`** de propósito: o `down -v` do `rebuild_sandbox.sh` não apaga os arquivos (provado: o volume sobreviveu ao rebuild desta etapa) |
| Bootstrap idempotente | `scripts/pg/garage_up.sh` (cria o volume, sobe, espera) → `scripts/pg/garage_bootstrap.sh` | layout de nó único; **chave importada com o par FIXO do `.env`** (`S3_ACCESS_KEY` = `GK`+24 hex, `S3_SECRET_KEY`); buckets `photos` (website), `documents`, `incoming` (website **negado** nos dois); CORS (`incoming`: PUT; `documents`: GET/HEAD); expiração de 1 dia em `incoming`. Rodado 3×: « já existe » nas repetições. A imagem não tem shell → CLI por `docker exec … /garage` e CORS/expiração por `curl --aws-sigv4` |
| Gateway | `infra/docker/gateway/nginx.conf` | **o 501 de `/storage/v1` saiu**: `/storage/v1/object/public/photos/*` → Garage website; o resto de `/storage/v1/*` → api (CORS do api); 2º `server` :8081 = endpoint S3 público |
| Variáveis novas (`.env`/`.env.example`, sem valores) | `GARAGE_RPC_SECRET`, `GARAGE_ADMIN_TOKEN`, `S3_ACCESS_KEY`, `S3_SECRET_KEY`, `S3_PUBLIC_ENDPOINT`, `S3_PUBLIC_PORT`, `GARAGE_S3_PORT`, `GARAGE_CAPACITY`, `S3_BUCKET_INCOMING`, `STORAGE_UPLOAD_URL_SECONDS` (300), `STORAGE_TICKET_SECONDS` (900), `STORAGE_READ_URL_MAX_SECONDS` (600), `STORAGE_PER_MINUTE` (120) | `STORAGE_SIGNING_KEY` já existia. Sem a chave/credenciais as rotas respondem **503** e o resto da API segue de pé; chave presente mas < 32 bytes **impede a partida** |
| `scripts/api/mvn.sh` | repassa `S3_*`/`STORAGE_SIGNING_KEY` aos ITs (endpoint público dos testes = `garage:3900`) | o Garage precisa estar de pé (`scripts/pg/garage_up.sh`) para o `verify.sh` completo; o `--quick` não depende dele |

### 12.3 Contrato REST (`/storage/v1`) — o que o `StorageService` precisa chamar
Todas as rotas exigem **`Authorization: Bearer <access_token>`** (nosso JWT, sessão NORMAL; a limitada do link de confirmação → 401; sessão revogada → 401). Corpo de erro **em JSON simples + chave `error`** (mesmo contrato do `/functions/v1`; também `code`, `error_code`, `msg`, `message`), `x-supabase-api-version` em toda resposta. JSON em `snake_case`. CORS: os métodos agora incluem **DELETE**.

| Rota | Entrada | Saída | Equivalente atual no `StorageService` |
|---|---|---|---|
| `POST /storage/v1/object/upload-url` | `{"folder": "chambres" \| "immeubles" \| "pieces" \| "inventaire" \| "photos" \| … (1 segmento `[a-z][a-z0-9_]{0,31}`) \| "signatures" \| "coffre" \| "etat_de_lieux/<id>/<tipo>", "content_type": "image/jpeg\|png\|webp" (coffre também `application/pdf`; signatures só `image/png`), "size": <bytes>}` | `200 {"url", "headers": {"content-type", "cache-control"}, "ticket", "bucket": "photos"\|"documents", "path", "expires_in": 300}` | início de `upload()`/`uploadDocument()`: a **pasta** é a mesma de hoje; o **nome** passa a ser do servidor |
| *(PUT direto)* | `PUT <url>` com **exatamente** os `headers` devolvidos e o corpo = o arquivo (o `Content-Length` é o do corpo e tem de ser igual a `size`) | `200` do Garage (vazio) | `uploadBinary(...)` |
| `POST /storage/v1/object/commit` | `{"ticket": "<ticket>"}` | `200 {"bucket", "path", "public_path"?}` — `public_path` = `/storage/v1/object/public/photos/<path>` só para fotos | o retorno de `upload()` (URL pública para fotos; `doc:<path>` para `documents`) |
| `GET /storage/v1/object/public/photos/<path>` **(sem token)** | — | a imagem, `Cache-Control: public, max-age=31536000, immutable`, `Access-Control-Allow-Origin: *` | `getPublicUrl(path)` — **mesma forma de URL** |
| `POST /storage/v1/object/sign/documents/<path>` | `{"expires_in": 60..600}` (limitado; padrão 60) | `200 {"signed_url", "expires_in"}` (URL do endpoint S3 público, válida só até `expires_in`) | `createSignedUrl(path, s)` — **só fotos de EDL**; assinaturas/cofre/foto pública → `400 presign_not_allowed` |
| `GET /storage/v1/object/documents/<path>` | — | os bytes, `Content-Type` do objeto, `Cache-Control: no-store` (assinatura/cofre) ou `private, max-age=3600` | `download(path)` / `downloadBytes(ref)` |
| `DELETE /storage/v1/object/<photos\|documents>` | `{"prefixes": ["<path>", …]}` (≤ 100; **tudo ou nada**) | `200 [{"name": "<path>"}, …]` (apagar o que não existe não é erro) | `remove([path])` |

**Erros** (`code` → HTTP): `bad_jwt` 401 · `forbidden` 403 (**mensagem única** « Accès refusé à ce fichier. » para « não existe », « não é seu » e « sem vínculo »: sem oráculo de existência) · `not_found` 404 (leitura permitida de objeto inexistente; bucket desconhecido) · `bad_request` 400 (pasta/caminho inválido, incluindo `etat_de_lieux/abc/…`, lista de remoção vazia ou > 100) · `file_type_not_allowed` 415 · `file_too_large` 413 (+ `max_bytes`) · `validation_failed` 422 (`size` ≤ 0) · `invalid_upload` 422 (recibo adulterado/expirado, tamanho/tipo/conteúdo diferentes do declarado — o staging é **apagado**) · `upload_not_found` 409 (o PUT não chegou ao staging) · `presign_not_allowed` 400 · `over_request_rate_limit` 429 + `Retry-After` (120/min por usuário) · `storage_unavailable` 503.
**Limites por área:** fotos públicas 20 MiB (jpeg/png/webp) · arquivos de EDL (bucket `documents`) 10 MiB (jpeg/png/webp) · assinaturas 2 MiB (png) · cofre **10 485 760 B** (pdf/jpeg/png — o CHECK de `Documents_Locataire.taille`). **gif não é mais aceito.**

### 12.4 Autorização — as 11 políticas de `storage.objects` → regra Java → teste
`PolicyFileAuthorizer` escolhe uma `AreaPolicy` por área (polimorfismo; área sem política = negado). O banco decide pelo **mesmo predicado SQL**, avaliado com os direitos do chamador (`JdbcFileAccessRepository`).
| Política (SQL) | Regra Java | Onde é provado |
|---|---|---|
| `photos_auth_insert`, `photos_owner_delete` (`foldername[2] = uid`), `photos_owner_select` (leitura pública no gateway) | `PublicPhotoPolicy`: escrever/apagar só se o `uid` da pasta é o do JWT (e o nome é gerado a partir do JWT) | `PolicyFileAuthorizerTest`; IT `foto_nunca_cai_na_pasta_de_outro_usuario`, `foto_ciclo_completo…` (outro usuário → 403 e a foto continua) |
| `documents_sig_all` | `SignaturePolicy`: só o dono, em tudo | IT `assinatura_so_o_dono_le_sem_cache_e_sem_url_assinada` (corpo do 403 **idêntico** ao de um caminho inexistente) |
| `documents_edl_insert/select` (`can_access_edl(foldername[2]::bigint)`) | `EdlFilePolicy`: `public.can_access_edl(id)` como o chamador. O id é validado como **numérico ≤ 18 dígitos** antes (a política antiga estouraria o cast → 500) | IT `edl_as_duas_partes_…`, `edl_inexistente_ou_com_id_nao_numerico_nunca_vira_500` |
| `documents_edl_update/delete` (`+ owner_id = uid`) | remover = `can_access_edl` **E** ser o `uid` da pasta do caminho (a outra parte vê, não apaga). **`update` (upsert) não existe**: cada envio é um nome novo | IT: o bailleur lê o arquivo do locataire, `DELETE` → 403, o arquivo continua; o autor apaga |
| `documents_coffre_owner` | `CoffrePolicy`: dono lê/escreve/apaga | IT `cofre_o_dono_envia_le_e_apaga…` |
| `documents_coffre_proprietaire_select` (`actif` ∧ `can_read_locataire_document(owner_id)`) e `documents_coffre_candidature_select` (`actif` ∧ `can_read_candidature_document(id)`) | leitura de terceiros só se `EXISTS (Documents_Locataire d WHERE storage_path = :caminho AND actif AND (can_read_locataire_document(d.owner_id) OR can_read_candidature_document(d.id)))` **como o chamador** (a RLS da tabela, com os mesmos predicados, também filtra: defesa em profundidade). Terceiros **nunca** escrevem, apagam nem recebem URL assinada | IT: locataire B → 403 mesmo com a linha ativa; bailleur sem vínculo → 403; EDL de entrada **sem** a assinatura do locataire → 403 (anti-colheita); com assinatura → 200 + `no-store`; **documento substituído (`actif=false`) → 403**; **sortie finalisée → 403**; candidatura consentida → 200, recusada (`ignore`) ou revogada → 403, outro proprietaire → 403 |
| **Deriva** | `StoragePolicyDriftIT`: hash SHA-256 de `policyname|cmd|qual|with_check` de `pg_policies` (`storage.objects`) — falha se alguém mexer numa política sem reabrir o Java | hash `c8604734…0142` |
**Mutações** (o teste morde): `CoffrePolicy.canRead → true` derrubou 3 ITs; remover a checagem do dono em `EdlFilePolicy.canDelete` derrubou o IT de EDL. Remover `AND d.actif` do SQL **não** derruba nada **de propósito** (mutante equivalente: a RLS de `Documents_Locataire` repete `actif`).

### 12.5 TDD (vermelho → verde) e números
| Lote | Vermelho (antes do código) | Verde |
|---|---|---|
| Modelo (`ObjectPath`, `FileType`, `StorageObject`, `UploadDestination`) | erros de compilação (tipos inexistentes) | 66 testes |
| Serviços (autorizador, recibo HMAC, upload/commit, leitura, remoção) | erros de compilação (« cannot find symbol ») | 58 testes, **verdes de primeira** (os adversos do IT é que provam: ver mutações acima) |
| ITs com banco + Garage reais (`StorageHttpIT` 20, `S3FileStoreIT` 5, `StorageDisabledIT` 2, `StoragePolicyDriftIT` 1) | — (escritos depois do verde dos serviços: **honesto**, a camada HTTP/S3 não teve vermelho observado; as mutações acima foram o contra-teste) | 28/28 |
| Medidas finais (`scripts/api/verify.sh`, sandbox vazio, Docker) | | unitários **457** (ArchUnit **19** regras: + « SDK da AWS só em `repository`/`config` » e « controller de arquivos não conhece o armazenamento »), integração **138** (+1 desabilitado), 0 falhas; JaCoCo **98,0 %** (3667/3742); `fichier.service` **213/213** e `fichier.model` **131/131** (regra de 100 % bloqueante, acrescentada ao `pom.xml`) |
| `scripts/pg/run_pg_tests.sh` | | 13 PASS |
**Smoke real** (`scripts/api/smoke_storage.sh`, gateway → api → Garage; todas as verificações **OK**): foto (upload-url → PUT direto ao endpoint S3 público → commit → leitura anônima pelo gateway com `Cache-Control` de 1 ano, 1 só `Access-Control-Allow-Origin`; HEAD; POST/`..` recusados); HTML disfarçado de PNG → commit 422 e nunca público; PUT com corpo maior que o assinado → 403; assinatura (`no-store`, sem token 401, sign 400); arquivo de EDL (URL assinada 200 → adulterada 403 → **expirada após 62 s: 400**; preflight CORS 200 para a origem do app, 403 para outra); remoção (foto some do caminho público).

### 12.6 RAM (`docker stats`; JVM enxuta da E3, `mem_limit 256m`)
| | Antes (E4c) | **E8a** |
|---|---|---|
| `api` ocioso (reinício + 40 s) | 143,5 MiB | **144,2 MiB** |
| `api` depois do smoke de arquivos | 190 (smokes + contrato) | **199,8 MiB** (pico do cgroup 215) |
| `api` sob carga de arquivos (commit de 10 MB + **8 clientes × 6 downloads de 10 MB em fluxo = 480 MB em 5,0 s** + 160 pedidos de `upload-url`) | — | **208,7 MiB**; pico do cgroup **225 MiB de 256**; nenhum OOM (o download é fluxo em blocos, nunca `readAllBytes`) |
| Imagem do `api` | 574 MB | 591 MB (+17 MB do AWS SDK com `url-connection-client`; sem Netty/Apache) |
| **Garage** | — | **7,0 MiB** ocioso · 9,3 MiB depois de gravar 10 MB · 8,5 MiB sob os 48 downloads (limite 128); imagem 98,9 MB |
| Gateway (+ 2º `server`) | 18 MiB | 19,5 MiB |
`scripts/api/measure_storage_ram.sh` reproduz a carga. **A folga do `api` sob carga é de ~31 MiB**: se houver rajadas de downloads grandes, suba `mem_limit` para 320m (não necessário nas medições). **Build nativo (GraalVM) NÃO reavaliado**: o AWS SDK exigiria novas dicas de reflexão (não verificado).

### 12.7 Referências a arquivos que NÃO existem mais (os 28 arquivos do Storage antigo)
`scripts/pg/report_dangling_storage_refs.sh` (somente leitura; só contagens; verifica a existência no Garage por HEAD assinado). **Medido no sandbox com os dados reais**: 28 objetos distintos referenciados, **28 inexistentes** (= os 28 do dump) em 31 referências: `Chambres.main_photo` 2, `Chambres.room_photos` 3, `Immeubles.main_photo` 1, `Immeubles.common_photos` 2, as **4 colunas de assinatura** de `etat_de_lieux` (4 EDL × 4), `user_signatures.signature_url` 4, `Documents_Locataire.storage_path` 3; `Pieces`, `Inventaire`, observações de EDL e `media_url`: 0. Modos de escrita (**nenhum executado de verdade**): `LIMPAR_REFS_ENSAIO=sim` (faz e **desfaz**: rodado, nada mudou — conferido) e `CONFIRMA_LIMPAR_REFS=sim` (COMMIT; **decisão sua**). A limpeza anula textos, remove elementos de arrays/JSONB, usa um savepoint por coluna (os gatilhos de EDL arquivado/`Contrat_Archives` recusam e são reportados) e **não toca** `user_signatures` e `Documents_Locataire` (NOT NULL/UNIQUE: apagar a linha é decisão sua).

### 12.8 O que a E8b (`frontend/lib`) precisa mudar — lista exata
1. `EnvConfig.storageAvailable` → **verdadeiro em `pg`**; remover `StorageUnavailableException`/`assertAvailable` nesse alvo; ligar `EnvConfig.supabaseUrl` (gateway) como base de `/storage/v1`.
2. `StorageService.upload(...)`: trocar `uploadBinary` por **3 chamadas HTTP** (`package:http`, com `Authorization: Bearer <access_token>`): `POST upload-url` → `PUT url` com os `headers` devolvidos (nunca definir `content-length` à mão) → `POST commit`. O retorno é o do `commit`: fotos → `base + public_path`; `documents` → `doc:<path>`. A pasta (`folder`) continua igual; **remover** a montagem do nome (`$folder/$ownerId/$ts.$ext`) — o servidor o gera. `upsert` deixa de existir.
3. `StorageService.uploadDocument(path:)` (usado por `SignaturesDatasource.materializeForEdl` e `DocumentsLocataireDatasource.upload`) → `uploadDocument(folder:, …)` com `folder = etat_de_lieux/<id>/signatures` e `coffre`; **o caminho devolvido** é o que vai para `storage_path` (o `DocumentRules.pathFor` não é mais usado) e para `bail_*_signature_url`/`doc:` do EDL.
4. `resolveUrl`: para fotos de EDL → `POST sign`; para **assinatura e cofre** (hoje `createSignedUrl(…, 60)`) **não existe mais URL assinada**: usar `downloadBytes` (já é o que o `PrivateImage` faz para assinaturas; o `CoffreDocumentViewer` também baixa bytes).
5. `downloadBytes`: privado → `GET /storage/v1/object/documents/<path>` com o Bearer (404 → `null`; 403 → `null`); público → `GET` da URL (CORS `*` já entregue pelo gateway).
6. `delete`: `DELETE /storage/v1/object/<bucket>` com `{"prefixes":[path]}`; a foto pública continua extraindo o caminho de `…/object/public/photos/`.
7. **Tipos e limites**: `gif` sai (`_mimeType`); `webp` entra; HEIC que a compressão não reduzir falha no servidor (413/415) — mostrar `userMessage`. Fotos de EDL vão ao bucket `documents` (**10 MiB**, não 20); o alvo de compressão de 4 MB já cabe. Cofre: 10 485 760 B (= `DocumentRules`).
8. Tratar os erros novos (`file_too_large`, `file_type_not_allowed`, `invalid_upload`, 429 com `Retry-After`, 503 `storage_unavailable`) em `authErrorMessage`/`userMessage`.
9. `.env.dev`: `S3_PUBLIC_ENDPOINT` precisa ser alcançável **pelo navegador** (dev: `http://127.0.0.1:54433`) e coincidir com o do `api`; o app **não** precisa conhecê-lo (a URL assinada já o contém).
10. Miniaturas continuam desligadas (`imageTransformEnabled` falso em `pg`).

### 12.9 Riscos, limites e decisões que dependem de você
1. **Os 28 arquivos antigos não voltam**: rode `CONFIRMA_LIMPAR_REFS=sim scripts/pg/report_dangling_storage_refs.sh` (anula fotos/assinaturas dos EDL; **as 4 `user_signatures` e as 3 linhas do cofre ficam** — apagá-las é decisão sua) ou deixe as referências quebradas (o app mostra « imagem quebrada »). Nada foi executado.
2. **Fotos sem `commit`** nunca existem no nome final (ficam no staging privado). O staging tem **expiração de 1 dia configurada** no Garage (`PutBucketLifecycle` aceito); **a execução da expiração não foi observada** (o worker roda por data; não esperei 24 h). Até lá, restos de PUT sem commit ocupam espaço (limite por usuário: 120 pedidos/min; cada PUT ≤ 20 MiB).
3. **Endpoint S3 público em produção** exige um nome (ex.: `s3.<domínio>`) com TLS no proxy do Coolify, `Host` preservado e o mesmo valor em `S3_PUBLIC_ENDPOINT`; `GARAGE_S3_PORT`/admin **não** devem ser publicados lá. Em dev as portas ficam em loopback.
4. **Backup em duas partes**: `pg_dump` + volume `habitafrance_garage_data` (nó único, `replication_factor = 1`).
5. O bootstrap passa o par de chaves como argumento do `docker exec` (visível por instantes no `ps` desta máquina). Em produção importe a chave pela API de administração do Garage (token no `.env`) — **não implementado**.
6. Leitura em fluxo pelo `api` ocupa uma thread virtual por download e ~31 MiB de folga de RAM no pior caso medido (item 12.6).
7. **gif removido** e limite de 10 MiB em fotos de EDL: mudanças de contrato já registradas na lista da E8b.
8. Garage é AGPL-3.0 (uso como serviço sem modificação; **não verificado juridicamente**). `v3.0.0-beta1` existe; fixado em `v2.6.0`.
9. **Não verificado:** UI no navegador (preflight CORS foi provado com `curl`, não com o `fetch` do Flutter web); tráfego real do `supabase_flutter`; expiração de 24 h do staging; build nativo com o AWS SDK; `Content-Length` assinado com proxy de produção que reescreva o corpo (chunked).

## 13. Relatório da E9a — tempo real próprio (LISTEN/NOTIFY → SSE) no lugar do Supabase Realtime (30/11/2026)

> **Nada commitado, nenhum push.** Nenhum contêiner/volume `supabase_*`, nem `frontend/` (a E9b troca o `RealtimeService`), nem Coolify/cloud tocados. Código: `backend/api/.../temps_reel/` · SQL: `infra/docker/pg/post/50-realtime.sql` (idempotente, **não** altera as migrations) · gateway: `infra/docker/gateway/nginx.conf` + `nginx.main.conf`. O app só precisa saber **que** algo mudou em `Notifications`, `Demandes_Contact` ou `Messages` (o `payload` do Supabase já era ignorado); o dado em si continua vindo do PostgREST **sob RLS**.

### 13.1 Desenho e decisões
| Decisão | Por quê |
|---|---|
| **Um gatilho `AFTER INSERT/UPDATE/DELETE … FOR EACH ROW`** (`zz_app_rt_emit`) nas 3 tabelas → `pg_notify('app_realtime', payload)`; função `SECURITY DEFINER` do `app_fn_owner` em schema **privado `app_rt`** (ninguém de API tem USAGE/EXECUTE) | o NOTIFY é **transacional** (rollback não emite); sob `session_replication_role=replica` (restauração do dump) os gatilhos nem disparam; `tgenabled='O'` como o `restore_dump.sh` exige. Um erro no rastro **nunca** quebra a escrita de negócio (`exception when others → warning`) |
| **Payload mínimo** `{"t","id","op","to":[uuids]}` — tabela, id da linha, operação e **destinatários** (≤ 4 UUID ≈ 230 B; teto do NOTIFY 8000 B, guarda em 7900) | nenhum corpo, título, nome, e-mail, telefone ou endereço. Destinatários = **exatamente quem a RLS deixa ler**: `Notifications.recipient_id`; `Messages.sender_id`/`recipient_id`; `Demandes_Contact.locataire_id` + `Immeubles.owner_id` (resolvido por PK no gatilho, que lê só `(id, owner_id)`). UPDATE = **OLD ∪ NEW** (quem perdeu a linha também invalida o cache). `recipient_id` nulo (linha legada) = **nenhum evento** |
| **O cliente recebe só `{table, op, id}`** — a audiência **não** é repassada | `Messages` traz o UUID da contraparte; um erro de roteamento vaza no máximo « algo mudou na tabela X » |
| **SSE (não WebSocket)** + `Authorization: Bearer` (token **fora da URL**: URL vai para log de proxy) | verificado no código do `package:http 1.6.0` (o do `pubspec.lock`): `BrowserClient` usa `fetch` + `ReadableStream` (**streaming real**, aceita cabeçalhos) e `IOClient` faz streaming nativo. O `EventSource` do navegador não manda `Authorization` — por isso **não** serve. Não executado num navegador (E9b/E7) |
| **Escrita só pela thread da requisição (thread virtual)**; o barramento **só enfileira** (`ArrayBlockingQueue`, 64) | cliente lento **nunca** bloqueia quem publica nem os outros: fila cheia → descarta o pendente e deixa **um** `resync` (reler tudo custa menos que segurar memória). Teste: 100 000 publicações com o escritor travado levam < 2 s |
| **Filtro por destinatário sem consulta ao banco**: índice `usuário → assinantes` (`DefaultEventBus`); publicar custa O(destinatários), não O(conexões) | 100 % de linhas cobertas e **mutação** provada (ver § 13.4) |
| **UMA conexão dedicada de LISTEN** (`habitafrance-realtime` em `pg_stat_activity`, fora do Hikari), `select 1` a cada 30 s (conexão meio-aberta estoura no `socketTimeout`), **reconexão com backoff exponencial 0,5 s → 30 s + jitter**, sobe mesmo com o banco fora; ao **restabelecer** avisa `onGap` → todo cliente recebe `resync(source_lost)` e **todo cursor morre** (nova época) | provado com `pg_terminate_backend` (IT) e com **`docker restart` real do Postgres** (smoke) |
| **Anel de 1000 eventos para `Last-Event-ID`** (id = `<época>.<seq>`; época nova a cada partida/perda da escuta) | o token dura 900 s: **toda** conexão é recriada a cada 15 min. Sem replay, cada cliente releria as 3 tabelas a cada 15 min. O replay é **filtrado pela audiência de quem pede**; cursor desconhecido/antigo/de outra época → `resync(cursor_expired)` |
| **Revalidação em lote** das sessões abertas a cada 30 s (`app_auth.sessions_valid_many`, **uma** consulta por até 500 sessões, mesmas regras de `session_valid`) | logout, ban, apagamento ou fim da sessão derrubam o stream em **≤ 30 s** (`REALTIME_REVALIDATE_SECONDS`); nunca uma consulta por evento. Falha do banco na rodada **não** derruba ninguém (cai no `exp`, ≤ 15 min) |
| **Heartbeat 15 s + sonda de 200 ms** | cliente que some só é descoberto na **2ª** escrita depois do FIN (a 1ª provoca o RST). Medido: sem a sonda, 500 conexões fechadas **não liberaram as vagas em 30 s** (429 ao reabrir). Com ela a vaga volta em **≤ 15,2 s** |
| **Tetos configuráveis** `REALTIME_MAX_PER_USER` (5) e `REALTIME_MAX_TOTAL` (500) → **429 `too_many_streams`** + `Retry-After: 10`; admissão atômica (200 threads disputando 5 vagas: exatamente 5) | em vez de `evict-oldest` (6 abas se expulsariam em laço) |
| **`AuthenticatedPrincipal` ganhou `expiresAt`** (claim `exp`); **sem `exp` o stream é recusado** (fail-closed) | o stream fecha **no instante exato** do `exp` (sem a tolerância de 5 s do verificador JWT) |

### 13.2 CONTRATO (o que a E9b implementa)
**Rota:** `GET {SUPA_URL_PG}/realtime/v1/stream` (gateway → `api`; prefixo mantido).

| | |
|---|---|
| **Requisição** | `Authorization: Bearer <access_token do usuário>` (**não** a anon key) · `Accept: text/event-stream` · opcional `Last-Event-ID: <época>.<seq>` do último `change` visto. Token na URL **não vale** (401). Só `GET` (POST → 405/403). CORS: `last-event-id` permitido; origem fora de `ALLOWED_ORIGINS` → 403 |
| **Resposta 200** | `Content-Type: text/event-stream;charset=UTF-8`, `Cache-Control: no-store`, `X-Accel-Buffering: no`, corpo em *chunks* que nunca termina sozinho |
| **Erros (antes de qualquer byte do stream)** — `application/problem+json` mesmo com `Accept: text/event-stream` | **401 `bad_jwt`** (sem token, token ruim, assinatura de outra chave, **vencido** — mesmo dentro dos 5 s de tolerância —, sem `exp`) · **401 `session_not_found`** (sessão **limitada** do link de e-mail, revogada, usuário banido/apagado) · **429 `too_many_streams`** + `Retry-After: 10` · **503** (banco indisponível; tente de novo) · 405 |

**Quadros** (texto UTF-8, separados por linha em branco):
```
retry: 3000
event: ready
data: {"resumed":false,"heartbeat_seconds":15,"expires_at":1790000000}      <- 1º quadro; expires_at = exp do JWT (epoch s)

id: k2x9p.41
event: change
data: {"table":"Messages","op":"INSERT","id":123}                          <- table ∈ {Notifications, Demandes_Contact, Messages}; op ∈ {INSERT, UPDATE, DELETE}

event: resync
data: {"reason":"overflow"}                                                  <- reason ∈ {overflow, source_lost, cursor_expired}; SEM id

: hb                                                                         <- comentário a cada 15 s (+ uma sonda ~200 ms depois)

event: bye
data: {"reason":"token_expired"}                                             <- reason ∈ {token_expired, session_ended, server_shutdown}; o servidor fecha em seguida
```
**O que o cliente faz:**
1. `change` → invalidar o prefixo de cache da tabela (`Notifications→notifications:`, `Demandes_Contact→demandes:`, `Messages→messages:`) e incrementar `revision` + `entityRevision` (exatamente o `_onChange` de hoje). O `id` da linha **não** precisa ser lido.
2. `resync` → invalidar **os 3 prefixos** e incrementar as revisões (algo se perdeu).
3. `ready` com `resumed:false` → o cursor não foi retomado (ou conexão nova): **invalidar os 3 prefixos** (cobre o intervalo entre a carga inicial e o stream). `resumed:true` → o servidor já reenviou o que faltou.
4. Guardar o `id:` do último `change`; ao reconectar, mandá-lo em `Last-Event-ID`.
5. **Reconectar sempre** quando o stream acabar (`bye`, fim do corpo, erro de rede): **com o access token atual** (`auth.currentSession`), backoff 1 s → 30 s com jitter; zerar o backoff depois de um `ready`. Em **401**: forçar `refreshSession()`; se falhar, parar (o `signedOut` cuida). Em **429**: respeitar `Retry-After`. Em 5xx: backoff.
6. O servidor **fecha a cada ~15 min** (`bye token_expired`, no `exp` do JWT) — é o fluxo normal: reconectar com o token renovado e `Last-Event-ID` (sem releitura).
7. Atraso máximo para a queda por logout/ban: **30 s** (`REALTIME_REVALIDATE_SECONDS`); para liberar a vaga de um cliente que sumiu: **≤ 15,2 s**.

**Garantias:** (a) um usuário **só** recebe eventos de linhas que a RLS lhe deixa ler (destinatários computados no gatilho a partir das mesmas colunas das políticas); (b) **nada** de conteúdo, nome, e-mail, telefone ou UUID no fio (teste); (c) entrega **pelo menos uma vez** com possível duplicata no replay — invalidar cache é idempotente; (d) sem garantia de ordem entre tabelas.

### 13.3 SQL e infra
- `50-realtime.sql` cria: schema `app_rt` (`audience`, `event`, `emit`), 3 gatilhos, `grant select (id, owner_id) on Immeubles to app_fn_owner` (único privilégio novo; **sem DML**) e `app_auth.sessions_valid_many(uuid[], uuid[])` (dono `app_auth_owner`, `EXECUTE` só `app_api`; passa no T15). Não vai ao Supabase nem ao Coolify sem decisão (o Coolify ainda é o Supabase legado).
- **Limite conhecido:** apagar um **imóvel** faz `Demandes_Contact.immeuble_id → NULL` (FK `SET NULL`); como o imóvel já não existe no gatilho, o **dono não é resolvido** (o evento vai só ao locatário). Quem apaga já invalida o próprio cache na ação.
- Gateway: `location /realtime/v1/` com `proxy_buffering off`, `proxy_cache off`, `gzip off`, `Connection ""`, `proxy_read_timeout 300s`, só `GET`/`OPTIONS`, **sem CORS próprio** (provado: 1 só `Access-Control-Allow-Origin`). `nginx.main.conf` eleva `worker_connections` a 4096 (cada SSE = 2 conexões; o padrão 1024 cortaria em ~500). Um só worker.
- Compose/`.env.example` (sem valores): `REALTIME_MAX_PER_USER`, `REALTIME_MAX_TOTAL`, `REALTIME_HEARTBEAT_SECONDS`, `REALTIME_QUEUE_CAPACITY`, `REALTIME_REPLAY_BUFFER`, `REALTIME_REVALIDATE_SECONDS`; `API_MEM_LIMIT` (novo).
- Encerramento: `RealtimeLifecycle` (`SmartLifecycle`, fase máxima) fecha os streams com `bye server_shutdown` **antes** do shutdown gracioso do Tomcat (senão ele esperaria streams que não acabam). Bean `@Lazy(false)`: a produção sobe com inicialização preguiçosa e o LISTEN existe **antes** do 1º cliente (verificado em `pg_stat_activity` logo após a subida).

### 13.4 TDD, testes e números (medidos; `scripts/api/verify.sh` verde em Docker, sandbox VAZIO)
**Honestidade sobre o TDD:** o SQL foi **vermelho → verde** de verdade (`pg_t24_realtime.sql` falhou com « schema app_rt does not exist » antes do `50-…`). No Java escrevi os testes **antes** do código, mas o primeiro `mvn` rodou depois de os dois existirem (não guardei um vermelho de compilação); em compensação fiz **mutação** nas regras críticas e cada uma derrubou testes: (M1) publicar a todos os assinantes → 3 falhas; (M2) replay sem filtro de audiência → falha « cursor_valido_repete_so_o_que_o_usuario_pode_ver »; (M3) fila cheia sem descartar → 2 falhas (incl. o teste de cliente lento, 10 s); (M4) sem teto por usuário → 3 falhas. Os itens do heartbeat/sonda, do `Content-Type` do erro e da vaga não liberada nasceram de **falhas observadas** no smoke/medição.

| | |
|---|---|
| Testes unitários (`mvn test`) | **530** verdes (era 457; **+70** do `temps_reel`: modelo 14, serviço 52, config 4; +3 regras ArchUnit) |
| Testes de integração (`*IT`) | **166** (era 138; 1 *skipped* herdado), dos quais **28 novos**: `RealtimeStreamIT` 19 (servidor real, Postgres real, `HttpClient` em fluxo), `PostgresEventSourceIT` 7, `JdbcSessionStatusRepositoryIT` 2 |
| ArchUnit | 22 regras; **+3** (driver `org.postgresql` só em `repository`/`config`; `temps_reel` só depende de `shared`; barramento/modelo sem HTTP) |
| JaCoCo | bundle **98,1 %** das linhas (mín. 80 %); **`temps_reel.service` 272/272 e `temps_reel.model` 84/84 = 100 %** (regra bloqueante nova), `config` 39/39, `repository` 101/106, `controller` 22/23 |
| Testes SQL (`run_pg_tests.sh`) | **15/15 PASS**, incl. `pg_t24_realtime.sql` (payload, audiência, privilégios, gatilhos em `O`, `sessions_valid_many`) e **`pg_t24b_realtime_notify.sh`** (NOTIFY **real**: INSERT como `authenticated` sob RLS, rollback sem evento, linha sem destinatário sem evento, cascata, sem conteúdo no payload; **7** eventos exatos) |
| **Adversos provados (IT, servidor real)** | A **nunca** recebe evento de B (nem o intruso, nem no replay); nada de corpo/título/UUID/e-mail no fio; sem token / lixo / chave de outra assinatura / **vencido há 2 s (dentro da tolerância)** / sessão **limitada** / revogada / banido → **401**; token na URL → 401; método errado → 405; 3ª conexão do usuário e 6ª no total → **429** com corpo `problem+json`; preflight CORS com `last-event-id` e origem estranha → 403; **cursor** de outro usuário/época não vaza nem repete; vencimento do token → `bye token_expired` em ≤ 10 s; logout/ban → `bye session_ended` em ≤ 8 s; heartbeat; vaga devolvida ao fechar; **inundação de 3000 eventos** → o cliente recebe ou `resync`, a conexão continua viva; **cliente que nunca lê** (socket mudo) não atrasa os outros; **queda do LISTEN** (`pg_terminate_backend`) → `resync(source_lost)` e volta a entregar; banco fora na partida não derruba o serviço |

### 13.5 RAM e latência (MEDIDAS — `scripts/api/measure_realtime.sh`, 500 streams **pelo gateway**, 100 usuários × 5, imagem real com os `JAVA_OPTS` do compose + AOT)
Configuração final **medida**: `-Xmx160m` (era 96) e `mem_limit` **352m** (era 256) — 2ª rodada completa, com o contêiner de 352m (uma 1ª rodada, com 320m, deu os mesmos números dentro de ±10 MiB; o maior RSS visto nas 4 execuções com `-Xmx160m` foi **296 MiB**). Coluna « api » = `docker stats` (3 amostras, máximo); « RSS » = `VmRSS` do JVM; « pico cgroup » = `memory.peak`. Latência = do **INSERT no Postgres** (`clock_timestamp()` dentro do comando) até o quadro chegar ao cliente (n = 150 por estágio; 0 perdidos).
| Conexões SSE | api (stats) | api RSS | pico cgroup | threads | gateway | latência p50 / p95 / p99 / máx |
|---|---|---|---|---|---|---|
| **0** (~40 s após subir; em repouso longo: 157 MiB) | **163,1 MiB** | 190 | 169 | 33 | 4,1 MiB | — |
| **100** | 176,9 | 203 | 183 | 49 | 7,0 | **5,1 / 6,3 / 7,3 / 78,7 ms** (o máx. é aquecimento do C1 no 1º estágio) |
| **500** | **219,8** | **244** | 225 | 49 | 19,2 | **5,1 / 6,4 / 6,9 / 7,4 ms** |
| 0 de novo (fecharam todas; o SerialGC não devolve heap) | 234,7 | 261 | 242 | 49 | 4,7 | — |
| **500 outra vez** (as vagas voltaram) | 243,6 | **269** | **251** | 49 | 18,8 | 5,3 / 6,5 / 7,2 / 7,8 ms |
- **Custo por conexão ≈ 165 KiB de RSS (~100 KiB de heap)**: buffers do Tomcat (cabeçalhos 16 KiB × 2, leitura/escrita 8 KiB × 2) + pilha da thread virtual estacionada + objetos do Spring Security/MVC. Alavanca **não aplicada** (muda todo o `api`): `server.max-http-request-header-size` 16 KB → 8 KB economiza ~16 KiB/conexão.
- **Com a configuração anterior (`-Xmx96m`, 256m) o serviço dá `OutOfMemoryError: Java heap space` com ≤ 100 conexões** (observado; limiar exato não medido). Com `-Xmx160m` 500 conexões passam e **700 estouram** (GC em *thrash*, *timeouts* de conexão; sem OOM-kill): por isso o **teto padrão é 500** (`REALTIME_MAX_TOTAL`) — acima disso, 429, nunca queda. Com `-Xmx256m`/512m o mesmo 500 deu RSS 253 MiB.
- **Recomendação (aplicada nos defaults):** `-Xmx160m` + `mem_limit 352m` (RSS máximo visto 296 MiB; folga de 56). O pico do cgroup com 500 streams foi 225–278 MiB. **O RAM ocioso do `api` subiu ~13 MiB** (157–163 vs 144 da E8a: beans do tempo real + heap maior; **não isolei** a parcela de cada um). Gateway: 19 MiB com 500 streams (limite 48).
- Latência: **~5 ms de mediana** do commit ao cliente (inclui o `docker exec`→psql→NOTIFY→LISTEN→fila→nginx→cliente); a cauda (até 78 ms no 1º estágio, 8–26 ms nos demais) é aquecimento do C1/GC. Cliente Python `asyncio` na mesma máquina; **não** é latência de rede real.
- **Build nativo GraalVM:** não reavaliado nesta etapa (a decisão de 30/11 mantém a JVM; o tempo real não acrescenta reflexão nova além do AWS SDK da E8a). **Não verificado.**

### 13.6 Smoke real (`scripts/api/smoke_realtime.sh`; `RESTART_PG=1` acrescenta a queda real)
Gateway → `api` → Postgres, 3 atores descartáveis (apagados no fim): `Messages` A→B chega a **B e A, não a C**; `Notifications` para C chega **só a C**; `Demandes_Contact` de C no imóvel de B chega a **C e B, não a A**; nada de corpo/título/UUID no fio; logout fecha o stream com `bye/session_ended`; **`docker restart habitafrance_pg_db`**: o `api` perde a escuta, loga « indisponível (PSQLException) » (só a classe), reconecta em ~1,5 s, os clientes recebem `resync/source_lost` e o evento seguinte volta a ser entregue sem vazar. **OK.**

### 13.7 O que o `RealtimeService` do app (E9b) tem de mudar — lista EXATA (`frontend/lib/data/cache/realtime_service.dart` + 2 pontos)
1. `EnvConfig.realtimeAvailable` (`config/env_config.dart`): **verdadeiro também em `pg`** (hoje `!usesOwnBackend`).
2. `RealtimeService.start()`: no alvo `pg`, em vez de `_client.channel(...).onPostgresChanges(...)` ×3, **abrir um stream** com `package:http` (`Client.send(Request('GET', Uri.parse('${EnvConfig.supabaseUrl}/realtime/v1/stream'))` com `Authorization: Bearer ${auth.currentSession.accessToken}`, `Accept: text/event-stream`, `Last-Event-ID` se houver) e decodificar `utf8` + quebra em linhas → quadros (separados por linha em branco; ignorar linhas que começam com `:`). Os alvos `local/online/cloud` **mantêm** o caminho Supabase (cinco linhas do `switch`).
3. Mapa `_tables` continua a ser a fonte da verdade (`Demandes_Contact→CacheKeys.demandes`, `Notifications→CacheKeys.notifications`, `Messages→CacheKeys.messages`); `change` chama o `_onChange(prefix)` **existente**; `resync` e `ready` com `resumed:false` chamam `_onChange` nos **3** prefixos.
4. **Reconexão** com backoff (1→30 s + jitter, zera no `ready`), guardando o `id:` do último `change` em `Last-Event-ID`; `stop()` cancela a assinatura e fecha o cliente (e zera o backoff); tratar 401 (`auth.refreshSession()` uma vez; falhou → parar), 429 (`Retry-After`), 5xx.
5. **Token**: reconectar sempre com `currentSession.accessToken` **atual** (o servidor fecha no `exp`, ~15 min); opcional: assinar `onAuthStateChange` → `tokenRefreshed` para reabrir **antes** do `bye`.
6. `my_app.dart` (3 chamadas `start()/stop()`): sem mudança de contrato; `start()` continua idempotente. `RealtimeRefreshMixin`/`CacheKeys`: **sem mudança**.
7. Testes de Dart: o parser de quadros (puro) e a decisão « evento → prefixos a invalidar » devem ser **funções puras** testáveis sem rede; o `fetch` real em navegador é o que **ainda não foi provado**.
8. CLAUDE.md: a seção « Cache + Realtime » diz « publicação `supabase_realtime` reduzida a 3 tabelas » — atualizar para « no alvo `pg`, SSE do `api` (§ 13) ».

### 13.8 Riscos, limites e decisões que dependem de você
1. **Aprovar a mudança de RAM do `api`**: `-Xmx96m→160m` e `mem_limit 256m→352m` (necessária para o tempo real; 96 m estoura com < 100 streams). Se preferir manter 96 m, o tempo real só cabe com `REALTIME_MAX_TOTAL` muito baixo (não medido) ou reduzindo o custo por conexão (cabeçalho de 8 KB, ou servlet assíncrono que não segura a pilha — mais complexo).
2. **500 streams é o teto medido**; acima exige mais RAM (≈ 0,17 MiB/conexão) ou alterar o desenho. Uma instância só (o barramento e o anel são em memória; **mais de uma instância do `api`** exige que cada uma escute o LISTEN — já funciona — mas o `Last-Event-ID` só retoma na **mesma** instância; trocar de instância cai em `resync`, correto porém mais caro).
3. **Não verificado:** `fetch`/`ReadableStream` real do Flutter web contra este servidor (só o cliente Python/`HttpClient`); proxy do Coolify (Traefik/Caddy) com *buffering* de SSE — exige `X-Accel-Buffering`/desligar compressão e `idle timeout` > 15 s no proxy de produção; navegador por trás de proxy corporativo que bufferiza.
4. **Janela de revogação de ≤ 30 s** entre logout/ban e a queda do stream (o PostgREST já recusa na hora); reduzir `REALTIME_REVALIDATE_SECONDS` custa 1 consulta em lote por rodada.
5. **Imóvel apagado → o dono não recebe o evento da demanda** (§ 13.3). Notifications com `recipient_id` nulo (legado) nunca geram evento — consistente com a RLS (ninguém as lê).
6. O `docker restart` do Postgres foi feito **no sandbox** (não no `supabase_*`). Sandbox final **com os dados reais** restaurados e « TUDO OK » (ver LOG).
7. **Evict-oldest × 429:** escolhi 429 por usuário; um dev que faça *hot restart* do Flutter várias vezes em < 15 s pode ver 429 e deve tentar de novo (`Retry-After: 10`). Mudar para « expulsa a mais antiga » é uma linha, mas 6 abas se expulsariam em laço.
