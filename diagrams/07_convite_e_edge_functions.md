# Convite de Locataire & Edge Functions — HabitaFrance

## Edge Functions (Deno, `backend/supabase/functions/`)

| Função | Modo | Entrada | Saída | Efeitos |
|---|---|---|---|---|
| `invite-locataire` | **create** | `fullName`, `email`, `proprietaireId`, `phone?`, `dateOfBirth?`, `redirectTo?`, `mailTo?`, `immeubleNom?`, `chambreNom?`, `dateEntree?` | `{ userId, emailSent, smtpError? }` | `admin.createUser` com senha **aleatória desconhecida (nunca enviada)** + `email_confirm:true` + `needs_completion:true` + `invited_by_name`/`invited_by_role`; grava `invited_by_proprietaire_id`; gera um **link `recovery` de uso único** (`generateLink`) e envia o e-mail SMTP (nomeia o bailleur, o bien e a data); marca `invitation_email_sent` |
| `invite-locataire` | **resend** | `resend: true`, `userId`, `email`, `fullName?`, `phone?`, `redirectTo?`, `mailTo?` | `{ emailSent, smtpError? }` | gera um **novo** link `recovery` (o anterior **deixa de funcionar**) e reenvia; mantém `needs_completion:true` |
| `invite-locataire` | **test** | `test: true`, `email`, `emailType?` (super_admin) | `{ ok, …, smtpError? }` | só envia e-mail de diagnóstico SMTP (não cria conta) |
| `invite-locataire` | **delete** | `del: true`, `userId` | `{ deleted }` ou `{ error }` | **anula a invitação** de um locataire *pas encore activé* (`admin.deleteUser`). Recusa se a conta já foi ativada (`needs_completion=false`) ou tem `etat_de_lieux`. Chamado por `EtatDesLieuxDatasource.cancelInvitation` (botão lixeira no card « Locataires invités ») |
| `notify-edl` | — | `edlId`, `event` (`accepte`/`addition`/`a_signer`/`bail_a_signer`/`bail_signe`), `locataireNom?`, `comodo?`, `texte?`, `mailTo?` | `{ sent, smtpError?, skipped? }` | e-mail SMTP sobre um EDL/bail; destinatário resolvido server-side; campos de texto com escape HTML; botão → **raiz** do app (`APP_URL`, sem deep-link); conta **não ativada** ⇒ e-mail **sem** link de ativação |
| `delete-account` | — | (JWT no header) | `{ success }` ou `{ error }` | bloqueia se houver `etat_de_lieux` com `locataire_id` = usuário; senão `auth.admin.deleteUser` |
| `notify-proprietaire` | — | `fullName`, `email`, `phone?`, `note?` | best-effort | notifica admin sobre novo cadastro de propriétaire (chamada por `AuthService.notifyProprietaireRegistration`) |

> **🔒 Autenticação/autorização (correções de segurança):**
> - `invite-locataire` **create/resend**: validam o JWT do chamador (`requireManager` → `getUser` + `code`) e exigem `proprietaire`/`admin_groupe`/`super_admin` (401/403). Antes eram abertos → permitiam criar contas ou redefinir a senha de qualquer utilizador (via `userId`) e desviar o link.
> - `invite-locataire` **test**: reservado a `super_admin` (`verify_jwt: true`).
> - `invite-locataire` **delete**: `requireManager` + só o **propriétaire émetteur** (`invited_by_proprietaire_id`) ou `super_admin`/`admin_groupe` (mesma entreprise) ; recusa conta ativada ou liée a contratos.
> - `notify-edl`: valida o JWT **e lê o EDL com o cliente do chamador (RLS)** → 403 se não tem acesso; impede disparar e-mails enumerando `edlId`. Campos `locataireNom`/`comodo`/`texte` (+ nomes) passam por escape HTML.
> - `notify_edl_proprietaire` / `notify_edl_locataire`, `search_locataires`, `list_invited_locataires`: `EXECUTE` revogado de `anon`/`PUBLIC` (só `authenticated`).

