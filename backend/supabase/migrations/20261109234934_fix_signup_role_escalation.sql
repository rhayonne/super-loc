-- 🔒 SÉCURITÉ (critique) — escalade de privilèges à l'inscription publique.
--
-- Constat (10/11/2026, reproduit sur le Supabase local, schéma identique au prod) :
-- `handle_new_auth_user()` prenait `raw_user_meta_data->>'type_code'` tel quel.
-- Ces métadonnées viennent du client lors d'un `auth.signUp` PUBLIC (clé anon),
-- et `guard_roles_privilegies()` laisse tout passer quand `auth.uid()` est nul —
-- ce qui est le cas pendant l'inscription (GoTrue n'a pas de JWT utilisateur).
-- Résultat : `signUp(data: {type_code: 'super_admin'})` créait un compte
-- super admin ACTIF (idem admin_systeme / admin_groupe).
--
-- Correctif : seuls `locataire` et `proprietaire` peuvent être choisis via les
-- métadonnées (ce sont les seuls que l'app envoie : pages d'inscription +
-- edge function `invite-locataire`). Toute autre valeur → `locataire`.
-- Les rôles d'administration restent attribués après coup par un UPDATE
-- (`UserManagementDatasource.updateUserType`, `EntreprisesDatasource`,
-- service role) — chemins protégés par les gardes existantes.
-- Le reste de la fonction est inchangé.

create or replace function public.handle_new_auth_user()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_type_code text;
  v_type_id   bigint;
  v_active    boolean;
begin
  v_type_code := coalesce(new.raw_user_meta_data ->> 'type_code', 'locataire');

  -- Jamais un rôle d'administration depuis des métadonnées fournies par le client.
  if v_type_code not in ('locataire', 'proprietaire') then
    v_type_code := 'locataire';
  end if;

  select id into v_type_id
  from public."User_Types_Reference"
  where code = v_type_code;

  if v_type_id is null then
    select id into v_type_id
    from public."User_Types_Reference"
    where code = 'locataire';
    v_type_code := 'locataire';
  end if;

  -- Proprietaire aguarda ativação; os demais são ativos imediatamente.
  v_active := (v_type_code <> 'proprietaire');

  insert into public."Users_Client" (id, email, full_name, phone, age, date_of_birth, type_user_id, active)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'phone',
    (new.raw_user_meta_data ->> 'age')::int,
    (new.raw_user_meta_data ->> 'date_of_birth')::date,
    v_type_id,
    v_active
  )
  on conflict (id) do update set
    email         = excluded.email,
    full_name     = coalesce(excluded.full_name, public."Users_Client".full_name),
    phone         = coalesce(excluded.phone, public."Users_Client".phone),
    age           = coalesce(excluded.age, public."Users_Client".age),
    date_of_birth = coalesce(excluded.date_of_birth, public."Users_Client".date_of_birth);

  return new;
end;
$function$;
