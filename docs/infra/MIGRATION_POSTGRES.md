# Migração Supabase -> PostgreSQL « pur » + API própria (Arquitetura B)

> **Fase 1 — Estudo (29/11/2026). Nenhuma alteração de banco, de volume ou de código foi feita.**
> Decisão do usuário (29/11/2026, explícita): *« eu quero full dentro do postgresql, ou seja, o controle de usuários feito de outra forma, vamos ter que instalar o hash e fazer um endpoint para isso »* -> **Arquitetura B**, sem GoTrue. Esta decisão **substitui** a conclusão « ne pas migrer » de [POSTGRES_PUR_VS_SUPABASE.md](POSTGRES_PUR_VS_SUPABASE.md); os dados medidos daquele documento continuam válidos e são reutilizados aqui. A decisão não é reaberta; a opção A fica apenas como régua de custo/risco.
>
> Legenda: **medido** = lido/contado neste estudo (comando reproduzível citado); **estimado** = ordem de grandeza sem medição; **não vérifié** = não foi possível verificar nesta fase (Docker nativo inativo, nenhum contêiner lançado).

---

## 0. Resumo (leia isto primeiro)

1. **O acoplamento barato está resolvido pelo próprio dump.** `auth.uid()` do Supabase é apenas `current_setting('request.jwt.claims')::jsonb->>'sub'` (corpo copiado do dump, § 3.2). Manter um schema `auth` com `uid()/jwt()/role()` idênticos, e um PostgREST que preenche `request.jwt.claims`, faz com que **as 181 políticas RLS de `public` + 11 de `storage` e os 15 testes SQL de `backend/supabase/tests/` rodem sem reescrita** (os testes já usam `set_config('request.jwt.claims', ...)` + `set local role authenticated`). **Nenhuma política usa `auth.jwt()`/`auth.role()`** (0 ocorrências nas 150 migrations) — as claims úteis são só `sub` e `role`.
2. **O acoplamento caro é `auth.users`**, não `auth.uid()`: **22 FKs** do schema `public` apontam para `auth.users(id)` (a maioria `ON DELETE CASCADE`: `Users_Client`, `Factures`, `Notifications`, `Documents_Locataire`, `User_Payment_Methods`…), 1 trigger (`on_auth_user_created` -> `handle_new_auth_user`) e **2 funções `SECURITY DEFINER`** (estado final: `list_invited_locataires`, `search_locataires`) leem `auth.users.raw_user_meta_data->>'needs_completion'`. Solução sem editar migrations históricas: § 3.3.
3. **Recomendação (um caminho):** **B-compat** — um único serviço **Deno** (`api`) que (i) fala o **subconjunto do protocolo GoTrue** que o `gotrue-dart` já usa (`/token`, `/signup`, `/logout`, `/user`, `/recover`) + 2 endpoints novos (`/redeem`, `/password/change`), (ii) hospeda as **10 edge functions** atuais (mesmas URLs `/functions/v1/<nome>`), (iii) opcionalmente os arquivos e o realtime. **PostgREST permanece** (396 `.from(` + 21 `.rpc(` dependem do dialeto dele). Hash **argon2id calculado no serviço** (não em SQL), JWT assinado no serviço, **revogação imediata** via `db-pre-request`. O app Flutter **mantém `supabase_flutter`** como transporte; muda ~6 arquivos (§ 3.9).
4. **Esforço:** núcleo (auth + funções + dados + cliente + QA) **24–31 dias de trabalho**; opcionais (Storage próprio, Realtime próprio, agendador) +6,5–8,5 d; corte local + runbook +1,5 d. Total **~32–41 d** (estimativa). Detalhe em § 7.
5. **O que bloqueia a Fase 2 e depende de você:** § 9 (escopo local-only vs Coolify/cloud é a decisão nº 1).

### Aviso honesto sobre RAM (o número, sem reabrir a decisão)
> **Atualização E1 (§ 14):** medido no sandbox, o PostgREST fica em **~65 MiB** (não 12) e o Postgres em **~38 MiB**; os 12 MiB do `rest` de 29/11 não foram reproduzidos — ver § 14 antes de usar os números abaixo.
Medido em 29/11: **auth ≈ 20 MiB, rest ≈ 12 MiB, db ≈ 80 MiB**; os grandes postos são **realtime ≈ 270, edge-runtime ≈ 200, storage ≈ 150, kong ≈ 100** (total light ≈ 850 MiB). Só o auth custa 20 MiB; um serviço Deno que o substitua tende a pesar **mais** (estimado 60–110 MiB; só um binário Go ficaria comparável). Logo **B não se justifica por memória e sim por controle/independência**. O ganho aparece apenas se B também absorver edge/storage/realtime/kong (ver § 2). Docker Desktop está parado neste momento: **os números não foram re-medidos hoje**.

---

## 1. Inventário exato do que o GoTrue faz hoje e o código usa

Método (reproduzível a partir da raiz do repo): `grep -rnE '\.auth\.|\.auth$' lib` (33 linhas, 17 arquivos); `grep -rn currentUser lib` (115); `grep -rn 'auth\.' backend/supabase/functions`; `grep -rn 'auth\.users\|auth\.uid()' backend/supabase/migrations`; leitura do dump `~/backups/habitafrance/db-20261129-2046.dump` (PostgreSQL 17.11) com `strings` e descompressão zlib dos blocos de dados (somente leitura, nenhum restore).

### 1.1 Cliente Flutter (`supabase_flutter 2.18.3`, `gotrue 2.27.3`)

| Capacidade GoTrue | Uso no código (medido) | B precisa reimplementar? |
|---|---|---|
| `signInWithPassword` | `AuthService.signIn` (envolto em `runZonedGuarded`, timeout 12 s); `_handleActivationLink` (legado `?email=&temp=`) | **Sim** (`POST /token?grant_type=password`). O caminho legado `?temp=` pode ser **removido** (convites antigos: reenviar) |
| `signUp` (+ `data` = metadados, `emailRedirectTo`) | `AuthService.signUp` (cadastros locataire/proprietaire) | **Sim** (`POST /signup`), com **lista branca** de campos |
| `signOut(scope: global)` | `AuthService.signOut` (+ `timedOut`), `my_app` (3 chamadas), 14 ocorrências de `signOut` | **Sim** (`POST /logout?scope=`), revogando a família de refresh tokens |
| Refresh automático + rotação (`enable_refresh_token_rotation=true`, `refresh_token_reuse_interval=10`) | invisível no app (gotrue-dart); `onError` de `onAuthStateChange` trata refresh token inválido (`my_app.dart:~200`) | **Sim** (`POST /token?grant_type=refresh_token`), com detecção de reuso |
| `onAuthStateChange` (`initialSession`, `signedIn`, `userUpdated`, `passwordRecovery`, `signedOut`, `fromBroadcast`) | `my_app.dart` (switch de 5 eventos), `auth_gate.dart` (StreamBuilder), `confirmation_locataire_page.dart`, `AuthService` — 6 referências | Fica no **gotrue-dart** (B-compat). `passwordRecovery` **deixa de existir** (substituído pela decisão local pós-`/redeem`) |
| Sincronização entre abas (BroadcastChannel `sb-<host>-auth-token`, `fromBroadcast`) | `my_app.dart` ignora eventos retransmitidos (convite/recovery); bug S2-21 já documentado | Gratuito em B-compat; **teria de ser reescrito** num cliente próprio |
| PKCE (`code_challenge`, `?code=`, `exchangeCodeForSession` automático) | `resetPasswordForEmail`, `isFailedRecoveryCodeExchange`, `recoveryRedirectUrl` (`?recovery=1`), cooldown 60 s por causa do *code verifier* | **Eliminado** em B (link -> página do app -> `POST /redeem`), § 3.7 |
| Recovery / reset (`resetPasswordForEmail`, `/auth/v1/verify?type=recovery`, `AuthChangeEvent.passwordRecovery`, `/reset-password`, página « lien expiré ») | `PasswordService` (10 refs), `reset_password_page.dart`, `my_app._handleRecoverySession` + `routeForRecoverySession` | **Sim** (`POST /recover` neutro + OTT `recovery`), ~100 linhas Dart |
| Convite de locataire (edge `invite-locataire`: `createUser` com senha aleatória, `generateLink({type:'recovery'})`, 1 token ativo por conta, TTL `otp_expiry=86400`) | `EtatDesLieuxDatasource.inviteLocataire` (4 chamadas `invite`), `UserManagementDatasource.createUser`, `EntreprisesDatasource.createProprietaire` | **Sim**: OTT `invite` de uso único, **no máximo 1 ativo por (user, kind)** (reproduz « reenviar invalida o link antigo ») |
| `needs_completion` (em `user_metadata`; `userMetadata['needs_completion']` lido em `auth_gate`, `my_app` x3; **zerado pelo próprio cliente** via `updateUser(data:{needs_completion:false})` em `completer_inscription_page.dart:134`) | 3 contas no dump têm o flag | **Sim, mas endurecido**: vira coluna servidor `app_auth.users.needs_completion`, só o servidor a zera (§ 3.8) |
| Troca de senha (`updateUser(password)`) + verificação da senha atual por **POST HTTP direto** a `/auth/v1/token?grant_type=password` (`PasswordService.verifyCurrentPassword`, evita o bug S2-21) | `ChangePasswordSection`, `PasswordService.updatePassword` (mapeia `same_password`, `weak_password`, `reauthentication_needed`, `session_not_found`, 429) | **Sim**: `POST /password/change {current, new}` (servidor verifica a atual e revoga as outras sessões); `PUT /user` limitado |
| Ban/unban (`ban_duration`) | edge `manage-user-auth` (`ban`: `876600h`, `unban`: `none`); `UserManagementDatasource.toggleActive` (3 invocações) | **Sim** (`app_auth.users.banned_until`), com efeito **imediato** (GoTrue deixa o access token valer até 1 h — checklist do skill Supabase) |
| `set_password` administrativo | edge `manage-user-auth` -> `auth.admin.updateUserById({password})`; `_PasswordDialog` | **Sim**, via módulo interno (sem endpoint público `/admin`) |
| `raw_user_meta_data` -> trigger `handle_new_auth_user` (cria `Users_Client`; whitelist `locataire`/`proprietaire`, proprietaire nasce `active=false`; migrations `20261109234934`, `20261110060000`, `20260816002856`) | 9 migrations referem `raw_user_meta_data` (24 linhas) | **Sim**: trigger mantido, mas lendo uma coluna **somente escrita pelo serviço** (§ 3.3) |
| `auth.admin.deleteUser` (cascata `Users_Client` etc.) | `delete-account`, `invite-locataire` (modo delete de convite) | **Sim** (`DELETE` + revogação de sessões) |
| `auth.admin.getUserById` (e-mail do destinatário) | `notify-edl:295`, `send-quittance:228`, `invite-locataire` (3x) | **Sim** (SQL direto no módulo) |
| `auth.getUser(jwt)` (validação do chamador) | 8 funções (`log-connection`, `notify-edl`, `notify-activation`, `delete-account`, `manage-user-auth`, `notify-rendezvous`, `invite-locataire`, `record-signature-audit`, `send-quittance`) | **Sim** — vira verificação local do JWT + sessão (sem salto HTTP) |
| Claims do JWT nas RLS | `auth.uid()`: 336 linhas em 73 de 150 migrations; **`auth.jwt()`=0, `auth.role()`=0, `request.jwt.*`=0** nas migrations | Só `sub` e `role` (+ `session_id` novo) |
| Guardas que tratam `auth.uid() IS NULL` como « confiável » (service role/GoTrue/cron) | 16 linhas em 8 migrations (`guard_roles_privilegies`, `guard_users_client_columns`, `guard_etat_de_lieux_locataire_update`, `guard_demandes_contact`…) | **Atenção**: a role de BD do serviço herdaria esse bypass (§ 3.8) |
| Rate limits (`config.toml [auth.rate_limit]`) | `sign_in_sign_ups=30`/5 min/IP, `token_refresh=150`/5 min/IP, `token_verifications=30`/5 min/IP, `email_sent=2`/h (local) | **Sim** (§ 3.8) |
| E-mails de auth (`[auth.email.template.recovery]`, FR; `backend/supabase/templates/recovery.html`) | `site_url`, `additional_redirect_urls` (4 URLs, inclui `?recovery=1`), `otp_expiry=86400`; no cloud/Coolify: « URL Configuration » | **Sim** (nodemailer; Mailpit em dev) |
| `enable_confirmations=false` (local) | `ConfirmationLocatairePage` espera `signedIn` | **Decisão** (§ 9): em prod/Coolify/cloud o valor é **não vérifié** |
| Sessão expirada | `actionForSignedOut`, `SessionGuard` (inatividade), `kSessionExpiredMessage` | Lógica do app, inalterada em B-compat |
| MFA, OAuth, SSO, anônimo, SMS, web3, passkey | **Nenhum uso** (`enable_anonymous_sign_ins=false`; dump: 9 identities, todas `provider=email`, `is_sso_user=false`, `is_anonymous=false`) | **Não reimplementar** |

### 1.2 Edge functions (Deno, 2 697 linhas, 10 funções) — chamadas a `auth.*`

`invite-locataire` (813 l.: `createUser`, `generateLink`, `updateUserById`, `getUserById`, `deleteUser`, `getUser`), `manage-user-auth` (135: `updateUserById` x2, `getUser`), `delete-account` (59: `getUser`, `deleteUser`), `notify-edl` (478: `getUser`, `getUserById`), `send-quittance` (337: idem), `record-signature-audit` (169), `log-connection` (111), `notify-rendezvous` (202), `notify-activation` (169), `notify-proprietaire` (224; sem `auth.*`, lê `Users_Client`). Todas importam `npm:@supabase/supabase-js@2.118.0` (10) e 6 usam `npm:nodemailer@10.2.1`. Total de chamadas a substituir: **11 sítios `auth.admin.*`** (invite-locataire 6, manage-user-auth 2, delete-account 1, notify-edl 1, send-quittance 1) + **9 `getUser`** = ~20. O resto (`.from`, `.rpc`) funciona contra PostgREST puro.

### 1.3 Storage, Realtime, outros (medido)

- **Storage:** 12 usos de `.storage` em 3 arquivos (`StorageService`: upload, URL pública, URL assinada, download, remove). 6 migrations tocam `storage.objects`/`storage.buckets` (32 linhas; 27 usam `storage.foldername`); **11 políticas em `storage.objects`** no dump. Buckets: `photos` (público, 20 MB), `documents` (privado: assinaturas, EDL, `coffre/<uid>/…`).
- **Realtime:** 1 sítio (`RealtimeService`, `_client.channel(...).onPostgresChanges`) para 3 tabelas (`Notifications`, `Demandes_Contact`, `Messages`); o `payload` **não é usado** — o evento só invalida cache. Publicação `supabase_realtime` (6 migrations).
- **Functions invoke:** 18 chamadas em 7 arquivos.
- **Outros pré-requisitos de plataforma nas migrations:** `CREATE EXTENSION pg_cron` + `cron.schedule` (3 migrations), `hypopg`/`index_advisor` (já protegidos por `pg_available_extensions`), `alter publication supabase_realtime`, roles `anon`/`authenticated`/`service_role` (`TO authenticated`: 256, `TO anon`: 8, `TO service_role`: 5), schema `extensions`.
- **Dados de usuários no dump (medido):** `auth.users` = **9 linhas**, 34 colunas; `encrypted_password` = **60 caracteres, prefixo `$2a$10$` em 9/9** (bcrypt do GoTrue); 9 `identities`; 13 `sessions`; `banned_until` nulo em 9; `email_confirmed_at` em 9; `needs_completion=true` em 3; `recovery_token` não vazio em 1 (convite pendente).

---

## 2. Arquiteturas comparadas

> **Nota E1:** onde esta seção usa PostgREST = 12 MiB, o sandbox mediu **~65 MiB** (§ 14); some ~50 MiB às duas colunas.

Todos os valores de RAM são os **medidos em 29/11** (db 80, auth 20, rest 12, realtime 270, edge-runtime 200, storage 150, kong 100) salvo marcação « estimado ». Linha de base: stack light atual **≈ 850 MiB**.

| | **A. Híbrida mínima** | **B. Postgres + API própria (decidida)** |
|---|---|---|
| Componentes | Postgres + PostgREST + GoTrue + Mailpit + um proxy fino (nginx, para `/rest/v1` e `/auth/v1` — sem kong) | Postgres + PostgREST + proxy + **api** (Deno: auth + 10 funções [+ arquivos + realtime]) + Mailpit |
| RAM A/B **mínima** (sem storage/realtime/edge) | db 80 + auth 20 + rest 12 + proxy ~8 (estimado) ≈ **120 MiB** (+ Mailpit não medido) | db 80 + rest 12 + proxy ~8 + api 60–110 (estimado) ≈ **160–210 MiB** |
| RAM **com paridade funcional** (fotos, convites/e-mails, chat ao vivo) | A + storage 150 + edge 200 + realtime 270 ≈ **740 MiB** | B-núcleo (Storage e Realtime Supabase mantidos): ≈ **610** · **B-completo** (arquivos+WS no `api`): ≈ **170–230 MiB** (estimado) |
| Esforço | **~6–8 d**: compose novo, replay de migrations, config GoTrue, Mailpit; edge/storage/realtime « à la carte » | **~32–41 d** (§ 7) |
| Modelo `auth.uid()` + RLS | Intacto (GoTrue emite o JWT) | Intacto via shim (§ 3.2) |
| Risco de segurança | **Baixo**: GoTrue é código auditado e mantido; mesmos riscos de hoje | **Médio-alto até a Fase 3 passar**: login/sessões/tokens/rate-limit passam a ser **nosso código** (superfície nova); em compensação ganha revogação imediata e OTT sem GET consumível |
| Independência do fornecedor | Não (GoTrue/Supabase images) | **Sim** (PostgREST é só uma ferramenta de API sobre Postgres) |
| Retorno atrás | Trivial (`supabase start`) | Por etapa, § 7 |

