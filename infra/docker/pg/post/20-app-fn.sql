-- E4 — schema privado app_fn: operacoes de "servico" das 10 funcoes portadas (antes: service_role das edge functions).
-- Roda como `postgres` depois de 10-app-auth.sql (`scripts/pg/apply_post.sh`). IDEMPOTENTE. SO do ambiente B
-- (o papel app_api nao existe no Supabase); NAO e uma migration do Supabase.
--
-- DECISAO (docs/infra/BACKEND_SPRING.md § 9): o backend NAO recebe `service_role` (BYPASSRLS + DML em tudo).
--   * Leituras "com os direitos do chamador": app_api e MEMBRO de `authenticated` (SET, sem INHERIT). O backend faz
--     `SET LOCAL ROLE authenticated` + `set_config('request.jwt.claims', ..., true)` dentro de uma transacao
--     READ ONLY — a mesma mecanica do PostgREST (contrato § 3.2); a RLS decide.
--   * Operacoes de servico (ler o perfil de OUTRO usuario, gravar logs, marcar convite...): SO atraves das funcoes
--     SECURITY DEFINER abaixo — uma operacao por funcao, `search_path = ''`, EXECUTE so para app_api. O dono
--     (`app_fn_owner`, NOLOGIN) recebe privilegios de coluna/tabela minimos; app_api continua SEM DML.
--   * Estas funcoes sao chamadas SEM claims na sessao: os triggers de guarda confiam em `auth.uid() IS NULL`.

-- 0. Papeis ---------------------------------------------------------------------------------------------------
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'app_fn_owner') then
    create role app_fn_owner nologin noinherit bypassrls;
  end if;
end $$;
-- app_api pode TROCAR para `authenticated` (leitura com RLS), sem herdar os privilegios dele.
grant authenticated to app_api with inherit false, set true;

create schema if not exists app_fn authorization app_fn_owner;
revoke all on schema app_fn from public;
grant usage on schema app_fn to app_api;

-- 1. Privilegios MINIMOS do dono das funcoes (menor privilegio por coluna/tabela) -------------------------------
grant usage on schema public to app_fn_owner;
grant select (id, email, full_name, phone, active, entreprise_id, type_user_id, invited_by_proprietaire_id, created_at)
  on public."Users_Client" to app_fn_owner;
grant update (invited_by_proprietaire_id, invitation_email_sent, invitation_sent_at) on public."Users_Client" to app_fn_owner;
grant select (id, code) on public."User_Types_Reference" to app_fn_owner;
grant select on public.etat_de_lieux to app_fn_owner;
grant select (etat_de_lieux_id, locataire_id) on public.etat_de_lieux_preneurs to app_fn_owner;
grant select (id, name, address) on public."Immeubles" to app_fn_owner;
grant select (id, room_name) on public."Chambres" to app_fn_owner;
grant select (id, etat_de_lieux_id) on public."Recettes" to app_fn_owner;
grant select (id, owner_id, locataire_id, etat_de_lieux_id, immeuble_id, chambre_id, montant, montant_recu, statut,
              sens, notes, date_echeance) on public."Recettes" to app_fn_owner;
grant select on public."Visites" to app_fn_owner;
grant update (notified_at) on public."Visites" to app_fn_owner;
grant select (email_nouveaux_comptes, email_support) on public."Platform_Settings" to app_fn_owner;
grant insert on public.connection_logs to app_fn_owner;
grant usage on sequence public.connection_logs_id_seq to app_fn_owner;
grant insert on public.signature_audit to app_fn_owner;

-- 2. Funcoes ----------------------------------------------------------------------------------------------------

