# Security Review Log

Registro das auditorias de segurança semanais automatizadas (frontend Flutter, migrations Supabase/RLS, edge functions, dependências).

## 2026-11-30

- Critical: 2, High: 0, Medium: 2, Low: 2
- [CRITICAL] IDOR em `invite-locataire` (modo `resend`) permite a qualquer conta `proprietaire`/`admin_groupe`/`super_admin` resetar a senha e tomar o controle de **qualquer** conta do sistema — supabase/functions/invite-locataire/index.ts:314-347
- [CRITICAL] `list_invited_locataires` (SECURITY DEFINER sem checagem de `auth.uid()` e sem GRANT/REVOKE restrito) expõe nome/e-mail/telefone de locatários de **qualquer** proprietário a quem souber o UUID — supabase/migrations/20260616000018_list_invited_exclude_activated.sql:7-33