Leitura honesta: comparando só « auth » (20 MiB vs 60–110 MiB estimados), **B custa mais RAM que A**. O ganho de B é **estrutural**: absorve edge-runtime, storage, realtime e kong num só processo, em vez de ter de desligá-los (A mínima não executa `invite-locataire`, e-mails nem fotos). O Docker Desktop (≈ 4,3 GB) continua sendo o maior ganho, independente de A ou B (`DOCKER_NATIF.md`).

**Opção Go (RAM mínima):** um binário Go ficaria em ~20–35 MiB, mas exige **reescrever 2 697 linhas de TypeScript** (+10–15 d). Não recomendada salvo se RAM for o critério decisivo (decisão § 9).

---

## 3. Desenho da Arquitetura B

### 3.1 Camadas

```
Flutter (supabase_flutter, inalterado nas leituras)
   |  https://<host>/rest/v1  /auth/v1  /functions/v1  /storage/v1  /realtime/v1
   v
proxy (nginx ~8 MiB, estimado): CORS único, limit_req por IP, TLS, X-Accel para arquivos
   |-- /rest/v1      -> PostgREST   (12 MiB, medido)   -- JWT HS256 + db-pre-request
   |-- /auth/v1, /functions/v1, /storage/v1*, /realtime/v1* -> api (Deno)
   v
PostgreSQL 17 (80 MiB, medido)  schemas: public, auth (shim), app_auth (privado), storage*, app_rt*
```
`*` só no B-completo. Mesmos caminhos e cabeçalhos (`apikey`, `Authorization: Bearer`) que o Supabase usa -> o cliente muda por **configuração** (`DB_TARGET=pg`), não por código, nas leituras.

### 3.2 Compatibilidade de `auth.uid()` (a peça que evita reescrever as políticas)

Schema `auth` mínimo, **corpos idênticos aos do dump** (linhas do `CREATE FUNCTION auth.uid()/jwt()/role()` em `db-20261129-2046.dump`):

```sql
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid $$;
-- auth.role() e auth.jwt(): idem, lendo 'role' / o JSON inteiro.
```
PostgREST define `request.jwt.claims` em cada transação e faz `SET LOCAL ROLE <claim role>`. Fora do PostgREST (serviço `api`, testes) usa-se o mesmo contrato: `set_config('request.jwt.claims', ..., true)` + `set local role authenticated`. **Consequência verificada no repo:** os testes de `backend/supabase/tests/*.sql` já seguem exatamente este contrato (`bailleur_payment_methods.sql:59-60`), logo rodam **sem alteração** na Fase 2 (15 `.sql` + 2 scripts `curl`).

### 3.3 `auth.users`, o acoplamento real (22 FKs, 1 trigger, 2 funções)

Opções (**você escolhe o nome**, § 9):
- **(i) Recomendada — tabela criada como `auth.users` no bootstrap e movida no fim.** O bootstrap cria um `auth.users` mínimo com **as colunas que as funções citam** (`id uuid pk, email text, raw_user_meta_data jsonb`) — necessário porque `list_invited_locataires` e `search_locataires` são `LANGUAGE sql` (corpo analisado no `CREATE` com `check_function_bodies=on`; verificado no dump) e falhariam contra um stub de 2 colunas. Mantém-se o **nome** `raw_user_meta_data` (passa a ser a coluna `signup_meta`: escrita 1x pelo serviço) para que `handle_new_auth_user` (plpgsql, lê `new.raw_user_meta_data`) fique **inalterada**; as 150 migrations rodam **sem edição**; no fim: `ALTER TABLE auth.users SET SCHEMA app_auth;` (**FKs e triggers seguem a tabela** — referenciam o OID) e `ADD COLUMN` das colunas reais. Resta redefinir, numa migration de B, as **2 funções** que citam `auth.users` no texto no estado final do dump (`list_invited_locataires` linha 1804, `search_locataires` linha 2616 de `schema-public-*.sql`; a migration `parity_with_prod` só redefine a primeira) trocando `raw_user_meta_data->>'needs_completion'` por `app_auth.users.needs_completion`. Custo: ~0,5 d. (Mecanismo de `SET SCHEMA` e a persistência das FKs: conhecimento do PostgreSQL, **não vérifié** aqui — primeiro teste da Fase 2.)
- (ii) Manter o nome `auth.users` com colunas próprias (nada a mover; mas mistura tabela privada num schema chamado `auth` e confunde quem ler o repo).
- (iii) `app_auth.users` desde o início + reescrita `sed` das migrations em cópia temporária (26 arquivos, 35 linhas) — funciona, mas cria divergência entre o que roda e o que está versionado.

### 3.4 Schema `app_auth` (privado: **nenhum** privilégio para `anon`, `authenticated`, `service_role`)

```sql
create schema app_auth;                 -- dono: role app_auth_svc (NOLOGIN-owner) ; serviço usa role app_api (LOGIN)
-- users: mesmos UUIDs que auth.users atual -> FKs e Users_Client intactos
users(
  id uuid pk default gen_random_uuid(),
  email text not null,                   -- unique em lower(email) (reaproveita a regra já existente em Users_Client)
  password_hash text,                    -- PHC argon2id OU bcrypt legado ($2a$10$)
  password_changed_at timestamptz,
  email_confirmed_at timestamptz,
  needs_completion boolean not null default false,   -- SÓ o servidor escreve
  banned_until timestamptz,
  deleted_at timestamptz,
  failed_attempts int not null default 0, locked_until timestamptz,
  raw_user_meta_data jsonb not null default '{}',    -- (= signup_meta) escrito 1x pelo serviço; lido pelo trigger handle_new_auth_user
  display_meta jsonb not null default '{}',          -- só exibição: full_name, invited_by_name, invited_by_role
  last_sign_in_at timestamptz, created_at timestamptz default now(), updated_at timestamptz)
sessions(id uuid pk, user_id fk cascade, created_at, refreshed_at, not_after, revoked_at, user_agent, ip inet)
refresh_tokens(id bigserial pk, session_id fk cascade, token_hash bytea unique,   -- SHA-256 de 32 bytes aleatórios
               parent_id, created_at, used_at, revoked_at)
one_time_tokens(id uuid pk, user_id fk cascade, kind text check (kind in ('invite','recovery','confirmation')),
                token_hash bytea unique, created_at, expires_at, consumed_at, superseded_at,
                created_by uuid, redirect_to text,
                -- 1 ativo por (user, kind): reproduz « Renvoyer invalida o link antigo »
                exclude/unique parcial on (user_id, kind) where consumed_at is null and superseded_at is null)
audit_log(id bigserial, at, event, user_id, actor_id, ip inet, ua text, details jsonb)  -- nunca segredo/hash; purga 90 d
```
Regras (skill `supabase-postgres-best-practices`: `security-rls-basics`, `schema-*`, `data-*`): RLS **ligada** em todas e **nenhuma política** (defesa em profundidade; só o dono acessa) + `REVOKE ALL ... FROM PUBLIC`; `SECURITY DEFINER` apenas com `set search_path = ''`, `EXECUTE` revogado de `PUBLIC` e concedido só a `app_api`; índices nas FKs (`sessions.user_id`, `refresh_tokens.session_id`, `one_time_tokens.user_id`) e em `lower(email)`; `timestamptz` em tudo; consumo de OTT em **uma única instrução atômica**:
```sql
update app_auth.one_time_tokens set consumed_at = now()
 where token_hash = $1 and kind = $2 and consumed_at is null and superseded_at is null and expires_at > now()
 returning user_id;   -- 0 linhas => recusado (reuso, expirado, substituído, outro tipo)
```

`identities` **não é recriada** (só `provider=email`; § 1.3). Se um dia houver OAuth, cria-se então.

### 3.5 Hash de senha — **uma** recomendação: **argon2id, calculado no serviço**

| Critério | argon2id no serviço (recomendado) | bcrypt via `pgcrypto crypt()` |
|---|---|---|
| Padrão atual (OWASP Password Storage) | Primeira escolha | Aceitável (legado), custo >= 10 |
| Onde a senha em claro trafega | **Nunca chega ao Postgres** (só o hash) | `crypt('<senha>', ...)` coloca a senha na instrução SQL: aparece em `log_min_duration_statement`, `log_min_error_statement`, `auto_explain`, mensagens de erro |
| Dependência no Postgres | Nenhuma (pgcrypto **não tem** argon2; extensões argon2 não estão no `postgres:17` oficial) | `pgcrypto` (contrib, presente) |
| Hashes atuais (9/9 `$2a$10$`, 60 car.) | Verificados com bcrypt no serviço, **rehash para argon2id no 1º login** | Verificados direto por `crypt()` |
| Limite de 72 bytes | Não | Sim (truncamento silencioso) |
| Reversibilidade para GoTrue | Só se o GoTrue aceitar PHC argon2id — **não vérifié** (por isso, ver abaixo) | Total |

**Parâmetros:** `argon2id`, `m = 19456 KiB (19 MiB)`, `t = 2`, `p = 1` (mínimo OWASP; alvo 30–80 ms por hash no hardware local — medir na E3), formato PHC (`$argon2id$v=19$m=19456,t=2,p=1$...`), sal de 16 bytes, **semáforo de 2 hashes simultâneos** (teto de RAM transitório ≈ 40 MiB; excedente enfileira/429). Lib: `npm:@node-rs/argon2` (N-API pré-compilada) ou `hash-wasm` (WASM) sob Deno — **não vérifié**, escolher na E3 por teste. Pepper (HMAC com segredo de `.env`): **não recomendado agora** (complica rotação; ganho só se o dump vazar sem o `.env`) — fica como decisão opcional.
**Rehash adiado (janela de soak):** durante as primeiras ~2 semanas após o corte, **não** reescrever hashes bcrypt -> a volta ao Supabase continua possível sem reset de senhas. Depois liga-se o rehash no login.
**Alternativa válida mais simples:** bcrypt custo 12 **também no serviço** (lib bcrypt), mantendo reversibilidade total; perde-se a resistência a GPU do argon2id. Escolha final em § 9 (default: argon2id).

### 3.6 JWT e PostgREST

- **Emissão no serviço** (lib `jose`), **não** em SQL: `pgjwt` não vem no `postgres:17` oficial e colocaria o segredo dentro do banco/logs.
- **HS256** com segredo >= 64 bytes em `.env` (`AUTH_JWT_SECRET`), compartilhado com PostgREST (`PGRST_JWT_SECRET`) e, se mantidos, com `storage`/`realtime` Supabase (que só validam o JWT). Claims: `sub`, `role=authenticated`, `session_id`, `aud`, `iat`, `exp`, `email` — **nunca `user_metadata`/papel de negócio** (regra do skill: metadata é editável). Expiração **900 s** (hoje 3600); *refresh* opaco de 32 bytes, hash SHA-256 no banco, **rotação a cada uso**, janela de reuso de 10 s (= `refresh_token_reuse_interval` atual), **reuso fora da janela revoga a sessão inteira**. Vida absoluta da sessão: 30 d (decisão). ES256/JWKS fica para depois (exige PostgREST >= 12; versão **não vérifié**).
- **`anon`:** chave JWT longa (`role=anon`) gerada uma vez por script e colocada em `.env`/asset (pública por natureza), usada em `Supabase.initialize(publishableKey: ...)`.
- **Revogação imediata (`db-pre-request`):** `PGRST_DB_PRE_REQUEST=app_auth_hooks.pre_request`. **Exceção explícita às regras de privilégio de `app_auth`:** o PostgREST executa o hook **depois** de ter trocado para `anon`/`authenticated`, logo essas duas roles precisam de `EXECUTE` nele; por isso vive num schema próprio (`app_auth_hooks`), é `SECURITY DEFINER` com `search_path=''`, só devolve `void`/erro `PT401` e **não revela nada** sobre sessões que não são a do próprio token. A função lê `request.jwt.claims`; se `role='authenticated'`, valida `session_id` (existe, `revoked_at is null`, `not_after > now()`) e o usuário (`banned_until`, `deleted_at`); falha -> `raise exception using errcode = 'PT401'` (PostgREST converte em HTTP 401). Custo: 1–2 buscas por PK por requisição (estimado < 0,2 ms). Efeito: **ban, logout global e `delete-account` valem na hora no PostgREST e no `api`**, não em até 1 h. **Ressalva:** os contêineres Supabase `storage`/`realtime`, se mantidos em B-núcleo, validam o JWT sozinhos e **não** executam o `pre_request` -> um token revogado continua válido ali até expirar (<= 900 s).
- **Roles de BD:** `authenticator` (login do PostgREST, sem herança), `anon`, `authenticated`, `service_role` (BYPASSRLS; **só** usada pelo `api` para as funções de e-mail/limpeza), `app_api` (login do serviço; sem BYPASSRLS; `EXECUTE` apenas nas funções de `app_auth`). **Nunca** o dono do schema. O `service_role` JWT **não existe como chave estática**: o `api` emite um JWT de 60 s em memória quando precisa falar com PostgREST (some o segredo « service_role key » dos `.env`).

### 3.7 Serviço `api` (Deno 2) — endpoints

Runtime: **Deno** (recomendado) — as 10 funções já são Deno/TS (`Deno.serve`, `npm:nodemailer`), reaproveita-se ~2 700 linhas; troca-se `supabase-js` por `@supabase/postgrest-js` (sem os clientes gotrue/realtime embutidos: menos memória por requisição). Node 20 funcionaria igual; Go: § 2.

| Endpoint | Método | Papel | Notas de segurança |
|---|---|---|---|
| `/auth/v1/signup` | POST | cadastro público | **lista branca**: `email`, `password`, `full_name`, `phone`, `date_of_birth`, `age`, `type_code ∈ {locataire, proprietaire}`; qualquer outro `type_code` -> `locataire`; proprietaire nasce `active=false`; validação de senha (>= 8, `PasswordRules`); duplicado: erro idêntico ao atual (`user_already_exists`) |
| `/auth/v1/token?grant_type=password` | POST | login | resposta **genérica** (`invalid_credentials`) para e-mail inexistente/senha errada; **hash fictício** para igualar o tempo; `failed_attempts`/`locked_until` por conta (5 falhas -> 15 min); recusa banido/deletado; 30/5 min/IP |
| `/auth/v1/token?grant_type=refresh_token` | POST | refresh | rotação + detecção de reuso (§ 3.6); 150/5 min/IP |
| `/auth/v1/logout?scope=global\|local\|others` | POST | logout | revoga sessão(ões) e refresh tokens |
| `/auth/v1/user` | GET / PUT | « me » / atualizar | PUT só aceita `data` com chaves de **exibição** (`full_name`…); **ignora** `needs_completion`, `type_code`, qualquer papel; `password` exige sessão *fresca* ou `current_password` |
| `/auth/v1/recover` | POST | « Mot de passe oublié » | **sempre 200 neutro**; envia e-mail só se a conta existe; 1/60 s por e-mail, 3/h por e-mail, 10/h por IP; OTT `recovery`, TTL = `otp_expiry` |
| `/auth/v1/redeem` | POST (**novo**) | consome OTT (`invite`/`recovery`/`confirmation`) | **POST**, não GET: o link do e-mail abre `APP_URL/?ott=...&k=...` (SPA), o app mostra « Continuer » e só então faz o POST -> **antivírus/prefetch que fazem GET não queimam o token** e some o problema PKCE « outro navegador » (documentado em CLAUDE.md). Resposta: sessão + `kind` + `needs_completion` |
| `/auth/v1/password/change` | POST (**novo**) | trocar senha | exige `current_password` (ou sessão de `invite`/`recovery` recém-resgatada); revoga as **outras** sessões; zera `needs_completion` **somente** quando a sessão veio de OTT `invite` |
| `/functions/v1/<nome>` | POST | as 10 funções atuais | mesmo mapa `verify_jwt` (hoje no dict `VERIFY_JWT` de `scripts/deploy_functions_coolify.py`); chamador validado por JWT local + sessão |
| `/auth/v1/health` | GET | sonda | sem dados |

Funções administrativas (criar convite, `ban`, `set_password`, `deleteUser`) **não viram endpoints públicos**: continuam sendo as funções `invite-locataire`, `manage-user-auth`, `delete-account`, que chamam o módulo interno `auth` (mesmo processo). **CORS:** única lista de origens permitidas (as de `additional_redirect_urls` + domínio de produção) no proxy; `Allow-Credentials` falso. **Bearer, não cookies:** o web é servido de outra origem (GitHub Pages), cookies exigiriam `SameSite=None` + proteção CSRF e o PostgREST ainda precisaria de `Authorization`; o refresh token fica onde o `supabase_flutter` já o guarda.

