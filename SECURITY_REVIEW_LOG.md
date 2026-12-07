# Security Review Log

Registro semanal da auditoria de segurança automatizada (frontend Flutter, migrations Supabase, edge functions, dependências). Detalhes completos de cada achado ficam na descrição da PR correspondente.

## 2026-12-07

- Critical: 5, High: 1, Medium: 1, Low: 13
- Critical: auto-registro como `super_admin` via metadata do signup — `supabase/migrations/20260504000012_drop_type_client.sql:13-29` (trigger `handle_new_auth_user` confia em `raw_user_meta_data->>'type_code'`, mantido em `20260504000013_active_users.sql:9-44`)
- Critical: flag `active` (aprovação pendente) nunca é verificada por nenhuma policy RLS ou função de papel (`is_super_admin`/`current_user_role`) — `supabase/migrations/20260504000013_active_users.sql`
- Critical: RPC `list_invited_locataires(p_proprietaire_id)` vaza PII (nome/email/telefone de locatários convidados) de qualquer proprietário para qualquer chamador, sem checar `auth.uid()` nem ter `EXECUTE` revogado de `anon`/`public` (IDOR) — `supabase/migrations/20260616000018_list_invited_exclude_activated.sql:7-33`
- Critical: modo `resend` de `invite-locataire` permite que qualquer conta com papel de gestor redefina a senha de **qualquer** usuário e envie o link/senha temporária para um e-mail arbitrário informado pelo chamador (tomada de conta) — `supabase/functions/invite-locataire/index.ts:314-348` (recipient calculado nas linhas 223-233)
- Critical: `requireManager()` não verifica `active`, permitindo que contas auto-registradas/não aprovadas (ou a conta `super_admin` forjada do achado acima) ajam como gestores imediatamente — `supabase/functions/invite-locataire/index.ts:180-199`
- High: `record-signature-audit` confia no campo `role` enviado pelo cliente sem validar que corresponde à relação real do chamador com o EDL (proprietário/locatário), comprometendo a trilha de auditoria legal de assinaturas — `supabase/functions/record-signature-audit/index.ts:36-43,98-107`
