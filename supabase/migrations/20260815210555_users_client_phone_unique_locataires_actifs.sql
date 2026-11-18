-- Unicité du téléphone : restreinte aux LOCATAIRES ACTIFS
-- ========================================================
--
-- L'index global posé le 15/08 était trop large pour ce produit :
--
--   · `Entreprises` n'a pas de colonne téléphone — il n'existe pas de « numéro
--     de la société » : chaque membre porte le sien dans `Users_Client.phone`.
--     Une agence qui met le standard sur ses N propriétaires ne pouvait donc
--     créer que le premier (la création passe par invite-locataire → trigger
--     handle_new_auth_user → insert dans Users_Client).
--   · Un couple / des colocataires partageant un mobile étaient bloqués pareil.
--   · Un compte DÉSACTIVÉ continuait de réserver le numéro.
--
-- Or la règle était déjà voulue là où elle a du sens : le dialogue
-- « Enregistrer un nouveau locataire » refusait déjà un téléphone en double.
-- On garde donc l'intention, en la restreignant : un numéro n'identifie une
-- personne QUE parmi les locataires, et seulement tant que le compte est actif.
--
-- Pourquoi un trigger et non un index partiel : le prédicat devrait contenir
-- `type_user_id = <id du locataire>`, or un prédicat d'index n'accepte pas de
-- sous-requête → il faudrait figer l'id en dur, précisément ce que le projet a
-- retiré ailleurs (cf. « plus de id hardcodé » dans search_locataires). Le
-- trigger résout le type par `code` et, en prime, renvoie un message lisible en
-- français au lieu d'un 23505 brut. La course entre deux insertions simultanées
-- est théorique à cette échelle ; si une garantie dure devient nécessaire, on
-- ajoutera une colonne générée + index partiel.

drop index if exists public.users_client_phone_unique;

create or replace function public.users_client_phone_unique_locataire()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_norm         text;
  v_est_locataire boolean;
  v_conflit      uuid;
begin
  -- Même normalisation que phone_exists : « +33 6 12 » = « +33612 ». Sans ça,
  -- un simple espace contournerait la règle.
  v_norm := regexp_replace(coalesce(new.phone, ''), '[^0-9+]', '', 'g');

  -- Rien à vérifier : pas de numéro, ou compte inactif (un compte désactivé
  -- libère son numéro — décision produit du 15/08).
  if v_norm = '' or not coalesce(new.active, true) then
    return new;
  end if;

  select (t.code = 'locataire')
    into v_est_locataire
    from public."User_Types_Reference" t
   where t.id = new.type_user_id;

  -- Bailleurs (proprietaire / admin_groupe / super_admin) : non concernés.
  -- C'est ce qui permet à une agence de partager le numéro du standard.
  if not coalesce(v_est_locataire, false) then
    return new;
  end if;

  select u.id
    into v_conflit
    from public."Users_Client" u
    join public."User_Types_Reference" t on t.id = u.type_user_id
   where u.id <> new.id
     and u.active
     and t.code = 'locataire'
     and u.phone is not null
     and regexp_replace(u.phone, '[^0-9+]', '', 'g') = v_norm
   limit 1;

  if v_conflit is not null then
    raise exception
      'Ce numéro de téléphone est déjà utilisé par un autre compte locataire.'
      using errcode = '23505',
            constraint = 'users_client_phone_unique_locataire';
  end if;

  return new;
end;
$$;

revoke execute on function public.users_client_phone_unique_locataire()
  from public, anon, authenticated;

drop trigger if exists trg_users_client_phone_unique_locataire
  on public."Users_Client";

create trigger trg_users_client_phone_unique_locataire
  before insert or update of phone, type_user_id, active
  on public."Users_Client"
  for each row
  execute function public.users_client_phone_unique_locataire();

-- Index au service du trigger et de phone_exists (recherche par numéro
-- normalisé sur les locataires actifs). Non unique : c'est le trigger qui
-- arbitre, l'index n'est là que pour la vitesse.
create index if not exists users_client_phone_norm_idx
  on public."Users_Client" ((regexp_replace(phone, '[^0-9+]', '', 'g')))
  where phone is not null and active;

-- phone_exists doit refléter la MÊME règle, sinon le dialogue du EDL refuserait
-- un numéro devenu permis (celui d'un propriétaire, par exemple).
create or replace function public.phone_exists(p_phone text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_norm text := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
begin
  if auth.uid() is null
     or public.current_user_role() not in
        ('proprietaire', 'admin_groupe', 'super_admin') then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;
  if v_norm = '' then return false; end if;
  -- « Déjà pris » = déjà pris par un LOCATAIRE ACTIF (le seul cas qui bloque).
  return exists (
    select 1
      from public."Users_Client" u
      join public."User_Types_Reference" t on t.id = u.type_user_id
     where u.active
       and t.code = 'locataire'
       and u.phone is not null
       and regexp_replace(u.phone, '[^0-9+]', '', 'g') = v_norm
  );
end;
$$;

revoke execute on function public.phone_exists(text) from public, anon;
grant execute on function public.phone_exists(text) to authenticated;