### 3.8 Requisitos de segurança específicos de B (resultam do histórico do repo)

1. **Escalada de papel (auditoria 11/2026):** o tipo vem **só** de `raw_user_meta_data` (= `signup_meta`) escrito pelo serviço após a lista branca; o trigger mantém a lista branca como defesa em profundidade; `UPDATE` de `type_user_id` pelo próprio usuário continua barrado por `guard_users_client_columns`.
2. **`auth.uid() IS NULL` = confiável (16 linhas / 8 migrations):** a role `app_api` e o `service_role` ficam isolados em um único processo; o `signup` do serviço **escreve `Users_Client` com valores próprios, nunca copiados do corpo**; um teste varre as 8 guardas.
3. **`needs_completion`** deixa de ser um flag que o cliente zera.
4. **Revogação** (§ 3.6) cobre o item « deletar usuário não invalida o access token » do checklist do skill.
5. **Arquivos:** servir upload de usuário pela origem da API exige `nosniff`, `Content-Disposition`, lista de MIME por bucket **e sniff no servidor** (hoje só o cliente faz `DocumentRules.sniffMime`).
6. **Segredos:** todos em `.env` (ignorado); nada de chaves no repositório; **(superado: `.env.example` foi atualizado na E0 da Fase 2 — § 14.)** Chaves previstas (sem valores): `AUTH_JWT_SECRET`, `AUTH_JWT_EXPIRY`, `AUTH_REFRESH_TTL_DAYS`, `AUTH_ANON_KEY`, `AUTH_DB_URL`, `PGRST_DB_URI`, `PGRST_JWT_SECRET`, `AUTHENTICATOR_PASSWORD`, `POSTGRES_PASSWORD`, `SMTP_HOST/PORT/USER/PASS/FROM`, `APP_URL`, `ALLOWED_ORIGINS`, `ACTIVATION_LINK_TTL_SECONDS`, `DEV_TEST_EMAIL`, `STORAGE_SIGNING_KEY`, `FILES_ROOT`, e as públicas do cliente `SUPA_URL_PG` / `SUP_ANNON_KEY_PG`.

### 3.9 Cliente Flutter — quanto muda

Fato verificado no cache de pub: `supabase_flutter 2.18.3` / `supabase 2.16.5` expõem **`accessToken: Future<String?> Function()`** (autenticação de terceiros); nesse modo `client.auth` **lança** (`supabase_client.dart:200-205`) e a sessão não é gerida. Daí duas rotas:

| | **B-compat (recomendada)** | B-total (cliente de auth próprio + `accessToken`) |
|---|---|---|
| Servidor | fala o subconjunto GoTrue (`/token`, `/signup`, `/logout`, `/user`, `/recover`) com o **mesmo JSON** (`access_token`, `expires_in`, `refresh_token`, `token_type`, `user{id, email, app_metadata, user_metadata, aud, created_at}`) e os **códigos de erro** que o app mapeia (`invalid_credentials`, `same_password`, `weak_password`, `session_not_found`, `over_request_rate_limit`) | endpoints livres |
| Dart | **~6 arquivos, ~250–350 linhas**: `my_app.dart` (recovery/convite via `?ott` + `/redeem` + `setSession`), `password_service.dart`, `completer_inscription_page.dart`, `reset_password_page.dart`, `env_config.dart` (+ `DbTarget.pg`), 1 página « Continuer ». Testes: ~5 arquivos (`password_*`, `session_expiry`, `auth_error`, `user_message`) | **17 arquivos** com `.auth.` (33 linhas), **115 referências a `currentUser`** (≈ 25 diretas em datasources), tipos GoTrue (`User`, `Session`, `AuthState`, `AuthChangeEvent`, `userMetadata`, `fromBroadcast`) vazam em **12 arquivos de `frontend/lib/`** + 5 de `frontend/test/`; precisa reescrever persistência de sessão, auto-refresh, **sincronização entre abas** (bug S2-21) e o stream de eventos |
| Esforço / risco | 3–4 d / baixo-médio | 8–10 d / médio-alto |
| Detalhe | `gotrue-dart` continua cuidando de sessão, refresh e BroadcastChannel. Depende de o JSON ficar fiel (testes de contrato com o próprio `gotrue-dart` na E5) | Um *shim* `AppUser{id,email,metadata}` reduziria os 115 sítios, mas é trabalho extra |

PostgREST (396 `.from`, 21 `.rpc`, embeds `rel:Tabela!fk(campos)`, filtros, `Prefer`): **manter**. Substituí-lo significaria reescrever 64 arquivos de datasources/telas num outro dialeto e reimplementar embeds/paginação/RLS-por-requisição; +12 MiB não justificam. Número: PostgREST **12 MiB** (medido) vs. uma API própria > 30 d.

---

## 4. Storage, Realtime, e-mail, funções — o que substitui cada um

As bricas são **separáveis**: `storage` e `realtime` do Supabase validam o JWT HS256 com o segredo compartilhado, portanto **podem ficar** em B-núcleo e ser trocadas depois (decisão por brica, § 9) — **mas não é « zero esforço »** em Postgres vanilla: o `realtime` (`postgres_changes`) exige `wal_level=logical` (padrão é `replica`) + schema `_realtime`/roles `supabase_realtime_admin`; o `storage` espera `supabase_storage_admin` e suas próprias migrações no schema `storage` (conflito com o shim do § 6.4). Tudo isso **não vérifié**.

| Brica | Manter (Supabase) | Substituir | RAM | Efeito sobre a segurança |
|---|---|---|---|---|
| **Auth** | — | `api` (§ 3) | -20 / +60–110 | ver § 3.8 |
| **Edge functions** | edge-runtime 200 MiB | rotas no `api` (mesmas URLs; `postgrest-js`) | -200 | `getUser` vira verificação local + `pre_request`; `service_role` estático some |
| **Storage** | storage-api ≈ 150 MiB (políticas atuais valem sem mexer) | **Arquivos no `api`** (4–5 d): mantém as tabelas `storage.buckets`/`storage.objects`, `storage.foldername/filename/extension` (copiar do dump) e o `api` executa `INSERT/SELECT/UPDATE/DELETE` em `storage.objects` **sob `request.jwt.claims` + `set local role authenticated`** -> **as 11 políticas existentes (cofre, EDL, assinaturas, candidatura) continuam sendo a autorização**, sem reescrever; os bytes ficam em disco por **`objects.id`** (nunca pelo caminho do cliente -> sem *path traversal*), gravação atômica (tmp + rename), bucket `file_size_limit`/`allowed_mime_types` aplicados + sniff; URL assinada = JWT próprio (`STORAGE_SIGNING_KEY`, domínio separado do login) com `bucket+path+exp`; resposta `Cache-Control: private, no-store` para `coffre/` e `signatures/` (preserva « assinaturas nunca em cache »), `max-age=31536000` para `photos`; entrega por `X-Accel-Redirect` do nginx (o `api` não faz *stream* de bytes) | -150 / +5–15 | Preserva RLS de storage. Upsert exige INSERT+SELECT+UPDATE (regra do skill). Miniaturas (`/render/image`) desligadas (`IMAGE_TRANSFORM_PG=false`; o app já cai no original). **Backup passa a incluir `FILES_ROOT`** além do `pg_dump` |
| **Realtime** | realtime ≈ 270 MiB | **LISTEN/NOTIFY + WebSocket no `api`** (2–3 d): trigger `AFTER INSERT/UPDATE/DELETE` nas 3 tabelas emite `pg_notify('rt', {t, op, aud:[uuid…]})` **sem dados de linha** (`Notifications`: `recipient_id`; `Messages`: `sender_id`,`recipient_id`; `Demandes_Contact`: `locataire_id` + `Immeubles.owner_id` por PK); `api` mantém **1** conexão `LISTEN` e entrega só aos sockets cujo `sub` está em `aud`; autenticação por 1ª mensagem (token fora da URL/logs), fecha no `exp`, reenvia `resync` ao reconectar. Dart: só `realtime_service.dart` (+ teste) troca `onPostgresChanges` por `web_socket_channel` (~120 linhas) | -270 / +5–10 | O payload não carrega dados -> um erro de roteamento vaza no máximo « algo mudou na tabela X »; o cliente relê via PostgREST **sob RLS** (modelo atual, onde o payload já era ignorado). Limite NOTIFY 8 000 B respeitado |
| **E-mail (SMTP)** | — | `nodemailer` no `api` (módulo único; hoje `sendEmail` está **copiado** em 6 funções); Mailpit em dev | +0 / Mailpit não medido | Templates FR de recovery/convite; `esc()` mantido em todo campo dinâmico; nunca logar link |
| **kong** | 100 MiB | nginx ~8 MiB (estimado) | -92 | CORS e rate-limit num ponto só |
| **pg_cron** (3 migrations; `process_echeances_relances`, limpeza de convites) | requer imagem com `pg_cron` em `shared_preload_libraries` (**não** presente em `postgres:17` oficial; o `supabase/postgres` tem — **não vérifié**) | agendador no `api` chamando as mesmas RPCs com a role `service_role` (0,5 d; sem extensão) | +0 | `EXECUTE` das RPCs continua só `service_role`; lock advisory já existe |

---

## 5. Migração dos dados de usuários

**Compatibilidade do hash (medido no dump):** 9/9 `encrypted_password` = 60 caracteres, prefixo `$2a$10$`. O GoTrue usa `golang.org/x/crypto/bcrypt` (`$2a$`), formato que o bcrypt do serviço **e** o `crypt()` do pgcrypto leem. **Logo: nenhuma troca de senha forçada.** A verificação efetiva (`crypt('<senha QA>', hash) = hash` e login real no serviço) é **não vérifié**: fica como critério da E1/E5 (as senhas QA vêm de `.env`, não do repositório).

Transformação `auth.users` -> `app_auth.users` (Fase 4; **mesmos UUIDs**, portanto `Users_Client` e as 22 FKs ficam intactos):

| `auth.users` | `app_auth.users` | Nota |
|---|---|---|
| `id` | `id` | igual |
| `lower(email)` | `email` | |
| `encrypted_password` | `password_hash` | bcrypt copiado como está |
| `email_confirmed_at`, `last_sign_in_at`, `created_at` | idem | |
| `banned_until` | `banned_until` | hoje 0 usuários banidos |
| `(raw_user_meta_data->>'needs_completion')::bool` | `needs_completion` | 3 contas |
| `raw_user_meta_data` filtrado (`full_name`, `invited_by_name`, `invited_by_role`) | `display_meta` | **descartar** `type_code`, `email_verified`, `sub`, `phone`, `date_of_birth` (já em `Users_Client`) |
| `identities` (9), `sessions` (13), `refresh_tokens`, `flow_state` | **não migrar** | todos relogam; 1 convite pendente (`recovery_token` não vazio) e as 3 contas `needs_completion`: **reenviar** o convite após o corte |

Importação com `session_replication_role = replica` (para o trigger `on_auth_user_created`/guardas não dispararem), seguida de verificação: contagens 9 = 9; `Users_Client.id` sem órfãos em `app_auth.users`; prefixos de hash; login das contas QA. **Ferramentas:** o dump é **PostgreSQL 17.11 / arquivo 1.16**; o `postgres:16` local (podman) **não** consegue lê-lo — a Fase 2 precisa de `postgres:17` (e Docker nativo ainda está **inativo**; podman não conta como autorização para subir contêineres nesta fase). Restaurar sempre numa base **à parte** (`habitafrance_old`), nunca por cima.

---

## 6. Bloqueios previsíveis da Fase 2 (Postgres « vanilla »)

Levantados por `grep` nas 150 migrations (medido):

1. Roles `anon`, `authenticated`, `service_role`, `authenticator` e `GRANT ... TO` (256/8/5 ocorrências) -> bootstrap SQL.
2. `pg_cron`: `CREATE EXTENSION pg_cron` **sem proteção** (`20260507003744`) + `cron.schedule` (`20261116070000`, que já se protege por `pg_extension`). Solução: imagem com a extensão **ou** shim `cron` (schema + funções no-op) e agendador no `api`.
3. `alter publication supabase_realtime ...` (6 migrations): criar a publicação vazia no bootstrap (ou no-op).
4. `storage.*`: criar `storage.buckets/objects` + 3 funções (DDL no dump) **antes** das migrations de storage.
5. Schema `extensions` (referenciado por `hypopg`/`index_advisor`, **já** guardados por `pg_available_extensions`) -> criar o schema vazio.
6. `auth.users` (§ 3.3) e `auth.uid()` (§ 3.2).
7. Se `storage`/`realtime` Supabase forem mantidos: `wal_level=logical`, roles `supabase_storage_admin`/`supabase_realtime_admin`, schema `_realtime` e migrações próprias do storage — **não vérifié** (por isso E8/E9 são a rota mais previsível).
8. Replay com `check_function_bodies` padrão exige o stub de `auth.users` com `raw_user_meta_data` (§ 3.3); alternativa: `check_function_bodies=off` só no replay.
9. Versão do cliente `pg_restore`/`postgres`: 17 (§ 5). A imagem `supabase/postgres` seria uma alternativa « Postgres com extensões prontas » (pg_cron, etc.), **não vérifié**.

---

## 7. Plano em etapas (critérios verificáveis + retorno atrás)

Esforço = dias de trabalho (estimativa baseada nas linhas de código existentes; não medida). **Regra de ouro:** cada etapa vive em ambiente **separado** (`infra/docker-compose.pg.yml`, projeto `habita_pg`, portas e volume distintos); a base Supabase de trabalho **não é tocada** até a E9, e **nenhum volume é apagado sem acordo explícito**.

| # | Etapa (Fase do plano) | Critério de aceitação (verificável) | Retorno atrás | Dias |
|---|---|---|---|---|
| E0 | Decisões de § 9 + `.env` do ambiente B (sem valores no repo) | decisões registradas no LOG | n/a | 0,5 |
| E1 | **Sandbox** Postgres 17 + PostgREST + nginx; bootstrap (roles, `auth` shim, `storage`, publicação, `pg_cron`); replay das 150 migrations **em lotes** (Fase 2) | após **cada lote**: contagem de tabelas (**54**), `relrowsecurity` **54/54**, os **15 testes SQL de `backend/supabase/tests/`** verdes; `ALTER ... SET SCHEMA` confirma FKs | `podman/docker compose -p habita_pg down` (volume **só** removido com seu OK) | 3 |
| E2 | Schema `app_auth`, funções, `pre_request`, roles de privilégio mínimo + **testes SQL adversos** (Fase 3a) | T1–T9, T15 (§ 8) verdes; `has_schema_privilege('anon'|'authenticated'|'service_role','app_auth','usage')` = false | descartar o schema no sandbox | 4 |
| E3 | Serviço `api`: `/signup /token /logout /user /recover /redeem /password/change`, argon2id, JWT, rate-limit, e-mails (Mailpit) (Fase 3b) | T10–T14, T18, T19 verdes; **tempo de hash** medido; RAM do `api` medida em repouso e sob 20 logins/s | parar o serviço | 6–8 |
| E4 | Migrar as **10 edge functions** para o `api` (troca de ~20 chamadas `auth.*`) | os testes curl existentes (`notify_edl_curl.sh`, `notify_edl_pending_curl.sh`) e os SQL de funções verdes; matriz `verify_jwt` idêntica; **nenhum link de ativação em resposta ou log** | voltar a `supabase functions serve` | 3–4 |
| E5 | **Dados** (Fase 4): restaurar o dump de `public` na base **nova**, importar `auth.users` -> `app_auth.users` (§ 5) | contagens tabela a tabela **iguais ao dump** (Immeubles, Chambres, EDL, Recettes, Users_Client = 9 …); 0 órfãos; login QA ok; `needs_completion` = 3 | apagar a base nova (a antiga e o dump estão intactos) | 1,5–2 |
| E6 | **Cliente Flutter** (B-compat; Fase 5, parte 1): `DbTarget.pg`, `/redeem` (o SPA remove `?ott=` da URL com `history.replaceState` **antes** do POST), testes de contrato com `gotrue-dart` | `systemd-run --user --scope -p MemoryMax=5G fvm flutter test` verde (hoje 1 634 OK / 7 ignorados); `DB_TARGET=local` continua funcionando (**o retorno atrás é `--dart-define=DB_TARGET=local`**) | `DB_TARGET=local` | 3–4 |
| E7 | **QA navegador** pelos agentes existentes (só após a suíte Flutter terminar; nunca em paralelo) | cenário Camille/Lucas/Sofia/proprietaire/admin completo: login, convite, reset, troca de senha, ban, EDL, bail, cofre | `DB_TARGET=local` | 3–4 |
| E8 *(opcional)* | Arquivos próprios no `api` (§ 4) | T16; coffre de A ilegível por B; assinatura com `max-age=0`; URL assinada expira | manter storage Supabase | 4–5 |
| E9 *(opcional)* | Realtime próprio (§ 4) | T17; chat ao vivo entre 2 navegadores | manter realtime Supabase | 2–3 |
| E10 *(opcional)* | Agendador no `api` no lugar de `pg_cron` | job `echeances-relances-auto` executa 1x/dia, idempotente | reinstalar `pg_cron` | 0,5 |
| E11 | **Corte local** + runbook + backup (`pg_dump` + `FILES_ROOT`) + monitoramento mínimo; *soak* de 2 semanas sem rehash | `DB_TARGET=pg` padrão; Supabase parado mas **volumes intactos**; relatório da fase | religar Supabase + `DB_TARGET=local`; dados escritos em B voltam por `pg_dump --data-only` de `public` (mesmo schema); hashes bcrypt intactos graças ao rehash adiado | 1,5 |

