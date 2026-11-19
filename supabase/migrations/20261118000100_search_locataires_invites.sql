-- =============================================================================
-- search_locataires : recherche insensible aux accents / mots, + indicateur
-- « invité, compte non activé »
-- =============================================================================
-- CONTEXTE (test d'utilisabilité 18/11/2026) : la propriétaire invite
-- « Théo Test » ; il apparaît bien dans « Locataires invités », mais dans
-- l'EDL la recherche par NOM ne le trouvait pas.
--
-- DIAGNOSTIC (vérifié en base locale) : l'ensemble « invités par l'appelant »
-- (`invited_by_proprietaire_id = auth.uid()`) EXISTE DÉJÀ dans la version
-- 20261110060000 — « Théo », « Thé » ou « test.usa » le trouvent. Ce qui
-- échouait : `ilike` ne confond pas `é` et `e`. « Theo », « the »… (clavier
-- sans accent, saisie rapide) rendaient 0 ligne. La cause était donc l'accent,
-- pas l'absence du lien « invité par ».
--
-- CE QUE FAIT CETTE MIGRATION (rien d'autre ne change : appelant actif, rôle ∈
-- {proprietaire, admin_groupe, super_admin}, e-mail EXACT pour tout locataire
-- non lié, super admin libre, mêmes liens EDL/preneur/demande/entreprise,
-- minimum 3 caractères, limit 20, EXECUTE retiré à anon/PUBLIC) :
--   1. Comparaison **insensible à la casse ET aux accents** (nom et e-mail),
--      sur le motif comme sur la colonne, via `search_normalize` (translate +
--      lower, sans extension → aucune dépendance sur Coolify/cloud).
--   2. Recherche **par mots** : « test théo » trouve « Théo Test » (chaque mot
--      doit apparaître dans nom + e-mail). Position littérale (`position`) :
--      plus rien à échapper (`%`, `_`, `\`).
--   3. Nouvelle colonne `invitation_en_attente` : vrai seulement si
--      l'appelant EST l'inviteur ET le compte n'est pas encore activé
--      (même prédicat que `list_invited_locataires`). Pour tout autre
--      locataire — notamment trouvé par e-mail exact — c'est `false` : on ne
--      révèle JAMAIS l'état d'activation du compte d'un autre bailleur.
--   Changer le type de retour impose DROP + CREATE (pas `create or replace`) ;
--   les droits sont donc recréés ci-dessous.
--
-- Aucune donnée nouvelle n'est exposée : mêmes colonnes id/nom/e-mail/téléphone/
-- date de création qu'avant, mêmes lignes (ou un sous-ensemble plus large
-- UNIQUEMENT à l'intérieur de l'ensemble déjà lié à l'appelant).
--
-- Appliquer en local :
--   docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261118000100_search_locataires_invites.sql
-- Idempotente (rejouable).
-- =============================================================================

-- Normalisation de recherche : minuscules, sans accents (Latin-1 + œ/æ).
create or replace function public.search_normalize(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = public
as $$
  select translate(
           replace(replace(lower(coalesce(p_text, '')), 'œ', 'oe'), 'æ', 'ae'),
           'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
           'aaaaaaceeeeiiiinooooouuuuyy'
         );
$$;

-- Fonction interne : seul le propriétaire de la fonction (SECURITY DEFINER
-- ci-dessous) l'appelle. Rien n'est exposé à l'API.
revoke all on function public.search_normalize(text) from public, anon, authenticated;

drop function if exists public.search_locataires(text);

create function public.search_locataires(search_query text default ''::text)
returns table(
  id uuid,
  full_name text,
  email text,
  phone text,
  created_at timestamp with time zone,
  invitation_en_attente boolean
)
language sql
stable
security definer
set search_path = public
as $$
  with caller as (
    select uc.id, uc.entreprise_id, utr.code
      from public."Users_Client" uc
      join public."User_Types_Reference" utr on utr.id = uc.type_user_id
     where uc.id = auth.uid()
       and uc.active
       and utr.code in ('proprietaire', 'admin_groupe', 'super_admin')
  ),
  q as (
    select btrim(coalesce(search_query, '')) as s,
           btrim(public.search_normalize(search_query)) as n
  )
  select uc.id, uc.full_name, uc.email, uc.phone, uc.created_at,
         -- Invité PAR l'appelant et compte pas encore activé. Jamais vrai pour
         -- le locataire d'un autre bailleur (anti-fuite d'état).
         coalesce(uc.invited_by_proprietaire_id = c.id
                  and exists (select 1 from auth.users au
                               where au.id = uc.id
                                 and (au.raw_user_meta_data ->> 'needs_completion')
                                     is distinct from 'false'), false) as invitation_en_attente
    from public."Users_Client" uc
    join public."User_Types_Reference" utr on utr.id = uc.type_user_id
   cross join caller c
   cross join q
   where utr.code = 'locataire'
     and (
       -- 1) e-mail exact : aucune fuite, l'appelant connaît déjà l'adresse
       (q.s <> '' and lower(uc.email) = lower(q.s))
       -- 2) super admin : recherche libre
       or (c.code = 'super_admin' and q.s <> ''
           and not exists (
             select 1 from unnest(regexp_split_to_array(q.n, '\s+')) w
              where w <> ''
                and position(w in concat_ws(' ', public.search_normalize(uc.full_name),
                                                 public.search_normalize(uc.email))) = 0))
       -- 3) locataires déjà liés à l'appelant (dont ses INVITÉS)
       or (
         (q.s = '' or (length(q.s) >= 3
                       and not exists (
                         select 1 from unnest(regexp_split_to_array(q.n, '\s+')) w
                          where w <> ''
                            and position(w in concat_ws(' ', public.search_normalize(uc.full_name),
                                                             public.search_normalize(uc.email))) = 0)))
         and (
           uc.invited_by_proprietaire_id = c.id
           or (c.entreprise_id is not null and uc.entreprise_id = c.entreprise_id)
           or exists (select 1 from public.etat_de_lieux e
                       where e.locataire_id = uc.id
                         and (e.proprietaire_id = c.id
                              or (c.entreprise_id is not null and e.entreprise_id = c.entreprise_id)))
           or exists (select 1 from public.etat_de_lieux_preneurs pr
                        join public.etat_de_lieux e on e.id = pr.etat_de_lieux_id
                       where pr.locataire_id = uc.id
                         and (e.proprietaire_id = c.id
                              or (c.entreprise_id is not null and e.entreprise_id = c.entreprise_id)))
           or exists (select 1 from public."Demandes_Contact" d
                        join public."Immeubles" i on i.id = d.immeuble_id
                       where d.locataire_id = uc.id
                         and (i.owner_id = c.id
                              or (c.entreprise_id is not null and i.entreprise_id = c.entreprise_id)))
         )
       )
     )
   order by uc.full_name asc nulls last
   limit 20;
$$;

revoke all on function public.search_locataires(text) from public, anon;
grant execute on function public.search_locataires(text) to authenticated;

notify pgrst, 'reload schema';
