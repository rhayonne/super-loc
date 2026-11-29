-- ① Unicité du téléphone
-- -----------------------
-- Un numéro identifie une personne : deux comptes ne peuvent pas le partager
-- (même règle que l'e-mail, cf. users_client_email_unique_ci).
--
-- Normalisé avant comparaison : « +33 6 12 34 56 78 », « +33-612345678 » et
-- « +33612345678 » sont le MÊME numéro. Sans ça, l'unicité se contournerait
-- avec un espace. Index partiel : les comptes sans téléphone ne se gênent pas
-- entre eux (NULL/'' autorisés en nombre).
--
-- ⚠️ Contrainte d'écriture : elle s'applique aussi à l'inscription (le trigger
-- on_auth_user_created insère la ligne) et à la mise à jour du profil. Le client
-- doit traduire l'erreur 23505 en message lisible — cf. authErrorMessage.
create unique index if not exists users_client_phone_unique
  on public."Users_Client" ((regexp_replace(phone, '[^0-9+]', '', 'g')))
  where phone is not null and btrim(phone) <> '';

-- ② Vérifications d'existence, réservées aux gestionnaires
-- --------------------------------------------------------
-- Le formulaire « Enregistrer un nouveau locataire » veut prévenir AVANT
-- d'envoyer l'invitation. En lecture directe la RLS ne montre que les lignes
-- déjà visibles : la vérification passait donc à côté d'un compte existant et
-- annonçait « libre » à tort. Ces fonctions répondent juste oui/non — jamais la
-- moindre donnée — et sont réservées aux rôles qui créent des locataires
-- (même garde que search_locataires). Un locataire ne peut donc pas s'en servir
-- pour tester si une adresse est inscrite.
create or replace function public.email_exists(p_email text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null
     or public.current_user_role() not in
        ('proprietaire', 'admin_groupe', 'super_admin') then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;
  return exists (
    select 1 from public."Users_Client"
     where lower(email) = lower(btrim(p_email))
  );
end;
$$;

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
  return exists (
    select 1 from public."Users_Client"
     where phone is not null
       and regexp_replace(phone, '[^0-9+]', '', 'g') = v_norm
  );
end;
$$;

revoke execute on function public.email_exists(text) from public, anon;
revoke execute on function public.phone_exists(text) from public, anon;
grant execute on function public.email_exists(text) to authenticated;
grant execute on function public.phone_exists(text) to authenticated;