**Totais (estimativa):** núcleo E0–E7 **24–31 d**; opcionais E8–E10 **6,5–8,5 d**; E11 **1,5 d** -> **~32–41 d**, ~7–9 semanas corridas com um executor. Um processo pesado por vez (suíte Flutter, agente de navegador, `api` sob carga **nunca** juntos).

---

## 8. Testes de segurança requeridos (SQL adverso + serviço)

Critérios de aceitação das E2/E3/E8/E9. Cada um é um teste automatizado (SQL em `backend/supabase/tests/pg_*.sql` ou teste do `api`); todos precisam **falhar** antes da correção correspondente quando aplicável.

- **T1 isolamento:** locataire A não lê/atualiza/apaga linhas de locataire B em cada tabela com `owner_id`/`locataire_id` (reaproveita `coffre_documents_rls`, `candidature_dossier_rls`, `notifications_rls`…), inclusive via RPC `SECURITY DEFINER`.
- **T2 privacidade de `app_auth`:** `anon`, `authenticated`, `service_role` sem `USAGE` no schema nem `SELECT` nas tabelas (`has_*_privilege`).
- **T3 uso único:** o 2º `redeem` do mesmo token -> 0 linhas; **concorrência**: duas transações simultâneas -> exatamente 1 vencedora.
- **T4 expiração:** token com `expires_at < now()` recusado; sessão com `not_after` vencido recusada.
- **T5 substituição:** `Renvoyer` invalida o link anterior (1 ativo por `(user, kind)`).
- **T6 confusão de tipo/usuário:** OTT `invite` não serve como `recovery`; token de A não troca a senha de B.
- **T7 banido:** login recusado; refresh recusado; **access token já emitido recusado na hora** pelo `pre_request` (HTTP 401).
- **T8 deletado:** idem T7 + cascata de `Users_Client` conferida.
- **T9 escalada de papel:** `signup` com `type_code ∈ {super_admin, admin_groupe, admin_systeme}` -> `locataire`; `PUT /user` com `data:{type_code, needs_completion}` ignorado; `UPDATE Users_Client.type_user_id` pelo dono recusado; JWT com `role=service_role` e assinatura errada recusado; **nenhum** campo de metadata entra em claims.
- **T10 refresh:** reuso de refresh token fora da janela de 10 s revoga a família; dentro da janela, aceita.
- **T11 rate limit:** o 31º login/5 min/IP -> 429; 5 falhas -> bloqueio de conta; `recover` com e-mail inexistente devolve **mesmo status/corpo/ordem de grandeza de tempo** que com e-mail existente.
- **T12 troca de senha:** exige senha atual; revoga as outras sessões; recusa senha igual à anterior.
- **T13 `needs_completion`:** não pode ser zerado por `PUT /user`; só `password/change` em sessão de OTT `invite`.
- **T14 tempo de login:** e-mail inexistente e senha errada têm latência comparável (hash fictício).
- **T15 execução:** `anon`/`authenticated` não executam **nenhuma** função de `app_auth` (a **única exceção** é `app_auth_hooks.pre_request`); `SECURITY DEFINER` com `search_path=''`; `pre_request` não devolve nem distingue ids de sessão alheios (token com `session_id` inexistente e revogado -> mesma resposta 401).
- **T16 arquivos (E8):** coffre de A inacessível a B (leitura, URL assinada, upsert); `../` e `%2e%2e` rejeitados; MIME/sniff; `max-age=0` nas assinaturas; URL assinada expira e não serve outro caminho.
- **T17 realtime (E9):** dois sockets recebem só eventos de sua audiência; socket sem/ com token vencido é fechado.
- **T18 JWT:** `alg=none`, `aud` errado, expirado, assinatura inválida -> recusados pelo PostgREST **e** pelo `api`.
- **T19 enumeração:** respostas de `recover` e de login não distinguem conta existente; o erro de `signup` duplicado segue o contrato atual (decisão § 9).

---

## 9. Riscos e decisões que dependem de você

**Decisões (ordem de prioridade):**
1. **Escopo.** B vale **só para o ambiente local** ou também para **Coolify (`online`) e cloud**? Só-local quebra a paridade dos 3 alvos de `DB_TARGET` e obriga a manter **dois caminhos de auth e de migrations** (Supabase x B) até desligar o Supabase. Recomendação: local primeiro (E1–E7), depois decidir.
2. **Nome da tabela de usuários:** `auth.users` movida para `app_auth.users` no fim (§ 3.3-i, recomendado) / manter `auth.users` / `app_auth` desde o início.
3. **Rota do cliente:** **B-compat** (recomendada, ~6 arquivos) ou cliente próprio (B-total, ~17 arquivos + 115 usos de `currentUser`).
4. **Hash:** argon2id no serviço (recomendado) ou bcrypt custo 12 no serviço (reversível, mais simples). Pepper: sim/não (recomendado: não).
5. **Runtime:** Deno (recomendado, reaproveita as 10 funções) / Node / Go (RAM menor, +10–15 d).
6. **Storage e Realtime:** manter os contêineres Supabase no B-núcleo (≈ +420 MiB; integração em Postgres vanilla **não vérifié**) ou implementá-los (E8/E9, -420 MiB, +6–8 d). Miniaturas: desligadas (recomendado) ou implementar `sharp`.
7. **`pg_cron`:** imagem com extensão **ou** agendador no `api`.
8. **Confirmação de e-mail no cadastro público** (`enable_confirmations`): local = `false`; prod/Coolify/cloud **não vérifié** — define se B precisa do OTT `confirmation` ativo.
9. **Política de sessão:** TTL de acesso 900 s e vida absoluta 30 d (propostos).
10. **Engine de contêiner** para a Fase 2: Docker nativo ainda **inativo** (`systemctl is-active docker` = `inactive`; `docker ps` falha); `docker_native_setup.sh` exige `sudo` seu. Podman existe com `postgres:16` (insuficiente para o dump 17).

**Riscos:**
- **R1 (alto):** código de segurança novo (login, tokens, rate-limit). Mitigação: T1–T19 como **gate** de cada etapa; revisão com `/security-review` ao fim da E3.
- **R2 (médio):** fidelidade do JSON GoTrue para o `gotrue-dart` (campos obrigatórios, códigos de erro). Mitigação: teste de contrato na E5.
- **R3 (médio):** rollback após o corte depende de bcrypt preservado (rehash adiado); suporte a argon2id no GoTrue **não vérifié**.
- **R4 (médio):** backup passa a ter duas partes (BD + `FILES_ROOT`) se E8 for feito.
- **R5 (médio):** duas trilhas de migrations enquanto o Supabase coexistir (escopo, decisão 1).
- **R6 (baixo-médio):** estimativas de RAM do `api` (Deno + argon2) são **estimadas**; medir na E3 antes de qualquer promessa de ganho.
- **R7 (baixo):** `docs/openapi.yaml`, `diagrams/` e CLAUDE.md terão de ser atualizados ao fim (regra do projeto).

---

## 10. Reconciliação dos números (não copiei os do briefing)

| Item | Briefing | Medido neste estudo | Método |
|---|---|---|---|
| Políticas RLS | 243 | **181** em `public` + **11** em `storage` = 192 no estado final (dump) | `strings` do dump, `CREATE POLICY ... ON <schema>.` agrupado por schema. 243 provavelmente conta definições históricas (create/drop/recreate) nas migrations — **não vérifié** |
| `auth.uid()` | 342 em 149 migrations | **336 linhas em 73 de 150 arquivos**; **159** linhas no esquema final de `public` | `grep -rn 'auth.uid()' backend/supabase/migrations`, `grep -c` no `schema-public-*.sql` |
| `SECURITY DEFINER` | 120 | **70** linhas no esquema final de `public` | `grep -c` no `schema-public-*.sql`; 120 = contagem histórica |
| Tabelas / RLS | 54 / 54 | **54 / 54** | 54 `CREATE TABLE`, 54 `ENABLE ROW LEVEL SECURITY` no `schema-public-*.sql` |
| Chamadas `.auth.` | 31 | **33 linhas, 17 arquivos** (`currentUser`: 115) | `grep` em `frontend/lib/` |
| `.from(` / `.rpc(` | 396 / 21 | **396 / 21** (64 e 12 arquivos) | `grep -rF` em `frontend/lib/` |

---

## 11. Relatório da Fase 1

- **Corrigido / alterado:** nada (estudo). Arquivos criados/alterados: este documento e uma linha em `docs/tests/e2e-colocation-2026-11/LOG.md`. `docs/tests/e2e-colocation-2026-11/STATE.md` aparece modificado no `git status`, mas **não por esta fase** (outro agente/superviseur) — não foi tocado. Nenhum Docker/podman iniciado, nenhum volume tocado, nenhum segredo escrito (os hashes do dump **não** foram impressos nem copiados: só prefixo e comprimento).
- **Verificado (medido):** inventário do uso de auth no `frontend/lib/`, `backend/supabase/functions/`, `backend/supabase/migrations/`, `scripts/`; corpos de `auth.uid()/jwt()/role()`/`storage.foldername` no dump; DDL de `auth.users` (34 colunas); 9 usuários, todos `$2a$10$`/60 car., 0 banidos, 3 `needs_completion`; 22 FKs para `auth.users`; contagens do § 10; disponibilidade de `accessToken` em `supabase_flutter 2.18.3`/`supabase 2.16.5` e de `UserAttributes.currentPassword` em `gotrue 2.27.3`.
- **Gates da Fase 2 (os dois « não vérifié » que condicionam o resto):** (a) compat. real do bcrypt `$2a$10$` do dump com o serviço/`crypt()`; (b) FKs e trigger sobrevivendo a `ALTER TABLE auth.users SET SCHEMA app_auth`.
- **Não vérifié:** compat. real de `crypt()` e do bcrypt do serviço com os hashes; persistência de FKs em `ALTER TABLE ... SET SCHEMA`; versão do PostgREST (JWKS/`PT401`); lib argon2 sob Deno; suporte a argon2id no GoTrue; RAM de Deno/nginx/Mailpit; valor de `enable_confirmations` em Coolify/cloud; RAM atual (Docker Desktop parado).
- **Risco restante:** § 9 (R1–R7). **Próximo passo:** aguardar suas decisões 1–10 antes da Fase 2.


## 12. E0 — Decisões do usuário (29/11/2026, registradas 2026-11-29T21:31:56+01:00)
| # | Decisão | Origem |
|---|---|---|
| 1 | **Escopo:** local primeiro; quando estiver rodando e funcionando no local, passar ao **Coolify** (VPS do usuário). Objetivo explícito: *tudo dentro de uma só base*, sem manutenção de vários serviços, **controle total no servidor próprio**. | usuário |
| 2 | Tabela de usuários: `auth.users` → **`app_auth.users`** | recomendação do agente (não contestada) |
| 3 | Cliente: **B-compat** (`supabase_flutter` mantido para auth + PostgREST) | recomendação |
| 4 | Hash: **argon2id** no serviço | recomendação |
| 5 | Runtime do serviço: **Deno** | recomendação |
| 6 | **Storage:** fora do Supabase, **armazenamento S3-compatível no VPS via Coolify** (fotos não são grandes). **E8 passa a OBRIGATÓRIA.** O `api` emite URLs pré-assinadas; buckets `photos` (público), `documents` (privado), assinaturas **nunca em cache**. **Realtime:** próprio (LISTEN/NOTIFY → WebSocket/SSE no `api`), **E9 OBRIGATÓRIA**. Sem imgproxy/kong/studio/realtime/storage do Supabase. | usuário |
| 7 | Agendador: **dentro do `api`** (sem `pg_cron`), **E10 OBRIGATÓRIA**; o Postgres roda em imagem oficial vanilla. | consequência de 6 |
| 8 | Sessão: access 900 s, vida absoluta 30 d. `enable_confirmations` em Coolify/cloud: **a verificar na fase Coolify**. | recomendação |
| 9 | Engine da Fase 2: **Docker nativo** (ativo desde 29/11; nesta máquina usar `sg docker -c '…'` até a próxima sessão do usuário). | fato |

**Coerência das decisões (conferida em E0, 29/11/2026):** as 9 decisões não se contradizem; 5 pontos concretos que elas implicam:
1. *« Tudo dentro de uma só base, sem manutenção de vários serviços »* **não é literal**: a pilha de produção passa a ser **Postgres + PostgREST + `api` + Garage (S3) + proxy** (5 serviços; + Mailpit só em dev). É menos que o Supabase (≥ 8), mas **não é um só**. O que fica « dentro do Postgres » são dados, usuários, autorização (RLS) e metadados de arquivos.
2. **Postgres oficial vanilla => o `pg_cron` real não existe**: o shim (§ 13, item 6) só registra os jobs; **E10 é obrigatória**, e até lá a relance de échéances e a limpeza de convites **não rodam**.
3. **Sem extensão argon2 no vanilla** -> o hash vive no `api` (coerente com § 3.5 e a decisão 4).
4. **LISTEN/NOTIFY não exige `wal_level=logical`** (só o `postgres_changes` do Supabase exigia) -> coerente com realtime próprio (E9).
5. **S3 externo => backup em duas partes** (`pg_dump` + dados do Garage; R4) e `storage.objects` passa a ser só metadado/autorização (§ 13, item 5).

### 12.1 E0 — Escolha do armazenamento S3 (nota curta, 29/11/2026)

Fontes consultadas em 29/11/2026: API do GitHub (`minio/minio`, `seaweedfs/seaweedfs`, `pgsty/silo`), API do Forgejo da Deuxfleurs (Garage), `templates/compose/*.yaml` do repositório `coollabsio/coolify` (branch `v4.x`), tabela de compatibilidade S3 do manual do Garage, Docker Hub (tamanhos) e **medição local** (30 s, ocioso, bucket vazio, `docker stats`, imagens oficiais, 1 nó).

| | **Garage** `dxflrs/garage:v2.6.0` | **SeaweedFS** `chrislusf/seaweedfs:4.55` | **silo** (fork MinIO) `pgsty/silo:RELEASE.2026-11-12…` |
|---|---|---|---|
| RAM ociosa (**medido**) | **14,9 MiB** | 74,7 MiB (`server -s3`: master+volume+filer+s3 num processo) | 74,1 MiB |
| Imagem em disco (**medido**) | 98,9 MB | 1,11 GB | 238 MB |
| Licença (**GitHub/Forgejo**) | AGPL-3.0 | Apache-2.0 | AGPL-3.0 |
| Manutenção (**medido hoje**) | release v2.6.0 em 24/11/2026 (v3.0.0-beta1 em 25/11) | release 4.55 em 23/11/2026; repo ativo | release 12/11/2026; repo ativo, **fork mantido pela PGSTY**; o upstream `minio/minio` está **arquivado** (`archived: true`, último push 24/04/2026) |
| URL pré-assinada | **Sim** (manual do Garage: « Presigned URLs — Implemented »; SigV4) | não vérifié | não vérifié (herda do MinIO; não testado) |
| CORS de bucket | Sim (Get/Put/DeleteBucketCors « Implemented ») | não vérifié | não vérifié |
| ACL / bucket policy | **Não** (« implements none of them »; modelo próprio por chave×bucket) | não vérifié | não vérifié |
| Template no Coolify | `garage.yaml` (pinado em v2.5.0) | `seaweedfs.yaml` (4.53) | usado **dentro** do template Supabase (`supabase-minio`, `pgsty/silo:RELEASE.2026-10-15…`); `minio.yaml` e `minio-community-edition.yaml` também existem |

**Recomendação: Garage (fixar `v2.6.0`), nó único (`replication_factor = 1`).** Motivos: 5x menos RAM que as alternativas (14,9 vs ~74 MiB — coerente com o objetivo « RAM » da migração), imagem pequena, presign e CORS documentados, template pronto no Coolify, projeto ativo e licença sem a incerteza de um fork de projeto arquivado. A licença AGPL-3.0 vale também para o silo; para uso como serviço **sem modificar o código** as obrigações são mínimas, mas **não foi verificado juridicamente**.

Ressalvas que a **E8** precisa fechar com testes (todas « não vérifié » hoje):
1. **Foto pública:** o Garage não tem ACL/policy -> a leitura anônima de `photos` (hoje `/object/public/`) tem de passar pelo `api`/nginx (redirect ou presign curto) ou pelo modo « website » do Garage. Decisão de desenho da E8.
2. **Assinaturas nunca em cache:** confirmar que o Garage devolve `Cache-Control` gravado no `PutObject` e/ou honra `response-cache-control` no GET pré-assinado (o app exige `max-age=0` em `signatures/`).
3. Sem redundância (1 nó): o backup passa a incluir o diretório de dados do Garage além do `pg_dump` (R4).
4. Se (1) ou (2) falharem, o plano B é o SeaweedFS (Apache-2.0, +60 MiB). Presign dele: **não vérifié**.

