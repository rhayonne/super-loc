-- ============================================================================
-- Paridade final com o prod (projeto eyrjmgmaqefhytschwkn), sem dados.
-- Correções que não têm fonte no histórico de migrations nem em
-- migrations_legacy/ — reconstruídas a partir do catálogo do prod
-- (pg_get_functiondef, pg_proc.proacl, pg_policies, storage.buckets).
-- Idempotente: pode ser reaplicada.
-- ============================================================================

-- ── 1. list_invited_locataires : versão do prod (guarda auth + janela 20 dias)
CREATE OR REPLACE FUNCTION public.list_invited_locataires(p_proprietaire_id uuid)
 RETURNS TABLE(id uuid, full_name text, email text, phone text, created_at timestamp with time zone, invitation_email_sent boolean, invitation_sent_at timestamp with time zone)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT
    uc.id, uc.full_name, uc.email, uc.phone, uc.created_at,
    uc.invitation_email_sent, uc.invitation_sent_at
  FROM "Users_Client" uc
  WHERE uc.invited_by_proprietaire_id = p_proprietaire_id
  AND auth.uid() IS NOT NULL
  AND (p_proprietaire_id = auth.uid() OR public.is_super_admin())
  AND (
    uc.invitation_sent_at IS NULL
    OR uc.invitation_sent_at >= NOW() - INTERVAL '20 days'
  )
  AND EXISTS (
    SELECT 1 FROM auth.users au
    WHERE au.id = uc.id
      AND (au.raw_user_meta_data ->> 'needs_completion') IS DISTINCT FROM 'false'
  )
  ORDER BY uc.created_at DESC;
$function$;

-- ── 2. RPC com PII / criação de notificação : EXECUTE só para authenticated
--       (revogado de PUBLIC e anon, como no prod).
REVOKE ALL ON FUNCTION public.list_invited_locataires(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_invited_locataires(uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.notify_edl_proprietaire(bigint, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notify_edl_proprietaire(bigint, text, text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.notify_edl_locataire(integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notify_edl_locataire(integer, text, text, text) TO authenticated, service_role;

-- ── 3. Storage : bucket público `photos` (20 MB, só imagens, sem listing)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 20971520,
        array['image/jpeg','image/jpg','image/png','image/gif','image/webp'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- O listing do bucket público foi fechado no prod (URLs diretas continuam a servir).
drop policy if exists photos_public_read on storage.objects;

-- ── 4. Storage : bucket privado `documents` (assinaturas + fotos de EDL)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, null, null)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists documents_edl_select on storage.objects;
create policy documents_edl_select on storage.objects
  for select to authenticated
  using ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'etat_de_lieux'::text)
     and public.can_access_edl(((storage.foldername(name))[2])::bigint));

drop policy if exists documents_edl_insert on storage.objects;
create policy documents_edl_insert on storage.objects
  for insert to authenticated
  with check ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'etat_de_lieux'::text)
     and public.can_access_edl(((storage.foldername(name))[2])::bigint));

drop policy if exists documents_edl_update on storage.objects;
create policy documents_edl_update on storage.objects
  for update to authenticated
  using ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'etat_de_lieux'::text)
     and public.can_access_edl(((storage.foldername(name))[2])::bigint));

drop policy if exists documents_edl_delete on storage.objects;
create policy documents_edl_delete on storage.objects
  for delete to authenticated
  using ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'etat_de_lieux'::text)
     and public.can_access_edl(((storage.foldername(name))[2])::bigint));

drop policy if exists documents_sig_all on storage.objects;
create policy documents_sig_all on storage.objects
  for all to authenticated
  using ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'signatures'::text)
     and ((storage.foldername(name))[2] = (auth.uid())::text))
  with check ((bucket_id = 'documents'::text)
     and ((storage.foldername(name))[1] = 'signatures'::text)
     and ((storage.foldername(name))[2] = (auth.uid())::text));

-- ── 5. Extensões presentes no prod (ativadas pelo painel « Query Performance /
--       Index Advisor »). Não são usadas pela app; criadas só se disponíveis na
--       imagem Postgres (para não quebrar um self-hosted que não as tenha).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'hypopg') THEN
    CREATE EXTENSION IF NOT EXISTS hypopg WITH SCHEMA extensions;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'index_advisor') THEN
    CREATE EXTENSION IF NOT EXISTS index_advisor WITH SCHEMA extensions;
  END IF;
END $$;
