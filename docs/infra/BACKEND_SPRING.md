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
1. **Enumeração no `/signup` (T19):** hoje `422 user_already_exists` (é o que o app trata). Neutralizar (200 igual + e-mail « vous avez déjà un compte ») exige **confirmação de e-mail ligada** e mudar o app — recomendo manter até a E6 e decidir lá.
2. **Janela de reuso do refresh = 10 s:** dentro dela dois refresh tokens válidos coexistem (só guardamos hashes) até a próxima rotação. Pode-se reduzir (ex.: 3 s) se o cliente não tiver corridas.
3. **Rate limit em memória, instância única:** reiniciar zera os contadores; acima de 50 000 chaves rastreadas ele deixa passar (fail-open consciente). Redis só se houver 2+ instâncias.
4. **`AUTH_REHASH_ON_LOGIN`:** a chave existe no `.env.example`, mas **não está implementada** (comportamento = falso, correto para o *soak* de 2 semanas). Implementar na E11 (cuidado: `password_set` revoga as outras sessões; precisa de uma função própria de rehash).
5. **`apikey` não é validado** (a anon key é pública; o Kong fazia isso no Supabase). Se quiser, comparar com `AUTH_ANON_KEY` custa 5 linhas e não protege nada de verdade.
6. **Argon2 `t = 4`** (contrato dizia 2): aceita? Reavaliar com o tempo medido no VPS.
7. **Bloqueio de conta por falhas (5 → 15 min)** permite a um terceiro **travar a conta de outro** de propósito (DoS de conta). Mitigação possível: bloquear por (conta, IP). Mantive o contrato.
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
| Realtime/Storage/funções (`/functions/v1`) | — | **não existem ainda** (E4/E8/E9) | — |

### 8.10 Riscos restantes
- **Banco fora do ar:** devolve 500 genérico (retentável pelo cliente); **não testado** com o Postgres parado.
- **Concorrência do `ott_redeem`** foi provada no SQL (T3); em Java só há o teste sequencial (2º uso → `otp_expired`).
- `audit_log` guarda IP e User-Agent (dado pessoal); a retenção de 90 dias **só vale quando o agendador da E10 existir**.
- Antivírus/prefetch: o resgate é `POST` (não consome o token num GET), como previsto no § 3.7; **não** exercitado com um cliente de e-mail real.
- O nativo (§ 8.5) e a imagem JVM usam `lazy-initialization`: erros de configuração fora das beans de segurança só aparecem na **primeira requisição** (o healthcheck a provoca logo na partida).
- `TRUST_PROXY=true` é OBRIGATÓRIO atrás de proxy (item 9 de § 8.8) e só atrás do **nosso** proxy: o backend usa o **último** elemento de `X-Forwarded-For`.