Chaves `S3_ACCESS_KEY` / `S3_SECRET_KEY` ficam vazias no `.env` até a E8 (nascem do `garage key create`).

---

## 13. E1 — Incompatibilidades Supabase -> Postgres oficial e solução (registradas lote a lote)

Ambiente: `infra/docker-compose.pg.yml` (projeto `habitafrance-pg`, contêineres `habitafrance_pg_db` / `habitafrance_pg_rest`, portas **127.0.0.1:54422** (Postgres) e **54421** (PostgREST), volume nomeado `habitafrance_pg_data`). Imagens: `postgres:17.12-bookworm` (oficial, vanilla; o dump é 17.11) e `postgrest/postgrest:v16.5`. **Nenhuma migration foi editada**; tudo abaixo é bootstrap (`infra/docker/pg/bootstrap/*.sql`, `infra/docker/pg/ext/*`). Replay: `scripts/pg/replay_migrations.sh` (um arquivo por transação `psql -1 -v ON_ERROR_STOP=1`, para no 1º erro, registra em `bootstrap_meta.applied_migrations`); contagens: `scripts/pg/check.sh`.

**Resultado dos lotes** (cada lote = o 1º arquivo de risco isolado, como a E1 pedia; nenhum parou por erro — as incompatibilidades abaixo foram **previstas e pré-resolvidas** pelo bootstrap, não achadas por tentativa):

| Lote | Migrations | Isolado porque | Tabelas `public` | `relrowsecurity` |
|---|---|---|---|---|
| L1 | 1–3 | init + trigger em `auth.users` | 5 | 5/5 |
| L2 | 4 | `storage.buckets/objects` | 5 | 5/5 |
| L3 | 5–23 | — | 12 | 12/12 |
| L4 | 24 | `CREATE EXTENSION pg_cron` + `cron.schedule` | 12 | 12/12 |
| L5 | 25–130 | inclui `alter publication supabase_realtime` (x2 arquivos) | 47 | 47/47 |
| L6 | 131 | `parity_with_prod` (hypopg/index_advisor, `list_invited_locataires`) | 47 | 47/47 |
| L7 | 132–140 | auditoria de segurança, `generate_bail_echeances` | 47 | 47/47 |
| L8 | 141 | `cron.schedule`/`cron.unschedule` condicionais | 48 | 48/48 |
| L9 | 142–148 | cofre, arquivo, candidatura (políticas em `storage.objects`) | 54 | 54/54 |
| L10 | 149 | `search_locataires` sobre `auth.users` | 54 | 54/54 |
| L11 | 150 | última | **54** | **54/54** |

**Fidelidade ao schema real:** `pg_dump -s -n public` do sandbox vs `schema-public-20261129-2046.sql` (comparação linha a linha, sem owner/cabeçalhos): **idênticos** em tabelas (55 `CREATE TABLE`), **181** políticas, 79 funções, 70 `SECURITY DEFINER`, 33 gatilhos, 65 índices, 172 constraints; as únicas diferenças textuais são a **ordem** dos papéis em 6 políticas (`TO anon, authenticated` x `TO authenticated, anon`) e os `ALTER DEFAULT PRIVILEGES` de papéis que não existem aqui (`supabase_admin`); os `GRANT/REVOKE` por objeto são idênticos. `storage.objects`: 11 políticas (igual ao dump). Replay **do zero** num contêiner descartável: **31 s** para as 150 migrations.

| # | Incompatibilidade (grep nas migrations) | Solução (sem editar migration) |
|---|---|---|
| 1 | Papéis `anon`/`authenticated`/`service_role`/`authenticator` e `GRANT ... TO` (256/8/5 ocorrências) | `bootstrap-roles.sql` (cluster): `service_role` com BYPASSRLS; `authenticator` NOINHERIT; `statement_timeout` 3 s/8 s como no Supabase. Senha vem de `AUTHENTICATOR_PASSWORD` (env do contêiner) |
| 2 | **Privilégios padrão** de `public`: as migrations criam tabelas sem `GRANT` e contam com o `ALTER DEFAULT PRIVILEGES` da plataforma | `alter default privileges for role postgres in schema public grant all ... to anon, authenticated, service_role` (tabelas, sequências, funções) |
| 3 | Schema `extensions` e `pgcrypto`/`uuid-ossp` (`crypt`, `gen_salt`, uuid) | `create schema extensions` + as 2 extensões (contrib da imagem oficial) + `search_path` do banco = `"$user", public, extensions` |
| 4 | `auth.uid()` (336 linhas) e `auth.users` (22 FKs, 1 gatilho, 2 funções) | **Shim** `auth.uid/role/jwt/email` com os corpos do dump; `auth.users(id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)` (as colunas que migrations/testes citam; sem elas as 2 funções `LANGUAGE sql` falhariam no `CREATE`) |
| 5 | `storage.buckets/objects`, `storage.foldername()` (27 usos), 11 políticas em `storage.objects` | **Shim** mínimo (2 tabelas com as colunas do Storage real, `foldername/filename/extension` copiadas do dump, RLS ligada). Os bytes irão ao S3 (E8); a tabela de metadados e as 11 políticas ficam como autorização |
| 6 | **`CREATE EXTENSION IF NOT EXISTS pg_cron` sem guarda** (`20260507003744`) + `cron.schedule` | Extensão **de mentira** `pg_cron` (`infra/docker/pg/ext/pg_cron.control` + `pg_cron--1.0.sql`, montados em `/usr/share/postgresql/17/extension/`): schema `cron`, tabela `cron.job` e `schedule/unschedule`. Resultado: o `CREATE EXTENSION` passa, `pg_extension` lista `pg_cron` (o bloco guardado de `20261116070000` também agenda) e os **2 jobs ficam registrados em `cron.job`** (`clean-old-invitations`, `echeances-relances-auto`) **sem executar**. **Risco:** parece pg_cron mas não roda nada até a E10 (o agendador do `api` deve ler/executar `cron.job` ou replicar as 2 queries) |
| 7 | `alter publication supabase_realtime add/drop table` (6 migrations) | `create publication supabase_realtime;` vazia (no-op de compatibilidade; o realtime próprio é a E9). `wal_level` continua `replica` (não precisa de lógica) |
| 8 | `hypopg` / `index_advisor` (`parity_with_prod`) | Já protegidos por `pg_available_extensions` na migration: **pulados sem erro** (não instalados) |
| 9 | Event trigger `ensure_rls` / `rls_auto_enable()` | **Criado pela própria migration** `20260702073000` (precisa de superusuário: `POSTGRES_USER=postgres` é). Mantém 54/54 |
| 10 | PostgREST não recebe o `pgrst_ddl_watch` do Supabase | `notify pgrst, 'reload schema'` no fim de cada lote (o script já faz). Sem isso o cache de schema fica velho |
| 11 | `pg_stat_statements` (existe no dump) | Não instalado no sandbox (não é exigido por migrations); ativar com `shared_preload_libraries` se se quiser monitorar |
| 12 | Não necessários (0 ocorrências nas migrations): schemas `vault`, `net`, `graphql`, `realtime`, `supabase_functions`, papéis `supabase_*_admin`, `dashboard_user` | Nada a criar |

**Observações para as próximas etapas**
- **E5 (dados):** `pg_restore --data-only -n public` falha em **13 tabelas de referência** (`duplicate key`) porque as **migrations já semeiam** essas tabelas (`User_Types_Reference`, `User_Groups`…). Antes de restaurar, esvaziar (`TRUNCATE ... CASCADE` só nas tabelas de referência) ou restaurar com `--clean`/`--disable-triggers` após o truncamento. Em 1 execução de teste (contêiner descartável) o restante entrou: 9 `Users_Client`, 2 `Immeubles`, 6 `etat_de_lieux`, 52 `Recettes`.
- **E5 (verificação pendente):** o restore de teste usou `--disable-triggers`; na E5 conferir, após o restore, `select count(*) from pg_trigger where tgenabled='D' and not tgisinternal` = 0. Nessa cópia descartável (já destruída) isso **não foi verificado** — é uma suposição por trás do « 15/15 ».
- **E2:** `ALTER TABLE auth.users SET SCHEMA app_auth` quebra, **como previsto em § 3.3**, as 2 funções que citam `auth.users` por nome (`list_invited_locataires`, `search_locataires`: `relation "auth.users" does not exist`) -> as redefinições da E2 são obrigatórias, e o teste `search_locataires_invites.sql` (que insere em `auth.users` com `instance_id/aud/role`) terá de ser adaptado à tabela final.
- **Segurança do ambiente:** `service_role` já tem BYPASSRLS neste bootstrap; no desenho final o `api` usará `app_api` (E2). O schema `auth` do shim tem RLS ligada **sem política** e **sem GRANT** de tabela (só `USAGE` do schema, para as funções `auth.uid()`).
- **Testes:** os cabeçalhos de `backend/supabase/tests/*.sql` mandam `docker exec -i supabase_db_habitafrance` — **não copiar**; usar `scripts/pg/run_tests.sh` (contêiner fixo `habitafrance_pg_db`, recusa nomes `supabase_*`).

---

## 14. Relatório da Fase 2 — E0 + E1 (29/11/2026)

**Corrigido / criado (arquivos novos):** `infra/docker-compose.pg.yml`; `infra/docker/pg/{initdb/00-bootstrap.sh, bootstrap/bootstrap-roles.sql, bootstrap/bootstrap-db.sql, ext/pg_cron.control, ext/pg_cron--1.0.sql}`; `scripts/pg/{replay_migrations.sh, check.sh, run_tests.sh}`; `.env.example` (18 chaves do ambiente B, **sem valores**); § 12.1, 13 e 14 deste documento. `.env` (git-ignorado, modo 600) **acrescentado** (não sobrescrito: já tinha os 4 `QA_PASSWORD_*`) com as chaves geradas por `openssl rand` (`POSTGRES_PASSWORD`, `AUTHENTICATOR_PASSWORD`, `APP_API_PASSWORD`, `AUTH_JWT_SECRET`=`PGRST_JWT_SECRET`, `AUTH_ANON_KEY` (JWT `role=anon`, 10 anos), `API_SECRET`, `STORAGE_SIGNING_KEY`) + portas/`S3_*` (chaves de acesso do S3 vazias até a E8). Varredura: nenhum desses valores aparece em arquivo versionado ou não ignorado. Nenhum contêiner/volume `supabase_*` foi tocado. Nenhum push/commit.

**Verificado (medido):**
- **150/150 migrations aplicadas sem edição**; **54 tabelas, `relrowsecurity` 54/54**; schema `public` idêntico ao do dump (§ 13). 31 s do zero.
- **Gate (a) — bcrypt:** os 9 hashes do dump são `$2a$10$`, 60 car., e **9/9** passam no teste de formato/sal de `crypt()` do pgcrypto (`crypt('x', hash)` mantém o sal); as **4 senhas QA** de `.env` verificam **`true`** contra os hashes dos 4 comptes QA (e uma senha errada de controle dá `false`). Nenhum hash foi impresso (contêiner descartável, destruído com seu volume anônimo). **Incidente menor:** um erro de aspas do meu `psql` ecoou **uma** senha QA (conta fictícia da base local, sem valor fora do dev) no terminal da sessão; não foi gravada em arquivo nenhum — se quiser, regenere-a com `scripts/qa/seed_test_users.py`.
- **Gate (b) — `SET SCHEMA`:** com os dados reais restaurados, `ALTER TABLE auth.users SET SCHEMA app_auth` dentro de `BEGIN…ROLLBACK`: **22 FKs antes = 22 depois**, o gatilho `on_auth_user_created` segue a tabela **e dispara** (inserir em `app_auth.users` cria a linha em `Users_Client`), o `ON DELETE CASCADE` continua valendo; as 2 funções que citam `auth.users` quebram como previsto. `ROLLBACK` deixou o banco intacto.
- **PostgREST:** `GET /` com a chave anon = 200; leitura anônima de `Themes_Reference` = 4 temas; `Users_Client` anônimo/autenticado sem dados = `[]` (RLS); JWT com assinatura errada = **401**; JWT `authenticated` assinado por mim é aceito (200; a RPC `is_super_admin` executou — `auth.uid()` só foi exercitado de fato nos testes SQL via `request.jwt.claims`); o segredo HS256 em texto puro casa entre o signer e o `PGRST_JWT_SECRET`.
- **Testes SQL (`backend/supabase/tests/*.sql`, 15 arquivos):** no sandbox **vazio**, os 15 ficam **BLOQUEADOS** (« Comptes QA introuvables » — dependem de dados QA, não de compatibilidade). Num contêiner **descartável** (bootstrap do zero + 150 migrations + dados do dump restaurados + `auth.users` real), **13/15 PASS diretamente e 15/15 após 3 ajustes** feitos **só nessa cópia** por causa do **estado dos dados** e não do motor: `Documents_Locataire` (3 linhas) e `Candidature_Documents` (2) esvaziadas, e o EDL 86 (2ª entrada assinada de lucas, criada depois pela campanha de usabilidade) desativado — sem isso `coffre_documents_rls` (6 falhas: T1a, T1o, T7b/c, T8a, T9) e `candidature_dossier_rls` (T1b) falhavam. **Atenção:** isso indica que esses 2 testes **também falhariam no Supabase local atual** (mesmo estado de dados) — não verifiquei lá (proibido); vale uma olhada do mantenedor.
- **RAM (docker stats, ocioso, após o replay + 40 requisições):** Postgres **38 MiB**, PostgREST **64,6 MiB** -> **≈ 103 MiB** (volume de dados 44 MB). **Discrepância a explicar:** o PostgREST mediu **~65 MiB aqui contra ≈ 12 MiB** anotados em 29/11 para o `rest` do Supabase (mesma imagem `postgrest:v16.5`); **não re-medi o Supabase** (regra de não tocar). Hipótese (não vérifié): o cache de schema de 54 tabelas/79 funções + heap do GHC; testar `GHCRTS=-M`/menos conexões na E3. O Postgres (38 MiB vs 80) cresce com o uso (`shared_buffers=128MB` só ocupa ao tocar).
- **Escolha do S3 (E0):** § 12.1 — **recomendo Garage v2.6.0** (14,9 MiB ocioso medido vs ~74 MiB de SeaweedFS e do silo).

**Risco restante:**
1. **Shim de `pg_cron`** passa por pg_cron e **não executa jobs** (a relance diária de échéances e a limpeza de convites ficam paradas até a E10) — nada é executado no sandbox, mas o `cron.job` dá a ilusão de agendamento.
2. Os 15 testes SQL só têm valor com os **dados QA**; no sandbox limpo ficam bloqueados -> a E5 (dados) precisa precedê-los, e 2 testes dependem do estado dos dados.
3. **RAM do PostgREST** mais alta que a anotada — o ganho de RAM de B continua sendo estrutural (§ 2), não por componente.
4. O contêiner principal (`habitafrance_pg_db`) foi inicializado com a **versão monolítica** do bootstrap; os arquivos hoje no repositório são a versão **dividida** (roles/base), validada do zero no contêiner descartável. Conteúdo idêntico, mas um `down -v` + `up` real do compose ainda **não** foi feito (exigiria apagar o volume `habitafrance_pg_data`; aguardo seu OK).
5. Plano B de storage (SeaweedFS) só medido em RAM; presign dele, `Cache-Control` e leitura pública no Garage: **não vérifié** (E8).

**Estado deixado:** `habitafrance_pg_db` (Postgres 17.12) e `habitafrance_pg_rest` rodando; banco = 150 migrations + `seed.sql` (tabelas de referência), **sem dados de negócio**; contêineres/volumes `supabase_*` intactos. Os 2 contêineres estão com `restart=no` (não sobem no boot). Para parar: `sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml stop"` (sem `down -v`).

**Decisões que dependem de você:** (a) OK para `down -v` + `up` do volume `habitafrance_pg_data` para provar a inicialização a partir do compose; (b) manter Garage como recomendado (ou prefere SeaweedFS/silo); (c) aceitar o shim `pg_cron` até a E10 (alternativa: instalar o pg_cron real numa imagem própria, contra « Postgres oficial vanilla »); (d) autorizar a E2.


---

## 15. Relatório da Fase 3 — E2 (schema `app_auth` + testes SQL adversos), 29/11/2026

> **Mudança de escopo (29/11, mesma sessão):** o backend deixa de ser Deno e passa a ser **Java + Spring Boot** ([BACKEND_SPRING.md](BACKEND_SPRING.md), outro agente). Esta rodada entregou **somente a E2** (SQL, independente de linguagem). **Nada de Deno foi criado** (nenhuma pasta `api/`, nenhum Dockerfile) — nada a remover. O § 3.5/3.6/3.7 deste documento (argon2/JWT/endpoints) continua valendo como desenho; o **contrato executável** para o backend Java está no § 16.