> **Segredos usados pela `invite-locataire`**: `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`,
> `SMTP_PASS`, `SMTP_FROM`, `APP_URL`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`,
> `ALLOWED_REDIRECT_ORIGINS`, `DEV_TEST_EMAIL` e **`ACTIVATION_LINK_TTL_SECONDS`** (só alinha o texto
> do e-mail com a validade real do link: `otp_expiry` do GoTrue — `backend/supabase/config.toml` = 86400 em local,
> `GOTRUE_MAILER_OTP_EXP` no Coolify, « Email OTP expiration » no cloud). `notify-edl` também lê `APP_URL`.
>
> **`redirectTo`** (novo): o cliente passa a URL da página de criação de senha no body
> da chamada. A edge function usa `redirectTo ?? APP_URL` no `generateLink`. O valor vem
> do `.env` do ambiente selecionado (`EtatDesLieuxDatasource._confirmationUrl`):
> `URL_EMAIL_CONFIRMATION_PROD` quando `EnvConfig.isProd`, senão `URL_EMAIL_CONFIRMATION_DEV`.
> O link de ação leva à verificação Supabase → redireciona para a URL (`/confirmation-locataire`);
> o listener em `my_app.dart` detecta `needs_completion` e abre `/completer-inscription`.
>
> **`mailTo`** (override de dev): em **dev**, `inviteLocataire` envia `mailTo =`
> `ADDR_MAIL_CONFIRMATION` (`.env.dev`) como **destinatário do e-mail** — o compte é sempre
> criado com o e-mail real. **Gate de segurança:** nos modos `create`/`resend` o `mailTo` só
> é honrado se for **exatamente igual** ao endereço de teste configurado no servidor via secret
> **`DEV_TEST_EMAIL`**; caso contrário (prod, ou valor diferente) o link de ativação vai
> **sempre** ao e-mail real — impede desviar o link de ativação (de uso único) para um endereço
> arbitrário. Para ativar em dev: `supabase secrets set DEV_TEST_EMAIL=<endereço de teste>`.

---

## Fluxo de Convite (create)

```mermaid
sequenceDiagram
    actor PR as Propriétaire
    participant APP as Flutter App
    participant EF as Edge Fn invite-locataire
    participant AUTH as Supabase Auth (admin)
    participant TRG as Trigger on_auth_user_created
    participant UC as Users_Client
    participant SMTP as SMTP (nodemailer)
    actor LC as Locataire

    PR->>APP: "Enregistrer un nouveau locataire" (nome, email, phone?)
    APP->>EF: invoke('invite-locataire', { create, redirectTo, mailTo? })
    EF->>EF: gera senha aleatória (NUNCA enviada)
    EF->>AUTH: admin.createUser(email, password:aleatória, email_confirm:true,\ndata:{full_name, type_code:'locataire', needs_completion:true, invited_by_name, invited_by_role, phone?, dob?})
    AUTH-->>TRG: novo auth.users (e-mail já confirmado)
    TRG->>UC: cria linha Users_Client (lê raw_user_meta_data)
    EF->>EF: aguarda 400 ms
    EF->>UC: update invited_by_proprietaire_id = proprietaireId
    EF->>AUTH: admin.generateLink(type:'recovery', email, redirectTo)
    EF->>SMTP: e-mail (bailleur, bien, data, validade) + link de uso único
    EF->>UC: invitation_email_sent = true
    EF-->>APP: { userId, emailSent }
    APP-->>PR: locataire adicionado como preneur

    LC->>SMTP: recebe e-mail (link de uso único, sem senha)
    LC->>AUTH: abre API/auth/v1/verify (token, type=recovery)
    AUTH-->>APP: sessão + passwordRecovery → routeForRecoverySession(needsCompletion:true)
    APP-->>LC: /completer-inscription (nomeia quem criou a conta)
    LC->>APP: define a senha
    APP->>AUTH: updateUser(password, needs_completion:false)
    AUTH-->>APP: conta ativada → /profile
```

---

## Fluxo de Reenvio (resend)

```mermaid
sequenceDiagram
    actor PR as Propriétaire
    participant APP as EtatDesLieuxPage (card Invités)
    participant EF as Edge Fn invite-locataire
    participant AUTH as Supabase Auth (admin)
    participant SMTP as SMTP

    PR->>APP: "Renvoyer →" num locataire invité
    APP->>EF: invoke('invite-locataire', { resend:true, userId, email, fullName })
    EF->>AUTH: generateLink('recovery', email) — substitui o link anterior (que deixa de funcionar)
    EF->>SMTP: reenvia e-mail (novo link de uso único, sem senha)
    EF->>EF: remarca invitation_email_sent/sent_at
    EF-->>APP: { emailSent }
```

---

## Fluxo de Exclusão de Conta

```mermaid
sequenceDiagram
    actor U as Usuário (locataire)
    participant APP as Profil (Zone dangereuse)
    participant EF as Edge Fn delete-account
    participant DB as Supabase

    U->>APP: "Supprimer mon compte" (confirmação)
    APP->>EF: invoke('delete-account') (JWT no header)
    EF->>DB: getUser() (valida JWT)
    EF->>DB: count etat_de_lieux WHERE locataire_id = user.id
    alt count > 0
        EF-->>APP: { error: "associé à des contrats existants" } (400)
        APP-->>U: bloqueia exclusão (botão desabilitado se hasContrats)
    else
        EF->>DB: auth.admin.deleteUser(user.id)
        EF-->>APP: { success: true }
        APP->>APP: signOut → / (home)
    end
```

> No `LocataireProfil`, o botão de exclusão já é desabilitado de antemão via
> `EtatDesLieuxDatasource.hasContratsLocataire(uid)` (UX otimista), e a edge function
> reforça a regra no servidor.

---

## RPCs (PostgreSQL `SECURITY DEFINER`)

| RPC | Parâmetros | Uso |
|---|---|---|
| `search_locataires` | `search_query` | Autocomplete de locataires no formulário de EDL |
| `list_invited_locataires` | `p_proprietaire_id` | Card "Locataires invités" (filtra `invited_by_proprietaire_id`) |
| `bail_parties_adresses` | `p_edl_id` | Moradas das partes do bail (preneurs só em bail `location`) — ver [09](09_immeuble_vers_bail.md) |
| `bailleur_payment_methods` | `p_edl_id` | Coordenadas de pagamento do bailleur para o locataire de um bail finalisé |
| `generate_bail_echeances` | `p_edl_id` | Rattrapage idempotente das échéances do bail (o trigger já as gera) |
| `notify_quittance_disponible` | `p_recette_id` | « Prévenir le locataire » — ver [18](18_relances_automatiques.md) |
| `edl_candidats_historique` | `p_immeuble_id`, `p_exclude_edl?` | Candidatos ao « dernier état connu » — ver [19](19_edl_prefill_historique.md) |
| `process_echeances_relances` | — | **service_role/cron**: relances automáticas — ver [18](18_relances_automatiques.md) |

Ambas são chamadas via `supabase.rpc(...)` e retornam linhas compatíveis com
`UsersClient.fromJson`.
