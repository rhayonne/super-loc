# Backend próprio — Java + Spring Boot (decisão de 29/11/2026)

> Substitui a escolha de **Deno** registrada em `MIGRATION_POSTGRES.md` § 12 (item 5). A parte SQL (schema `app_auth`, RLS, testes adversos) **não muda**: é independente da linguagem.

## 1. Decisão
- Backend em **Java + Spring Boot**, no **mesmo repositório** (pasta `backend/`).
- Substitui: **GoTrue** (login), as **10 edge functions**, o **Storage** e o **Realtime** do Supabase.
- **PostgREST fica** como API de dados (396 chamadas `.from(` no Flutter). Substituí-lo por endpoints Spring seria uma reescrita de meses, à parte — decisão do usuário, não feita.

## 2. Versões (verificadas em fontes de 29/11/2026; confirmar em start.spring.io antes de fixar)
| Item | Escolha | Fonte / ressalva |
|---|---|---|
| Java | **25 LTS** | Oracle Java SE Support Roadmap: Java 25 LTS, suporte premier até 09/2030 e estendido até 09/2033. **Java 27** saiu em 09/2026 (InfoQ) mas é **não-LTS** (suporte até 03/2027). Próximo LTS: Java 29 (09/2027) |
| Spring Boot | **4.1.x** (último patch GA) | InfoQ (semana de 08/06/2026) e HeroDevs: 4.1.0 em 10/06/2026. O 4.2 estava previsto para 11/2026 (4.2.0-M2 em 25/09/2026): **não confirmado como GA** |
| Compatibilidade | Boot 4.1 documenta Java 17 a 25 | spring.io (doc 4.1, milestone): **verificar** na doc final |
| JDK no PC | só Java 21 | build e testes **dentro de Docker** (Maven + JDK 25), nada instalado no host |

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