**Arquivos criados/alterados (nada commitado):**
`infra/docker/pg/bootstrap/bootstrap-roles.sql` (+ papéis `app_auth_owner` NOLOGIN e `app_api` LOGIN sem BYPASSRLS) · `infra/docker/pg/initdb/00-bootstrap.sh` (passa `APP_API_PASSWORD`) · `infra/docker/pg/post/10-app-auth.sql` (**novo**, 428 linhas, idempotente, roda como `postgres` DEPOIS das 150 migrations) · `infra/docker-compose.pg.yml` (`APP_API_PASSWORD`, `PGRST_DB_PRE_REQUEST=app_auth_hooks.pre_request`, volume `/post`, **Mailpit próprio** sob `--profile mail`, imagem `axllent/mailpit:v1.34.0`, portas 54425/54426; **não foi iniciado nem baixado**) · `scripts/pg/{apply_post.sh, rebuild_sandbox.sh, run_pg_tests.sh, scratch_regression.sh}` · `scripts/pg/tests/pg_*.sql|sh` (8 arquivos) · `.env.example` (chaves do backend, sem valores; inclui `AUTH_REHASH_ON_LOGIN` e `TRUST_PROXY`). Nenhuma migration editada; nenhum contêiner/volume `supabase_*` tocado; nenhum segredo em arquivo versionável (a senha de `app_api` vem do `.env`, que já a tinha).

### 15.1 O que o `10-app-auth.sql` faz (ordem)
1. Schemas `app_auth` e `app_auth_hooks` (dono `app_auth_owner`, sem USAGE para ninguém, exceto `app_api` em `app_auth` e as 3 roles do PostgREST em `app_auth_hooks`).
2. **`ALTER TABLE auth.users SET SCHEMA app_auth`** (o shim do bootstrap) + colunas reais (`password_hash`, `needs_completion`, `banned_until`, `deleted_at`, `failed_attempts`, `locked_until`, `display_meta`, …) + `CHECK` de e-mail minúsculo e de formato de hash (`$argon2id$` ou `$2a/b/y$`) + índice único em `email`. As colunas GoTrue do shim (`instance_id`, `aud`, `role`) são removidas. **Verificado:** as FKs e o gatilho `on_auth_user_created` seguem a tabela (24 FKs para `app_auth.users` = as 22 de `public` + `sessions` + `one_time_tokens`).
3. Tabelas `sessions` (com `origin`), `refresh_tokens` (SHA-256 em `bytea`, `parent_id`, `used_at`), `one_time_tokens` (hash, `expires_at`, `consumed_at`, `superseded_at`, **índice parcial único `(user_id, kind)` = no máximo 1 token ativo**), `audit_log`. RLS ligada em todas, **sem política**, `REVOKE ALL` de todo papel de API.
4. **18 funções de serviço** `SECURITY DEFINER` com `search_path = ''` (lista no § 16.3) + 3 funções de gatilho da view de compatibilidade + o hook, dono `app_auth_owner`, `EXECUTE` só para `app_api`; `ALTER DEFAULT PRIVILEGES` global do dono revoga `EXECUTE` de PUBLIC em funções futuras.
5. **Hook `app_auth_hooks.pre_request()`** (única exceção às regras de privilégio, exigida pelo PostgREST): para `role=authenticated` exige `session_id` válido (existe, não revogada, não vencida, do mesmo `sub`, usuário não banido/apagado); **mesmo `PT401` e mesma mensagem** para todas as causas.
6. **Camada de compatibilidade:** VIEW `auth.users` (`security_invoker`, **sem privilégio para ninguém além de `postgres`**) com gatilhos `INSTEAD OF INSERT/UPDATE/DELETE` -> `app_auth.users`. Serve a `backend/supabase/tests/search_locataires_invites.sql` (INSERT com `instance_id/aud/role/raw_user_meta_data`) **sem editar o teste** e sem quebrar o stack Supabase (lá `auth.users` é real). Nenhuma função nova a usa.
7. **Redefinição das funções que citavam `auth.users` pelo nome** (`list_invited_locataires`, `search_locataires`): feita a partir da própria definição instalada (`regexp_replace` + `EXECUTE`), trocando `(au.raw_user_meta_data->>'needs_completion') IS DISTINCT FROM 'false'` por `au.needs_completion` e `auth.users` por `app_auth.users`; **aborta** se sobrar qualquer referência em funções ou políticas (`public`/`storage`). Semântica: « pendente » = `needs_completion = true` (antes: flag ausente também contava como pendente — só afeta convites, que sempre têm o flag).

### 15.2 Testes (todos VERDES) — `scripts/pg/run_pg_tests.sh`
| Teste (§ 8) | Arquivo | Verifica | Resultado |
|---|---|---|---|
| **T1** isolamento | `pg_t1_isolamento.sql` | locataire A e `anon` leem 0 linhas de B em 8 tabelas (Notifications, Garants, User_Payment_Methods, Documents_Locataire, Messages, Demandes_Contact, etat_de_lieux, Recettes) + `Users_Client`; 22 UPDATE/DELETE/INSERT em nome de B = 0 linhas ou erro; RPCs `SECURITY DEFINER` (`search_locataires`, `email_exists`, `phone_exists`, `bail_parties_adresses`, `bailleur_payment_methods`, `demande_counterpart_profiles`, `can_read_locataire_document`, `can_access_edl`) nada devolvem; sanidade (B vê as próprias). **Mutação:** política `USING (true)` em `Garants` é detectada | PASS |
| **T2** + **T15** privacidade/execução | `pg_t2_t15_privilegios.sql` | `anon/authenticated/service_role/authenticator/PUBLIC` sem USAGE em `app_auth` (`has_schema_privilege` = false), sem **nenhum** privilégio em 5 tabelas + view `auth.users` (nem `app_api`), RLS ligada, donos `app_auth_owner` (NOLOGIN); nenhuma função de `app_auth` executável por eles; `search_path=""` em **toda** função; `app_api` sem DML em nenhuma tabela de `public`/`storage`; `authenticator` não é membro de `app_api`/`app_auth_owner`; tentativas reais (`SET ROLE` + SELECT/INSERT/EXECUTE) = `insufficient_privilege`; só `pre_request` executável pelas 3 roles. **7 mutações** (GRANT indevido, `RESET search_path`, herança de papel…) detectadas | PASS |
| **T3**, **T4**, **T5**, **T6** (+ T12/T13 SQL) | `pg_t3_t6_ott.sql` | replay recusado; tipo errado recusado **sem queimar** o token; token expirado e sessão vencida recusados (inclusive no hook); reenvio invalida o anterior (1 ativo por usuário+tipo; índice parcial barra o 2º); hash curto/duplicado/`kind` inventado recusado; troca de senha invalida links pendentes e as outras sessões, `needs_completion` só zera com `p_clear_needs` | PASS |
| **T3 concorrência** | `pg_t3_concorrencia.sh` | **determinístico:** a sessão 1 resgata e segura a transação 2 s; a sessão 2 (0,5 s depois) recebe **0 linhas** depois de **bloquear ~1,6 s no lock da linha** (o `WHERE` é reavaliado após o lock); + estresse de 12 resgates paralelos = 1 vencedora (só confirma uso único) | PASS |
| **T7**, **T8**, T15f | `pg_t7_t8_ban_delete.sql` | banido: `login_lookup` expõe `banned_until`, `session_create`/`refresh`/OTT recusados, **access token já emitido -> PT401 na hora**; desbanir não ressuscita sessões; logout local/global imediato; apagado: cascata em `Users_Client`, sessões e refresh tokens, PT401; vizinho intacto; **8 causas distintas do hook dão a mesma resposta** | PASS |
| **T9** escalada | `pg_t9_escalada.sql` | `type_code` ∈ {super_admin, admin_groupe, admin_systeme, SUPER_ADMIN, ' super_admin', …} -> sempre `locataire`; `type_user_id/active/entreprise_id/needs_completion` no metadata ignorados e não gravados; proprietaire nasce inativo e **não se ativa/promove/muda e-mail** (guard trigger; **mutação** que o desabilita é detectada); claims falsos (`user_metadata`, `app_metadata`, `type_code`) não dão poder; `authenticator` sem `SET` em `postgres/app_api/app_auth_owner/pg_*`; `profile_update` só aceita `full_name`; hash em claro, e-mail inválido e duplicado (case) recusados; caminho de compatibilidade também respeita a lista branca | PASS |
| T10 (parte SQL) | `pg_t10_refresh.sql` | rotação; reuso na janela de 10 s aceito; reuso fora dela -> `reuse` e **família inteira revogada**; auditoria sem material de token | PASS |
| T7/T8/T9/T18 **via HTTP** | `pg_http_pre_request.sh` | PostgREST real: sessão válida 200 -> logout **401 na hora**; ban **401 na hora**; desbanir + sessão nova 200; apagado 401; `alg=none`, assinatura errada, expirado = 401; JWT **corretamente assinado** com `role=postgres/app_api/app_auth_owner` = 403 (sem acesso); anon key = 200. **Confirmado: PostgREST v16.5 mapeia `PT401` -> HTTP 401** | PASS |

**Regressão (o `post` foi UM bloco único; as verificações rodaram ao final dele, não a cada sub-etapa):** (a) sandbox principal recriado **do zero** com `down -v` + `up` (autorizado) — `scripts/pg/rebuild_sandbox.sh`: 150 migrations + seed + post em **38,7 s**, **54 tabelas, `relrowsecurity` 54/54** (isso também fecha o risco 4 do § 14: o bootstrap dividido funciona a partir do compose); (b) cópia **descartável** com os dados do dump (`scripts/pg/scratch_regression.sh`; contêiner `habitafrance_pg_scratch`, `--rm`, sem porta, destruído no fim): 9 `auth.users` -> `app_auth.users` com mesmos UUIDs (0 órfãos em `Users_Client`), 0 gatilhos desabilitados após o restore, **13/15 testes de `backend/supabase/tests/` direto e 15/15 com os 3 ajustes de estado de dados conhecidos** (`Documents_Locataire`/`Candidature_Documents` esvaziadas e EDL 86 desativado, só na cópia); `search_locataires_invites.sql` passa **sem edição** pela view de compatibilidade. Os 8 testes `pg_*` também passam sobre os dados reais. `notify_edl_pending_curl.sh` lê colunas do GoTrue (`recovery_token`): **N/A em B** (não foi adaptado).

**Medido:** `pre_request` = **~5 µs/chamada** dentro do Postgres (20 000 chamadas em 104 ms, 1 sessão, índice PK) — o custo real é o salto de rede do PostgREST, não medido isoladamente. Sandbox ao final: 0 linhas em `app_auth.users`/`Users_Client`/`sessions` (os testes que fazem commit se limpam).

**Decisões da sua mensagem (resolvem as pendências (a)–(d) do § 14):** `down -v` + `up` do volume do sandbox **feito** (só o projeto `habitafrance-pg`); Garage v2.6.0 confirmado como S3 (E8 depois); shim de `pg_cron` aceito até a E10; E2 e E3 autorizadas (a E3 foi redirecionada para Java).

### 15.3 Riscos restantes / observações
0. **POLÍTICA DE MIGRATIONS (decisão sua, R5).** Depois do `post`, `auth.users` é uma **VIEW**. Uma migration futura que faça `references auth.users(id) on delete cascade` (o padrão das 22 FKs atuais), `create trigger … on auth.users` ou `alter table auth.users` **falha** em B com « referenced relation is not a table ». `scripts/pg/replay_migrations.sh` agora **recusa com mensagem clara** (rc=3, testado) qualquer migration ainda não aplicada que cite `auth.users` depois do `post`. Enquanto os dois trilhos (Supabase e B) coexistirem é preciso decidir como escrever migrations novas: (i) referenciar `public."Users_Client"(id)` em vez de `auth.users`; (ii) ter um arquivo de overlay por trilho; (iii) migrar tudo para B e abandonar o trilho Supabase.
1. **A view `auth.users` é um atalho de compatibilidade.** Um futuro migration do Supabase que leia colunas GoTrue além das expostas (`id, email, raw_user_meta_data, email_confirmed_at, banned_until, created_at, updated_at, aud, role, instance_id`) falhará em B. Hoje 0 funções/políticas a usam (verificado pelo próprio script).
2. **Segredo JWT = chave mestra** (igual ao Supabase): quem tem `AUTH_JWT_SECRET` forja `service_role` (o hook deixa passar `role=service_role`, por desenho — JWT interno de 60 s do backend). O backend **não** deve emitir `service_role` de vida longa nem expô-lo.
3. `app_api` herda o `EXECUTE` de PUBLIC em funções de `public` (hoje 1 `SECURITY DEFINER`: `create_contrat_archive`, preexistente; `anon` tem 3). Sem DML direto e com `auth.uid()` NULL, as guardas « `auth.uid() IS NULL` = confiável » (16 linhas/8 migrations) **só seriam exploráveis por SQL arbitrário** — por isso o backend **nunca** monta SQL a partir de entrada do usuário e só chama as funções do § 16.3.
4. `audit_log` guarda IP e UA (dado pessoal): `purge_expired()` apaga > 90 d, mas **só um agendador (E10) a executa**; até lá a retenção não é aplicada.
5. Reuso de refresh dentro da janela devolve um **novo filho** (não o mesmo token, pois só guardamos hashes) — dois tokens válidos coexistem até a próxima rotação; o reuso fora da janela revoga tudo.
6. Tudo foi exercitado apenas com PostgREST v16.5 e Postgres 17.12; `PGRST_JWT_AUD` **não** está definido (a anon key não tem `aud`).
7. Os testes T11, T12 (senha igual), T13 (HTTP), T14, T18 (no backend), T19 pertencem ao backend Java (§ 16.7) — **não implementados**.

---

## 16. Contrato do backend Java/Spring para a E3 (o que o próximo agente implementa **sem reabrir o SQL**)

### 16.1 Conexão e papéis
- Banco: Postgres 17.12, base `postgres`, login **`app_api`** (senha `APP_API_PASSWORD` do `.env`; `statement_timeout=8s` já configurado no papel). **Nunca** conectar como `postgres`, `authenticator`, `service_role` ou `app_auth_owner` (NOLOGIN).
- `app_api` **não tem DML em nenhuma tabela**: toda leitura/escrita de auth é **`select * from app_auth.<função>(...)`** (cada chamada = 1 transação curta, autocommit). `search_path` é vazio **dentro** das funções; chame-as sempre com o nome qualificado `app_auth.xxx`.
- Cada função é atômica; **não** abra transações longas entre funções.
- **⚠️ ARMADILHA DO SPRING (`@Transactional`):** `refresh_rotate` devolve `reuse` **já tendo revogado a família**, e `login_failed` incrementa o contador de falhas — ambos só valem se a transação **comitar**. Se o código lançar uma `RuntimeException` (ex.: `throw new InvalidRefreshToken()`) **dentro da mesma transação**, o Spring faz rollback: a sessão **não** é revogada e o bloqueio após 5 falhas **nunca** dispara. Regra: essas chamadas rodam em **transação própria já comitada** (autocommit/`JdbcTemplate` sem `@Transactional` externo, ou `Propagation.REQUIRES_NEW`), o `status` é mapeado para HTTP **depois** do commit, e nada lança exceção na mesma transação. **Testes obrigatórios:** após um `reuse` a sessão continua revogada (`session_valid` = false); após 5 logins errados `locked_until` está preenchido e o 6º login com a senha CERTA ainda é recusado.
- Para falar com o PostgREST (se o backend precisar ler `public`), emitir JWT interno `role=service_role` de **≤ 60 s** em memória; nunca guardar.
- Sem pool > 10 conexões (`max_connections=60`; PostgREST usa 10).

### 16.2 Tokens e segredos
| Item | Formato |
|---|---|
| **Access token** | JWT **HS256**, segredo `AUTH_JWT_SECRET` (≥ 64 bytes; é o mesmo `PGRST_JWT_SECRET`). Claims **obrigatórios:** `sub` (uuid), `role="authenticated"`, **`session_id`** (uuid de `app_auth.sessions`; sem ele o hook devolve 401), `aud="authenticated"`, `iat`, `exp` (= `iat + AUTH_JWT_EXPIRY`, **900 s**), `email`. **Proibido** pôr `user_metadata`, papel de negócio, `needs_completion` ou qualquer metadata editável nos claims. `app_metadata` só `{provider:"email", providers:["email"]}` na resposta JSON (não no JWT). |
| **Refresh token** | 32 bytes aleatórios (`SecureRandom`), entregue em base64url sem padding; gravado **só** como `sha256(token_bytes_utf8_do_texto)` em `bytea` de **32 bytes** (CHECK no banco). Definir de uma vez a convenção: hash do **texto** base64url. |
| **OTT (convite/recovery/confirmation)** | idem: 32 bytes aleatórios, base64url, `sha256` do texto. TTL = `ACTIVATION_LINK_TTL_SECONDS` (**86400** hoje, = `otp_expiry` do GoTrue). Link do e-mail: **`<APP_URL>/?ott=<token>&k=<invite|recovery|confirmation>`** (rota da SPA; a página mostra « Continuer » e só então faz `POST /auth/v1/redeem`; o link **nunca** vai em resposta HTTP nem em log). |
| **Sessão** | `session_create(..., p_ttl_seconds)` = **vida absoluta 30 dias** (`AUTH_REFRESH_TTL_DAYS=30` -> 2 592 000 s). **Não** passar o TTL do access token (os testes usam 900 só por brevidade). |
| **Senha** | **argon2id**, `m=19456 KiB, t=2, p=1`, sal 16 B, formato PHC `$argon2id$v=19$m=19456,t=2,p=1$…`; **medir** o tempo (alvo 30–80 ms) e fixar semáforo de 2 hashes simultâneos. Hashes legados `$2a$10$…` (9 contas do dump) verificados com bcrypt; **não** fazer rehash no login durante o *soak* de 2 semanas (flag `AUTH_REHASH_ON_LOGIN=false`). O banco recusa (`CHECK`/`22023`) qualquer valor que não comece por `$argon2id$` ou `$2a/b/y$` — nunca enviar senha em claro ao banco. Política: ≥ 8 caracteres (`PasswordRules`), ≤ 128. |
| **Hash fictício** | calcular 1x no start um hash argon2id real e verificá-lo quando o e-mail não existe/está bloqueado, para igualar o tempo (T14). |

