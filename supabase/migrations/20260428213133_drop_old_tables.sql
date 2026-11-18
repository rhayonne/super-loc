
-- Remove tabelas antigas (schema diferente do novo domínio room-rental)
drop table if exists public."Immeubles" cascade;
drop table if exists public.user_client cascade;
