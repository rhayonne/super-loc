-- Identité de la contrepartie d'une demande : servie par une RPC qui FILTRE,
-- au lieu d'une politique RLS qui ouvre la ligne entière.
--
-- Problème corrigé
-- ----------------
-- `users_client_select_demande_counterpart` (migration 20260717141138) donnait à
-- chaque partie d'une demande le droit de lire **toute la ligne** de l'autre.
-- La RLS est row-level : impossible d'y restreindre les colonnes. Deux
-- conséquences :
--   1. les préférences `profile_visibility` n'étaient qu'un filtre d'affichage
--      côté client — le téléphone « masqué » voyageait quand même ;
--   2. n'importe quel compte pouvait créer une demande sur n'importe quelle
--      annonce (`locataire_insert_demande` n'exige que locataire_id = auth.uid())
--      et devenir ainsi « contrepartie » du propriétaire → moissonnage de
--      coordonnées à 20 demandes/heure, sans jamais louer quoi que ce soit.
--
-- Correctif : la politique disparaît, et l'identité de la contrepartie passe
-- **uniquement** par cette fonction, qui applique les préférences côté serveur.
-- Un champ masqué n'est plus renvoyé du tout — ni à l'écran, ni dans la réponse
-- HTTP, ni à qui appellerait l'API à la main.
--
-- Les autres accès croisés restent inchangés et légitimes : le propriétaire lié
-- par un `etat_de_lieux` (contrat réel), l'admin d'entreprise sur ses membres,
-- le super admin, et chacun sur sa propre ligne. Une simple *demande de contact*
-- ne donne plus accès à rien d'autre que le nom.

create or replace function public.demande_counterpart_profiles(
  p_demande_ids bigint[]
)
returns table (
  demande_id bigint,
  user_id    uuid,
  full_name  text,
  age        integer,
  phone      text,
  email      text
)
language sql
stable
security definer
set search_path = public
as $$
  with parties as (
    select
      d.id as demande_id,
      case
        when d.locataire_id = auth.uid() then i.owner_id
        when i.owner_id     = auth.uid() then d.locataire_id
      end as counterpart_id
    from public."Demandes_Contact" d
    left join public."Immeubles" i on i.id = d.immeuble_id
    where d.id = any(p_demande_ids)
      and auth.uid() is not null
      -- Seules les deux parties de la demande. Rien d'autre n'entre ici.
      and auth.uid() in (d.locataire_id, i.owner_id)
  )
  select
    p.demande_id,
    u.id,
    u.full_name,
    case when v.see_age
         then coalesce(extract(year from age(u.date_of_birth))::int, u.age)
    end,
    case when v.see_phone then u.phone end,
    case when v.see_email then u.email end
  from parties p
  join public."Users_Client" u on u.id = p.counterpart_id
  left join public."User_Types_Reference" t on t.id = u.type_user_id
  cross join lateral (
    select
      -- Défauts ASYMÉTRIQUES, identiques à ProfileVisibility.defaultsFor :
      --  · locataire  → tout visible : il a consenti explicitement en écrivant
      --    (le pop-up « Entrer en contact » énumère ce qui sera transmis) ;
      --  · bailleur   → rien : personne ne lui a demandé son accord, donc rien
      --    ne sort par simple omission (RGPD art. 5.1.c et 25.2).
      -- Un type inconnu retombe sur le défaut le plus protecteur.
      coalesce((u.profile_visibility->>'age')::boolean,
               t.code is not distinct from 'locataire') as see_age,
      coalesce((u.profile_visibility->>'phone')::boolean,
               t.code is not distinct from 'locataire') as see_phone,
      coalesce((u.profile_visibility->>'email')::boolean,
               t.code is not distinct from 'locataire') as see_email
  ) v
  where p.counterpart_id is not null;
$$;

revoke execute on function public.demande_counterpart_profiles(bigint[])
  from public, anon;
grant execute on function public.demande_counterpart_profiles(bigint[])
  to authenticated;

-- La lecture croisée « toute la ligne » n'a plus lieu d'être.
drop policy if exists users_client_select_demande_counterpart
  on public."Users_Client";

-- Le prédicat ne servait qu'à cette politique.
drop function if exists public.shares_demande_with(uuid);