### 16.3 Funções de `app_auth` (todas `SECURITY DEFINER`, executáveis só por `app_api`)
Colunas de retorno vêm com prefixo `o_` (evita conflito com colunas nos plpgsql). `22023` = dado inválido, `23505` = e-mail (ou telefone, vindo do trigger de `Users_Client`) já existe, `42501` = usuário banido/apagado.

| Função | Retorno | Uso pelo backend |
|---|---|---|
| `create_user(p_email, p_password_hash, p_meta jsonb, p_needs_completion=false, p_confirmed=true) -> uuid` | id | **signup** (`p_needs_completion=false`) e **convite** (`true`, hash de senha aleatória jamais enviada). **Aplica a lista branca sozinha**: de `p_meta` só entram `full_name, phone, date_of_birth, age, type_code`; `type_code` ∉ {locataire, proprietaire} vira `locataire`; `invited_by_name/role` vão para `display_meta`. O gatilho cria `Users_Client` (proprietaire nasce `active=false`). `23505` -> `user_already_exists` (o erro do trigger de telefone também é `23505`: ver `constraint`/mensagem -> « Database error saving new user » do cliente) |
| `login_lookup(p_email)` / `user_lookup(p_id)` | linha (`o_id, o_password_hash, o_banned_until, o_locked_until, o_deleted_at, o_needs_completion, …`) ou 0 linhas | login / `GET /user`. **O backend decide** recusar se `banned_until > now()`, `locked_until > now()` ou `deleted_at` não nulo (resposta genérica `invalid_credentials`) |
| `login_failed(p_user, p_max=5, p_lock_seconds=900) -> timestamptz` / `login_ok(p_user)` | | contagem de falhas por conta (5 -> bloqueio de 15 min); `login_ok` zera e grava `last_sign_in_at` |
| `session_create(p_user, p_origin, p_ttl_seconds, p_refresh_hash, p_ua, p_ip) -> uuid` | `session_id` | cria sessão **e** o 1º refresh token. `p_origin` ∈ `password, signup, invite, recovery, confirmation`. `42501` se banido/apagado |
| `refresh_rotate(p_old_hash, p_new_hash, p_reuse_seconds=10)` | `o_status` ∈ **`ok` / `invalid` / `reuse`**, `o_session_id, o_user_id, o_origin` | `grant_type=refresh_token`. `reuse` = reuso fora da janela, **sessão inteira já revogada** -> responder `400 refresh_token_already_used`; `invalid` -> `400 refresh_token_not_found` (ambos fazem o cliente deslogar) |
| `session_info(p_session)` / `session_valid(p_session, p_user)` | linha (`o_user_id, o_origin, o_created_at, o_not_after, o_valid`) / boolean | validar o JWT **e** a sessão em `GET /user`, `/password/change`, `/logout`, `PUT /user` (o hook só protege o PostgREST; o backend faz a mesma checagem) |
| `revoke_sessions(p_user, p_session, p_scope, p_reason) -> int` | nº de sessões | `POST /logout?scope=global\|local\|others` |
| `ott_issue(p_user, p_kind, p_hash, p_ttl_seconds, p_created_by, p_redirect) -> uuid` | id | convite / recovery. **Invalida o anterior do mesmo (usuário, tipo)**. O backend só envia o e-mail depois do retorno |
| `ott_redeem(p_hash, p_kind=null)` | 0 linhas (recusado) ou `o_user_id, o_kind, o_needs_completion` | `POST /redeem`; 0 linhas -> `400 otp_expired` « lien expiré ou déjà utilisé » (**mensagem única**: reuso, expirado, substituído, tipo errado e banido são indistinguíveis). Passar `p_kind` quando o cliente o informa |
| `password_set(p_user, p_hash, p_keep_session, p_clear_needs=false)` | void | troca de senha: invalida `invite`/`recovery` pendentes e **as outras sessões**; rebaixa `origin` da sessão mantida para `password`; zera `needs_completion` **só** com `p_clear_needs=true` (usar apenas quando `session_info.o_origin='invite'`) |
| `user_ban(p_user, p_until)` / `user_delete(p_user) -> boolean` | | administrativos (edge `manage-user-auth` / `delete-account` migradas): ban revoga todas as sessões; `p_until=null` desbane (**não** ressuscita sessões) |
| `profile_update(p_user, p_data jsonb) -> jsonb` | `display_meta` | `PUT /user` com `data`: **só `full_name`** é aplicado |
| `audit_write(event, user, actor, ip, ua, details)` | void | eventos: `login_ok/login_fail/signup/logout/recover/redeem/password_change/ban/...`. **`details` nunca com token, hash, senha ou link** |
| `purge_expired() -> jsonb` | contagens | agendar diariamente (E10): sessões/OTT vencidos > 7 d, auditoria > 90 d |

### 16.4 Endpoints (prefixo `/auth/v1`; caminhos e JSON do `gotrue-dart 2.27.3`, lidos de `~/.pub-cache/.../gotrue-2.27.3/lib/src`)
Cabeçalhos do cliente: `apikey: <anon key>`, `Authorization: Bearer <jwt>`, `X-Supabase-Api-Version: 2024-01-01`, `Content-Type: application/json`. **Responder** `x-supabase-api-version: 2024-01-01`. O corpo de **todo erro** é `{"code":"<error_code>","error_code":"<error_code>","msg":"<texto>","message":"<texto>"}` (`gotrue-dart` lê `code` quando a resposta traz a versão ≥ 2024-01-01, senão `error_code`; mensagem de `msg`/`message`). **5xx = « retryable »** no cliente (não desloga); qualquer 4xx num refresh **desloga** — não devolver 4xx por falha interna.

