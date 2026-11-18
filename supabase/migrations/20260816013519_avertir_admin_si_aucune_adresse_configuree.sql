-- =============================================================================
-- Prévenir l'administrateur quand l'inscrit n'a PAS pu être averti.
-- -----------------------------------------------------------------------------
-- Le compte se crée toujours ; ce qui peut manquer, c'est l'adresse par
-- laquelle la plateforme informe l'intéressé et reçoit les demandes
-- (« Configuration → Emails administration »). Sans avertissement, un
-- administrateur voit la notification, active le compte, et croit que la
-- personne a été prévenue — alors qu'aucun e-mail n'est parti.
-- On l'écrit donc **dans le corps de la notification**, au moment où le doute
-- se pose.
-- =============================================================================
create or replace function public.notify_super_admins_nouveau_proprietaire()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_code    text;
  v_nom     text;
  v_corps   text;
  v_compte  text;
  v_support text;
  v_manques text[] := '{}';
begin
  select code into v_code
  from public."User_Types_Reference"
  where id = new.type_user_id;

  if v_code is distinct from 'proprietaire' then return new; end if;
  if new.active then return new; end if;

  -- Le nom vient de l'inscrit et le corps est rendu en Markdown : on échappe
  -- les caractères actifs, sinon « [cliquez ici](http://malveillant) »
  -- deviendrait un lien dans la boîte de l'administrateur.
  v_nom := regexp_replace(
    coalesce(nullif(trim(new.full_name), ''), new.email, 'Un utilisateur'),
    '([][\\`*_(){}#+.!>-])', E'\\\\\\1', 'g'
  );

  v_corps := v_nom || ' vient de s''inscrire et attend l''activation de son '
                   || 'compte. Ouvrez « Utilisateurs » pour l''activer.';

  select nullif(trim(coalesce(email_nouveaux_comptes, '')), ''),
         nullif(trim(coalesce(email_support, '')), '')
    into v_compte, v_support
  from public."Platform_Settings"
  limit 1;

  if v_compte is null then
    v_manques := v_manques || 'réception des demandes';
  end if;
  if v_support is null then
    v_manques := v_manques || 'support';
  end if;

  if array_length(v_manques, 1) is not null then
    v_corps := v_corps
      || E'\n\n⚠️ **Aucun e-mail n''a été envoyé à cette personne.** '
      || 'Adresse manquante : ' || array_to_string(v_manques, ', ')
      || '. Renseignez-la dans « Configuration → Emails administration », '
      || 'puis prévenez l''intéressé depuis sa fiche '
      || '(« Envoyer l''e-mail d''activation »).';
  end if;

  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, is_read)
  select new.id, a.id, 'nouveau_proprietaire',
         'Nouvelle demande de compte propriétaire', v_corps, false
  from public."Users_Client" a
  join public."User_Types_Reference" t on t.id = a.type_user_id
  where t.code = 'super_admin' and a.active;

  return new;
end;
$$;
