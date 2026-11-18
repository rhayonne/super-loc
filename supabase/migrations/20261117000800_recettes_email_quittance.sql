-- =============================================================================
-- W4-3 (suite) — E-mail « Votre quittance / reçu est disponible » : anti-spam
-- =============================================================================
-- Contexte : l'edge function `send-quittance` envoie au locataire un e-mail
-- (sans montant ni coordonnée bancaire) quand le bailleur clique « Prévenir le
-- locataire ». Règle anti-spam : UN envoi par ligne `Recettes` et PAR TYPE de
-- document (quittance / reçu partiel / reçu de dépôt) toutes les 24 h.
--
-- CONTENU
--   A. `Recettes_Email_Quittance` : dernier envoi par (recette, type de doc).
--      RLS activée SANS politique → illisible/inscriptible par `anon` et
--      `authenticated` ; seule la service role (edge function) y accède.
--   B. `claim_quittance_email(recette, doc_type)` : « réserve » atomiquement
--      l'envoi (insert, ou update si le dernier envoi date de ≥ 24 h) ; renvoie
--      false si un envoi a déjà eu lieu dans les dernières 24 h. Atomique :
--      deux clics simultanés ne produisent qu'un seul e-mail.
--   C. `release_quittance_email(recette, doc_type)` : annule la réservation
--      quand l'envoi SMTP a échoué (le bailleur peut réessayer tout de suite).
--   B/C ne sont exécutables que par `service_role`.
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 \
--     -v ON_ERROR_STOP=1 < supabase/migrations/20261117000800_recettes_email_quittance.sql
-- =============================================================================

create table if not exists public."Recettes_Email_Quittance" (
  recette_id   bigint      not null references public."Recettes"(id) on delete cascade,
  doc_type     text        not null
    check (doc_type in ('quittance', 'recu', 'depot')),
  last_sent_at timestamptz not null default now(),
  primary key (recette_id, doc_type)
);

alter table public."Recettes_Email_Quittance" enable row level security;
-- Aucune politique : accès réservé à la service role (qui contourne la RLS).
revoke all on public."Recettes_Email_Quittance" from public, anon, authenticated;

create or replace function public.claim_quittance_email(
  p_recette_id bigint,
  p_doc_type   text
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ok boolean;
begin
  insert into public."Recettes_Email_Quittance" as q (recette_id, doc_type, last_sent_at)
  values (p_recette_id, p_doc_type, now())
  on conflict (recette_id, doc_type) do update
    set last_sent_at = now()
    where q.last_sent_at <= now() - interval '24 hours'
  returning true into v_ok;
  return coalesce(v_ok, false);
end;
$$;

create or replace function public.release_quittance_email(
  p_recette_id bigint,
  p_doc_type   text
) returns void
language sql
security definer
set search_path = public
as $$
  delete from public."Recettes_Email_Quittance"
   where recette_id = p_recette_id and doc_type = p_doc_type;
$$;

revoke all on function public.claim_quittance_email(bigint, text) from public, anon, authenticated;
revoke all on function public.release_quittance_email(bigint, text) from public, anon, authenticated;
grant execute on function public.claim_quittance_email(bigint, text) to service_role;
grant execute on function public.release_quittance_email(bigint, text) to service_role;

notify pgrst, 'reload schema';
