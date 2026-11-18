-- Nom du propriétaire d'une annonce, pour l'afficher dans le pop-up « Entrer en
-- contact » du locataire (avant qu'une demande n'existe → la RLS de
-- Users_Client ne le laisserait pas lire). Ne renvoie que le nom (PII minimale)
-- d'un immeuble actif ; réservé aux utilisateurs authentifiés (il faut être
-- connecté pour contacter).
create or replace function public.annonce_proprietaire_nom(p_immeuble_id bigint)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  select u.full_name
    from public."Immeubles" i
    join public."Users_Client" u on u.id = i.owner_id
   where i.id = p_immeuble_id
     and coalesce(i.is_active, true) = true
$function$;

revoke all on function public.annonce_proprietaire_nom(bigint) from public;
revoke all on function public.annonce_proprietaire_nom(bigint) from anon;
grant execute on function public.annonce_proprietaire_nom(bigint) to authenticated;