| Endpoint | Pedido | Resposta OK | Erros (HTTP / `error_code`) |
|---|---|---|---|
| `POST /signup` | **[E4c, 30/11] `{email, data:{full_name, phone, date_of_birth, age, type_code}}` SEM senha** (`password`, PKCE e `gotrue_meta_security`, se vierem, são descartados) + `redirect_to` na query. Texto original: `{email, password, data:…}` | **[SUPERADO em 30/11 — ver § 16.9] 200 NEUTRO sem sessão** (`user` de fachada com id aleatório; confirmação de e-mail obrigatória). Texto original da E3: **200 sessão** (confirmação de e-mail desligada, como o local): `{access_token, token_type:"bearer", expires_in, expires_at, refresh_token, user}` ; `origin='signup'` | ~~422 `user_already_exists`~~ (**removido em 30/11**: resposta neutra) · 422 `weak_password` (`weak_password:{reasons:[…]}`) · 429 `over_request_rate_limit` · 500 se o trigger de telefone falhar -> mensagem « Database error saving new user » (o app trata, `authErrorMessage`) |
| `POST /token?grant_type=password` | `{email, password}` | sessão (idem) com `origin='password'` | **403 `login_verification_required`** (E4c: teto por conta, qualquer senha, até o dono confirmar por e-mail; igual para conta inexistente) · **400 `invalid_credentials`** « Invalid login credentials » para e-mail inexistente / senha errada / banido (resposta **idêntica**) · **400 `email_not_confirmed`** (só com a senha CERTA, § 16.9) · 429 `over_request_rate_limit` + `Retry-After` (IP+conta em atraso progressivo, § 16.9) |
| `POST /token?grant_type=refresh_token` | `{refresh_token}` | sessão nova (rotação; `refresh_token` novo) | 400 `refresh_token_not_found` · 400 `refresh_token_already_used` · 429 |
| `POST /logout?scope=global\|local\|others` | JWT no `Authorization` | **204** vazio (o cliente usa `noResolveJson`) | 401 `bad_jwt`/`session_not_found` (logout de sessão já morta = 204 também é aceitável) |
| `GET /user` | JWT | objeto `user` | 401 `bad_jwt` · 403 `session_not_found` |
| `PUT /user` | `{data:{…}}` (e `password`/`email` **recusados**) | `user` | `data`: só `full_name` é gravado; **ignora** `needs_completion`, `type_code`, papel. `password` aqui -> 422 `reauthentication_needed` (a troca real é `/password/change`) |
| `POST /recover` | `{email, code_challenge?…}` + `redirect_to` na query | **200 `{}` sempre** (neutro) | só 429 (`over_email_send_rate_limit`/`over_request_rate_limit`). Conta inexistente/banida = mesmo 200 e **mesma ordem de tempo** (T11/T19). Cria OTT `recovery`; e-mail só se a conta existe |
| `POST /redeem` (**novo**) | `{token, kind?}` (`kind` ∈ `invite`/`recovery`/`confirmation`/**`login_unlock`**) | sessão (`origin` = `kind`; **`confirmation` → sessão LIMITADA de 30 min**, `login_unlock` → sessão normal) **+** `{kind, needs_completion, password_setup_required}` no JSON (E4c) | 400 `otp_expired` (mensagem única) |
| `POST /password/set` (**novo, E4c**) | `{password}` + JWT da sessão **limitada** | **sessão NORMAL nova** (formato do `/token`); a limitada e os links pendentes morrem | 422 `weak_password` · 403 (sessão normal, replay, conta que já tem senha) · 403 `session_not_found` (limitada vencida/revogada) |
| `POST /password/change` (**novo**) | `{current_password?, new_password}` + JWT | `{user}` (+ sessão mantida) | 422 `weak_password` · 422 **`same_password`** (comparar o novo com `password_hash` atual **no backend**) · 400/401 `invalid_credentials` (senha atual errada) · 403 `reauthentication_needed` (sem `current_password` e sessão não-OTT ou OTT com > 15 min) · 429 |
| `GET /health` | — | 200 | nada de dados |
Também implementar o **convite**: operação interna (sem rota pública; chamada pela função `invite-locataire` migrada) = `create_user(..., p_needs_completion=true)` com hash de senha **aleatória jamais enviada** + `ott_issue(kind='invite')` + e-mail FR com o bailleur, o bien e a data (dado opcional) e a validade; `resend` = novo `ott_issue` (invalida o anterior).

Formato `user` (campos que o `User.fromJson` lê): `{id, aud:"authenticated", role:"authenticated", email, email_confirmed_at, confirmed_at, phone:"", last_sign_in_at, app_metadata:{provider:"email",providers:["email"]}, user_metadata:{full_name, invited_by_name?, invited_by_role?, **needs_completion** (da **coluna**, só leitura), email_verified:true}, identities:[], created_at, updated_at, is_anonymous:false}` — `needs_completion` precisa estar em `user_metadata` porque `auth_gate.dart`/`my_app.dart` o leem de lá. `expires_at` em epoch s; `expires_in` = `AUTH_JWT_EXPIRY`.

### 16.5 Segurança obrigatória (resultado das auditorias do repo)
1. **Escalada:** nunca ler papel/tipo de nada que o cliente envie; só `create_user` decide (lista branca). `type_code` hostil -> `locataire`.
2. **Enumeração:** `/token`, `/recover` e (decisão § 9) `/signup` não distinguem conta existente; tempo comparável (hash fictício; `recover` com trabalho equivalente).
3. **Rate limit** (config `[auth.rate_limit]` atual): 30 `token`+`signup` / 5 min / IP; 150 refresh / 5 min / IP; 30 `redeem` / 5 min / IP; `recover` 1/60 s e 3/h por e-mail, 10/h por IP. **Em memória no 1º corte** (instância única) — documentar. 429 com `Retry-After`. IP real só se `TRUST_PROXY` (cabeçalho do proxy).
4. **Banido/apagado/revogado:** o backend repete a checagem de `session_valid` — o `pre_request` só cobre o PostgREST.
5. **Logs:** nunca token, hash, link, senha ou corpo da requisição; `audit_write.details` idem.
6. **CORS:** lista única `ALLOWED_ORIGINS`; `Allow-Credentials` falso; Bearer, não cookies.
7. **E-mail:** FR, todo campo dinâmico escapado (`esc()`), destino real salvo override de dev idêntico a `DEV_TEST_EMAIL`; Mailpit próprio (`--profile mail`, SMTP `mailpit:1025` na rede compose).
8. **Tamanho:** corpo ≤ 16 KiB em `/auth/v1/*`.

### 16.6 Compose / ambiente
Acrescentar o serviço do backend a `infra/docker-compose.pg.yml` (porta em `127.0.0.1:${API_PORT}`; `depends_on: db healthy`; env: `APP_API_PASSWORD`, `AUTH_JWT_SECRET`, `AUTH_JWT_EXPIRY`, `AUTH_REFRESH_TTL_DAYS`, `AUTH_REFRESH_REUSE_SECONDS`, `AUTH_LOGIN_MAX_ATTEMPTS`, `AUTH_LOGIN_LOCK_SECONDS`, `APP_URL`, `ALLOWED_ORIGINS`, `ACTIVATION_LINK_TTL_SECONDS`, `DEV_TEST_EMAIL`, `SMTP_*`, `API_PORT` — todas já listadas em `.env.example`, **sem valores**). Segredos só no `.env`. **Medir** a RAM do processo ocioso e sob carga leve e registrar aqui (a estimativa do estudo, 60–110 MiB, era para Deno; JVM costuma pesar mais — o BACKEND_SPRING.md deve dizer o número).

### 16.7 Testes que o backend precisa trazer (os que o SQL **não** cobre)
T10 (HTTP: reuso de refresh), **T11** (rate limit, bloqueio de conta, `recover` indistinguível), **T12** (senha atual obrigatória, `same_password`), **T13** (`PUT /user` não zera `needs_completion`; só `/password/change` em sessão `invite`), **T14** (latência login: e-mail inexistente × senha errada), **T18** (`alg=none`, `aud`, expirado, assinatura errada recusados no backend **e** no PostgREST — este último já provado em `pg_http_pre_request.sh`), **T19** (enumeração em `recover`/login/signup), contrato do JSON com o próprio `gotrue-dart`, e o login real das 4 contas de teste com os hashes bcrypt do dump (gate (a) do § 11 ainda « não vérifié » **no backend**; no SQL já foi provado que `crypt()` os aceita). Comando dos testes SQL: `sg docker -c "scripts/pg/run_pg_tests.sh"`; regressão com dados: `sg docker -c "scripts/pg/scratch_regression.sh [--ajusta-dados]"`; recriar o sandbox: `CONFIRMA_RECRIAR_SANDBOX=sim sg docker -c scripts/pg/rebuild_sandbox.sh` (**apaga só o volume `habitafrance_pg_data`**).

### 16.8 Resultado da E3 (29/11/2026) — o contrato foi implementado
Implementado em `backend/api/` (Java 25 / Spring Boot 4.2.0). **Todos os testes de § 16.7 existem e passam** (T10, T11, T12, T13, T14, T18, T19 + contrato com o `gotrue-dart` real + login com os hashes bcrypt do dump). Desvios e decisões (argon2 `t = 4`, formato de `/password/change`, link `?ott=&k=`, ausência do evento `passwordRecovery` no cliente…) e todos os números medidos: [BACKEND_SPRING.md § 8](BACKEND_SPRING.md). Como se escreve o backend: [../PATTERNS_BACKEND.md](../PATTERNS_BACKEND.md).

### 16.9 Atualização de 30/11/2026 (E4/E4b) — decisões do usuário que mudam o contrato acima
1. **`/signup` é NEUTRO e a confirmação de e-mail é obrigatória.** `200` + `user` de fachada (`id` aleatório, `user_metadata` vazio, **sem** `access_token`) **igual** para e-mail novo e já cadastrado (corpo com as mesmas chaves; tempo igual: piso de 120 ms, medido 123,4 × 123,6 ms). Conta nova: `create_user(..., p_confirmed => false)` + `ott_issue('confirmation')` + e-mail com `<APP_URL>/?ott=…&k=confirmation` → o app faz `POST /redeem` (kind `confirmation`, que passa a gravar `email_confirmed_at`; `recovery` também confirma). Já cadastrado e confirmado: e-mail « Vous avez déjà un compte » (sem token), senha intacta. Já cadastrado e NÃO confirmado: o último cadastro redefine a senha e reenvia o link. Limite por e-mail 1/60 s e 3/h (**429 `over_email_send_rate_limit` idêntico** para qualquer endereço). `signup` entra no mesmo balde por IP de 30/5 min.
2. **Login:** conta com e-mail não confirmado → `400 email_not_confirmed` **somente depois de a senha estar certa** (senha errada = `invalid_credentials` de sempre; sem enumeração).
3. **Bloqueio de conta substituído por atraso progressivo por (IP + conta):** 1 s, 2 s, 4 s… até 300 s (`AUTH_LOGIN_DELAY_BASE_SECONDS`/`AUTH_LOGIN_DELAY_MAX_SECONDS`); dentro da espera `429 over_request_rate_limit` + `Retry-After` **antes** de gastar hash (igual para conta existente ou não); sucesso zera; a conta nunca fica travada (um terceiro não a trava; o dono entra de outro IP). `AUTH_LOGIN_MAX_ATTEMPTS`/`AUTH_LOGIN_LOCK_SECONDS` deixam de existir; `login_failed` e `locked_until` ficam sem uso. T11/T19/T14 ajustados e verdes (ver BACKEND_SPRING.md § 9.6–9.7).
4. **Rotas `/functions/v1/*` existem** (E4; contrato e diferenças em BACKEND_SPRING.md § 9.2) e o backend fala com `public` **sem `service_role`**: leituras com os direitos do chamador (`SET LOCAL ROLE authenticated` somente-leitura) + 14 funções `app_fn.*` (`infra/docker/pg/post/20-app-fn.sql`).
5. **Regra para migrations futuras:** novas tabelas referenciam `public."Users_Client"(id)`, **nunca** `auth.users` (que agora é `app_auth.users`, privada).
6. **E4c (30/11) — a senha só nasce depois de confirmar o e-mail:** `/signup` sem senha (conta nasce sem hash e sem confirmação); `/redeem` `confirmation` abre sessão **limitada** (`sessions.origin='confirmation'`; `session_valid` a recusa no PostgREST e no backend; só `GET /user`, `/logout`, `/password/set`); `POST /password/set` define a **primeira** senha, única e atômica (`password_first_set`), e devolve sessão normal. `email_not_confirmed` fica inalcançável para contas novas. Tipo de link novo `login_unlock`. Ver `BACKEND_SPRING.md § 10.1`.
7. **E4c — teto por conta contra ataque distribuído:** 20 falhas/24 h de ≥ 3 IPs (configurável) → conta em desafio (`403 login_verification_required`) até o dono resgatar `login_unlock` (ou `recovery`); chave = e-mail normalizado (sem oráculo de existência); estado em memória. `BACKEND_SPRING.md § 10.3`.
8. **E4c — `notify-edl`:** `accepte`/`addition` só do locatário/preneur do EDL (403 idêntico ao de « EDL não visível »). `BACKEND_SPRING.md § 10.2`.

### 16.10 Atualização de 30/11/2026 (E4d) — `Users_Client` só depois da confirmação; purga de contas nunca confirmadas
Detalhe, testes e números: [BACKEND_SPRING.md § 11](BACKEND_SPRING.md). Só trilho Postgres (`infra/docker/pg/post/40-auth-e4d.sql`); as migrations não foram editadas.
1. **Perfil na confirmação.** `public.handle_new_auth_user()` (idempotente) passa a ser disparada por **dois** gatilhos de `app_auth.users`, ambos `tgenabled='O'`: `AFTER INSERT … WHEN email_confirmed_at IS NOT NULL` (convite, administração, importação) e `AFTER UPDATE OF email_confirmed_at … WHEN old IS NULL AND new IS NOT NULL` (o `ott_redeem`: `invite`/`confirmation`/`recovery`). Quem se cadastra pelo `/signup` **não** tem `Users_Client` até confirmar; a metadata (lista branca `signup_meta`) fica em `app_auth.users.raw_user_meta_data`. Proprietaire nasce `active=false`; `nouveau_proprietaire` (escape de Markdown) só dispara aí. Perfil existente (conta importada pela E5) nunca é alterado, duplicado ou notificado.
2. **Telefone em conflito (gatilho `users_client_phone_unique_locataire`).** Na transição de confirmação o perfil nasce **sem telefone** (a confirmação não pode falhar nem revelar de quem é o número; `app_auth.audit_log` ganha `profile_phone_dropped`, sem o número). No INSERT já confirmado (convite/admin) o `23505` continua. `/signup` já não devolve « Database error saving new user » por telefone.
3. **Purga.** `app_fn.purge_unconfirmed_accounts(p_older_than interval, p_limit int default 500) returns integer` (`SECURITY DEFINER`, `search_path=''`, dono `app_fn_owner`, `EXECUTE` só `app_api`): remove contas com e-mail nunca confirmado, sem senha, sem `Users_Client`, sem link válido e mais velhas que a janela (**mínimo 1 dia no banco**, lote 1..1000). Devolve só a contagem; remove sessões/tokens (FK) e `audit_log` ligado. Java: `UnconfirmedAccountPurge` + `ScheduledTask` (E10); janela `AUTH_PURGE_UNCONFIRMED_DAYS` (padrão 7), lote `AUTH_PURGE_BATCH_SIZE` (500).
4. **Cliente (E6):** o app só encontra `Users_Client` depois de confirmar o e-mail e criar a senha; `notify-proprietaire` logo após o `signUp` passa a responder `no_recent_signup` (decisão pendente § 11.6.1).

---

## 17. Relatório da E5 — dados e usuários no sandbox (30/11/2026)

**Estado deixado:** `habitafrance_pg_db` (54 tabelas, RLS 54/54, `app_auth` + `app_fn`) **com os dados do backup `db-20261129-2046.dump` carregados e conferidos**; `habitafrance_pg_rest` de pé; `api` e `mailpit` parados (não removidos). Nada tocado em `supabase_*`, `frontend/`, Coolify/cloud; sem push, sem commit. O dump continua só em `~/backups/habitafrance/` (montado **somente leitura** em contêiner descartável; os scripts recusam um dump dentro do repositório).

### 17.1 Scripts novos (`scripts/pg/`)
| Arquivo | Função |
|---|---|
| `restore_dump.sh` | **Idempotente.** `CONFIRMA_RESTORE=sim [DUMP=…] sg docker -c scripts/pg/restore_dump.sh`. Recusa: sem a trava, contêiner `supabase_*`, qualquer contêiner que não seja `habitafrance_pg_*`, dump dentro do repo, sandbox sem `app_auth`, **qualquer gatilho de usuário fora de `tgenabled='O'`** (sob `replica` só os `O` são suprimidos). Uma **única transação** (falhou = nada mudou) |
| `lib_dump_reader.sh`, `restore_reader_shim.sql` | contêiner **leitor** `habitafrance_pg_reader`: `postgres:17.12-bookworm` (mesma imagem do sandbox), `--network none`, `--rm`, dump `:ro`; um shim mínimo (roles/schemas/extensões) para o `pg_restore -n public -n auth -n storage` passar sem erro |
| `verify_restore.sh`, `fingerprint.sql`, `verify_integrity.sql` | verificação tabela a tabela (contagem **e** md5 do conteúdo, dump × sandbox), usuários, FKs, 1:1, login, gatilhos, RLS, sequences. Só imprime contagens/nomes de constraint |
| `storage_inventory.sh` | inventário (só contagens e prefixos de 1º nível) de `storage.objects` do dump, para a E8 |
| `run_tests.sh` (correção) | o padrão apontava para `supabase/tests/*.sql` (pré-monorepo, não casava nada) → `backend/supabase/tests/*.sql` |

**O que a carga faz (e por quê):**
1. `set local session_replication_role = replica`: não dispara gatilhos (**sobretudo `on_auth_user_created`**, que duplicaria `Users_Client`) nem confere FK durante o `COPY`; o dump é restaurado com `pg_restore --data-only -n public -f -` (SQL com `COPY`), **sem `--disable-triggers`** — por isso nenhum gatilho chega a ficar em `tgenabled='D'` (o risco registrado na E1).
2. `TRUNCATE … RESTART IDENTITY CASCADE` das tabelas de `public` e `app_auth` **que tiverem linhas** (lista **por consulta**, impressa): a 1ª carga esvaziou as **13 tabelas de referência semeadas pelas migrations** (+ `app_auth.audit_log`, resto de testes); a 2ª (re-execução) esvaziou todas as tabelas com linhas (a lista é impressa) — **é isto que a torna idempotente** (substitui tudo, não só as de referência). Não toca `storage.*`, `bootstrap_meta`, `cron`.
3. `auth.users` → `app_auth.users` (mesmos UUIDs): `lower(email)`, **`encrypted_password` `$2a$10$` copiado sem alteração**, `email_confirmed_at = coalesce(email_confirmed_at, confirmed_at, created_at)` (**9/9 já vinham preenchidos; 0 usaram o plano B**), `last_sign_in_at/created_at/updated_at/banned_until/deleted_at`, `needs_completion` da metadata, `raw_user_meta_data` = lista branca de `create_user` (`full_name, phone, date_of_birth, age` e `type_code` **somente** `locataire`/`proprietaire` — um `super_admin` nunca é copiado para a coluna que o gatilho de signup lê), `display_meta` = `full_name, invited_by_name, invited_by_role`. **Não migram** (como decidido no § 5): `identities` (9, só `email`), `sessions`, `refresh_tokens`, `flow_state`, tokens pendentes de GoTrue. Não existe tabela de identidades em `app_auth`: não havia nada mais a criar.
4. Sequences: o dump já traz os `setval`; um bloco extra eleva qualquer sequence abaixo do `max(coluna)` (48 verificadas, 0 atrasadas).

### 17.2 Verificação (números medidos)
- **Tabela a tabela (54/54 de `public`)**: contagem **e** md5 do conteúdo (`row::text` ordenado) idênticos entre o dump (restaurado no leitor) e o sandbox; **989 linhas** nos dois lados. Esperadas conferem: Users_Client 9 · Immeubles 2 · Chambres 4 · etat_de_lieux 6 · Recettes 52 · Inventaire 242 · Messages 7 · Notifications 27 · etat_de_lieux_lignes 240 · connection_logs 94 · signature_audit 16 · Pieces 8 · Garants 1 · Demandes_Contact 4 · Documents_Locataire 3 · Candidature_Documents 2 · user_signatures 4 · vetuste_bareme 11 · Contrat_Archives 0 …
- **Usuários:** dump 9 = `app_auth.users` 9; ids, e-mails e `id||hash` com md5 idêntico (os 9 bcrypt chegaram intactos); `Users_Client` ↔ `app_auth.users` **1:1** (0 sem par, 0 e-mails divergentes); 0 sem `email_confirmed_at`; 9/9 `$2a$10$` de 60 car.; 0 banidos/apagados; `needs_completion` = 0 (**as 3 contas que tinham a chave estão `false`**; o « 3 contas needs_completion » do § 5 estava desatualizado — só havia 1 `recovery_token` pendente no GoTrue, que não migra: nada a reenviar).
- **Integridade:** **108 FKs** (`public` + `app_auth`) sem órfão (verificador genérico; **mutação provada**: uma `Chambres.immeuble_id` órfã induzida em transação foi detectada e revertida); 0 índices inválidos; 0 constraints não validadas; gatilhos de usuário `O=37`, **`tgenabled='D'` = 0**, 0 gatilhos internos (FK) desabilitados; `show session_replication_role` numa sessão nova = `origin`; RLS **54/54**.
- **Testes SQL sobre os dados reais:** as **9 suítes adversas** (`run_pg_tests.sh`: T1, T2/T15, T3–T6, T3-concorrência, T7/T8, T9, T10, T20, PostgREST HTTP) **9/9 PASS**; as **15 legadas** (`run_tests.sh`) **13/15 PASS**, e os 2 que falham são **os mesmos 2 itens de estado de dados já conhecidos**: `coffre_documents_rls` (6 falhas) e `candidature_dossier_rls` (T1b). **Prova de causa sem alterar o sandbox:** repetidos dentro de uma transação que esvazia `Candidature_Documents`/`Documents_Locataire` e desativa o EDL 86, **ambos passam**, e o `ROLLBACK` deixou os dados intactos (verificação 54/54 idêntica depois). Atenção (pendente desde o § 14): isso sugere que esses 2 testes **também falham no Supabase local atual** (mesmos dados) — não verificado lá.
- **Login real** (`--profile mail up -d --build mailpit api`, `127.0.0.1:54430`, hashes **importados**): `POST /auth/v1/token?grant_type=password` com as 4 contas QA e as senhas de `QA_PASSWORD_*` → **200** nas 4 (access + refresh presentes). Com o JWT do backend, o **PostgREST** (54421) respeita `auth.uid()` com os UUIDs importados: locataire Lucas vê 2 `Users_Client` (ele + o bailleur ligado; **nenhum outro locataire**), 4 EDL; proprietaire Camille vê 5 `Users_Client`, 52 Recettes; super admin 9; `anon` 0. As **outras 5 contas** (senha desconhecida; nenhuma tentativa de adivinhar): 1 senha **errada proposital** por conta → `400 invalid_credentials` (idêntico ao de e-mail inexistente), ou seja o backend **lê o hash importado sem erro** (formato aceito). Limite de taxa: 13 requisições em 5 min, não foi preciso alterar `API_RATELIMIT_*`. `AUTH_REHASH_ON_LOGIN`: **não existe** no código do backend (o flag está só no `.env.example`, sem efeito) → nenhum hash foi reescrito pelo login. O login grava `last_sign_in_at`, sessões e auditoria: **por isso a carga foi repetida depois** (restaura o estado exato do dump; a 2ª execução provou a idempotência, 989/989 e md5 iguais).
- **RAM:** `api`+`mailpit` foram parados ao fim; não medi a RAM do `api` nesta etapa (medida na E3, BACKEND_SPRING.md § 8).

### 17.3 Procedimentos
```bash
# (a) recriar VAZIO para os ITs do backend (apaga SÓ o volume habitafrance_pg_data; 150 migrations + seed + post, ~40 s)
CONFIRMA_RECRIAR_SANDBOX=sim sg docker -c "scripts/pg/rebuild_sandbox.sh"
sg docker -c "scripts/api/verify.sh"          # assume sandbox LIMPO (sem os dados da E5)
# (b) recarregar os dados do backup (substitui public + app_auth; ~6 s) e conferir
CONFIRMA_RESTORE=sim sg docker -c "scripts/pg/restore_dump.sh"      # já chama verify_restore.sh
sg docker -c "scripts/pg/verify_restore.sh"                          # a qualquer momento: 54 tabelas + integridade
sg docker -c "scripts/pg/run_pg_tests.sh"; sg docker -c "scripts/pg/run_tests.sh"   # 9/9 e 13/15 (2 de estado de dados)
```
Ordem recomendada: ITs com o sandbox vazio **antes** de carregar os dados; depois (b). `rebuild_sandbox.sh` faz `down -v`, que também remove os contêineres `api`/`mailpit` (re-suba com `--profile mail up -d --build mailpit api`). O ensaio de (b) é também o **ensaio do corte**: a mesma sequência (restaurar, verificar, login) vale para a E11.

### 17.4 Para a E8 (Storage) — o que o dump referencia (não carregado nesta etapa)
`storage.objects` do dump: **28 objetos, 227 702 bytes declarados**; buckets `documents` (privado, 20 MiB, MIME imagem+PDF) e `photos` (público, 20 MiB, imagens). Prefixos de 1º nível: `documents/coffre` 3 · `documents/etat_de_lieux` 16 · `documents/signatures` 4 · `photos/chambres` 3 · `photos/immeubles` 2. Cruzamento com `public`: 3 `Documents_Locataire.storage_path` (todos em `coffre/`) e 4 `user_signatures`. Os **bytes não estão no dump** (ficam no volume do Storage do Supabase local): a E8 precisa copiá-los (e conferir 28/28 + tamanhos). `storage.buckets` do sandbox já traz os 2 buckets (shim/migrations); `storage.objects` do sandbox ficou **vazio de propósito**.

> **E8a (30/11):** os 28 arquivos acima **não existem mais** (os bytes ficavam no disco do Docker Desktop já removido): nada a copiar. Em vez disso, `scripts/pg/report_dangling_storage_refs.sh` mede as referências quebradas (28 objetos distintos, 28 inexistentes) — ver BACKEND_SPRING.md § 12.7.

### 17.5 Riscos restantes
1. **Sob `replica` a restauração ignora gatilhos de imutabilidade** (provado: `TRUNCATE "Contrat_Archives"` é recusado em `origin` e passa em `replica`). Aceitável **só no sandbox**: o script recusa contêineres fora de `habitafrance_pg_*`. Para o corte real (E11) a carga deve rodar na base nova vazia, nunca por cima de dados vivos.
2. A restauração **substitui tudo** em `public`/`app_auth` (não só as tabelas de referência semeadas): é o preço da idempotência; o padrão é seguro porque o dump é a fonte de verdade.
3. Verificação de conteúdo por `row::text` assume a mesma ordem de colunas no dump e no sandbox (verdadeiro: schema idêntico, § 13) e as mesmas `locale`/versão (mesma imagem).
4. **Contas sem senha conhecida (5)**: provado só o formato/leitura do hash, não a senha. As 4 QA foram provadas de ponta a ponta.
5. `Contrat_Archives` está vazio no dump → o caminho « truncar um arquivo imutável não vazio » foi provado só pelo mecanismo (gatilho × `replica`), não com linhas reais.
6. Os 2 testes legados de estado de dados continuam vermelhos no sandbox carregado (esperado; ver 17.2).