-- Perfil de varios usuarios (id, e-mail, nome, tipo, entreprise...). 0 linhas = ids desconhecidos.
create or replace function app_fn.profiles_get(p_ids uuid[])
returns table (o_id uuid, o_email text, o_full_name text, o_phone text, o_active boolean, o_entreprise_id bigint,
               o_type_code text, o_invited_by uuid, o_created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select u.id, u.email, u.full_name, u.phone, coalesce(u.active, false), u.entreprise_id, t.code,
         u.invited_by_proprietaire_id, u.created_at
    from public."Users_Client" u
    left join public."User_Types_Reference" t on t.id = u.type_user_id
   where u.id = any (p_ids) $$;

-- Perfil por e-mail (notify-proprietaire: a conta recem-criada). Comparacao sem caixa.
create or replace function app_fn.profile_by_email(p_email text)
returns table (o_id uuid, o_email text, o_full_name text, o_phone text, o_active boolean, o_entreprise_id bigint,
               o_type_code text, o_invited_by uuid, o_created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select u.id, u.email, u.full_name, u.phone, coalesce(u.active, false), u.entreprise_id, t.code,
         u.invited_by_proprietaire_id, u.created_at
    from public."Users_Client" u
    left join public."User_Types_Reference" t on t.id = u.type_user_id
   where lower(u.email) = lower(btrim(p_email))
   limit 1 $$;

-- Contexto de um EDL para e-mails e auditoria. Os campos *_text reproduzem o formato que o PostgREST devolvia
-- (to_jsonb), base da impressao digital (hash) de record-signature-audit.
create or replace function app_fn.edl_context(p_edl bigint)
returns table (o_id bigint, o_type_edl text, o_partie text, o_type_bail text, o_proprietaire_id uuid,
               o_locataire_id uuid, o_entreprise_id bigint, o_date_etat_lieux text, o_date_debut_bail text,
               o_montant text, o_proprietaire_signature_url text, o_locataire_signature_url text,
               o_proprietaire_signed_at text, o_locataire_signed_at text,
               o_bail_prop_signed boolean, o_bail_loc_signed boolean,
               o_owner_email text, o_owner_full_name text, o_immeuble_name text, o_chambre_name text,
               o_tenant_ids uuid[], o_nb_echeances integer)
language sql stable security definer set search_path = '' as $$
  select e.id, e.type_edl, e.partie, e.type_bail, e.proprietaire_id, e.locataire_id, e.entreprise_id,
         to_jsonb(e) ->> 'date_etat_lieux', to_jsonb(e) ->> 'date_debut_bail', to_jsonb(e) ->> 'montant',
         e.proprietaire_signature_url, e.locataire_signature_url,
         to_jsonb(e) ->> 'proprietaire_signed_at', to_jsonb(e) ->> 'locataire_signed_at',
         e.bail_proprietaire_signature_url is not null and e.bail_proprietaire_signature_url <> '',
         e.bail_locataire_signature_url is not null and e.bail_locataire_signature_url <> '',
         o.email, o.full_name, i.name, c.room_name,
         case when e.partie = 'commune'
              then coalesce((select array_agg(p.locataire_id) from public.etat_de_lieux_preneurs p
                              where p.etat_de_lieux_id = e.id and p.locataire_id is not null), '{}'::uuid[])
              when e.locataire_id is not null then array[e.locataire_id]
              else '{}'::uuid[] end,
         (select count(*)::int from public."Recettes" r where r.etat_de_lieux_id = e.id)
    from public.etat_de_lieux e
    left join public."Users_Client" o on o.id = e.proprietaire_id
    left join public."Immeubles" i on i.id = e.immeuble_id
    left join public."Chambres" c on c.id = e.chambre_id
   where e.id = p_edl $$;

create or replace function app_fn.edl_is_preneur(p_edl bigint, p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.etat_de_lieux_preneurs p where p.etat_de_lieux_id = p_edl and p.locataire_id = p_user) $$;

-- Nº de EDL em nome do locataire (delete-account / anular convite: recusa se houver contrato).
create or replace function app_fn.edl_count_for_tenant(p_user uuid)
returns bigint language sql stable security definer set search_path = '' as $$
  select count(*) from public.etat_de_lieux where locataire_id = p_user $$;

-- Rendez-vous (notify-rendezvous).
create or replace function app_fn.visite_context(p_id bigint)
returns table (o_owner_id uuid, o_type_visite text, o_nom_visiteur text, o_invite_email text, o_invite_nom text,
               o_locataire_email text, o_owner_full_name text, o_immeuble_name text, o_immeuble_address text,
               o_heure_debut timestamptz, o_heure_fin timestamptz, o_notes text)
language sql stable security definer set search_path = '' as $$
  select v.owner_id, v.type_visite, v.nom_visiteur, v.invite_email, v.invite_nom, l.email, o.full_name,
         i.name, i.address, v.heure_debut, v.heure_fin, v.notes
    from public."Visites" v
    left join public."Users_Client" l on l.id = v.locataire_id
    left join public."Users_Client" o on o.id = v.owner_id
    left join public."Immeubles" i on i.id = v.immeuble_id
   where v.id = p_id $$;

create or replace function app_fn.visite_mark_notified(p_id bigint)
returns void language sql security definer set search_path = '' as $$
  update public."Visites" set notified_at = now() where id = p_id $$;

-- Linha de Recettes (send-quittance). Nenhum IBAN: so o que o e-mail precisa (e nem o montante vai ao e-mail).
create or replace function app_fn.recette_context(p_id bigint)
returns table (o_owner_id uuid, o_locataire_id uuid, o_edl_id bigint, o_sens text, o_notes text, o_statut text,
               o_montant numeric, o_montant_recu numeric, o_date_echeance date, o_immeuble_name text,
               o_chambre_name text, o_owner_full_name text, o_tenant_ids uuid[])
language sql stable security definer set search_path = '' as $$
  select r.owner_id, r.locataire_id, r.etat_de_lieux_id, r.sens, r.notes, r.statut, r.montant, r.montant_recu,
         r.date_echeance, i.name, c.room_name, o.full_name,
         case when r.locataire_id is not null then array[r.locataire_id]
              when r.etat_de_lieux_id is not null
              then coalesce((select array_agg(p.locataire_id) from public.etat_de_lieux_preneurs p
                              where p.etat_de_lieux_id = r.etat_de_lieux_id and p.locataire_id is not null), '{}'::uuid[])
              else '{}'::uuid[] end
    from public."Recettes" r
    left join public."Immeubles" i on i.id = r.immeuble_id
    left join public."Chambres" c on c.id = r.chambre_id
    left join public."Users_Client" o on o.id = r.owner_id
   where r.id = p_id $$;

-- Registro de conexao (log-connection): nome/tipo lidos DAQUI (do perfil), nunca do corpo da requisicao.
create or replace function app_fn.connection_log_write(p_user uuid, p_email text, p_ip text, p_ua text, p_device text,
                                                       p_browser text, p_timezone text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_name text; v_type text;
begin
  select u.full_name, t.code into v_name, v_type
    from public."Users_Client" u left join public."User_Types_Reference" t on t.id = u.type_user_id
   where u.id = p_user;
  insert into public.connection_logs (user_id, user_email, user_name, user_type, ip_address, user_agent, device, browser, timezone)
  values (p_user, p_email, coalesce(v_name, p_email, ''), coalesce(v_type, ''), left(p_ip, 64), left(p_ua, 500),
          left(p_device, 40), left(p_browser, 40), left(p_timezone, 64));
end $$;

-- Prova de assinatura (record-signature-audit): journal imutavel (so INSERT).
create or replace function app_fn.signature_audit_write(p_edl bigint, p_document_type text, p_role text, p_signer uuid,
                                                        p_signer_email text, p_hash text, p_ip text, p_ua text)
returns void language sql security definer set search_path = '' as $$
  insert into public.signature_audit (etat_de_lieux_id, document_type, role, signer_id, signer_email, document_hash,
                                      ip_address, user_agent)
  values (p_edl, p_document_type, p_role, p_signer, p_signer_email, p_hash, left(p_ip, 64), left(p_ua, 500)) $$;

-- Convite (invite-locataire): quem convidou e o carimbo do e-mail enviado.
create or replace function app_fn.invitation_set_inviter(p_user uuid, p_inviter uuid)
returns void language sql security definer set search_path = '' as $$
  update public."Users_Client" set invited_by_proprietaire_id = p_inviter where id = p_user $$;

create or replace function app_fn.invitation_mark_sent(p_user uuid)
returns void language sql security definer set search_path = '' as $$
  update public."Users_Client" set invitation_email_sent = true, invitation_sent_at = now() where id = p_user $$;

-- Configuracoes da plataforma (e-mails de administracao) e destinatario de ultimo recurso.
create or replace function app_fn.platform_emails()
returns table (o_new_accounts text, o_support text)
language sql stable security definer set search_path = '' as $$
  select email_nouveaux_comptes, email_support from public."Platform_Settings" limit 1 $$;

create or replace function app_fn.super_admin_email()
returns text language sql stable security definer set search_path = '' as $$
  select u.email from public."Users_Client" u join public."User_Types_Reference" t on t.id = u.type_user_id
   where t.code = 'super_admin' and u.active is true and u.email like '%@%' order by u.created_at limit 1 $$;

-- 3. Donos e execucao -----------------------------------------------------------------------------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'app_fn'::regnamespace loop
    execute format('alter function %s owner to app_fn_owner', f.sig);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
    execute format('grant execute on function %s to app_api', f.sig);
  end loop;
end $$;
alter default privileges for role app_fn_owner revoke execute on functions from public;

-- Anti-spam de send-quittance: as duas funcoes ja existem (migration `recettes_email_quittance`, EXECUTE so
-- service_role). app_api recebe EXECUTE apenas NELAS (nao ha `service_role`).
grant execute on function public.claim_quittance_email(bigint, text) to app_api;
grant execute on function public.release_quittance_email(bigint, text) to app_api;
