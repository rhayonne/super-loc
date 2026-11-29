-- =============================================================================
-- Prévenir les super admins qu'un compte propriétaire attend son activation.
-- -----------------------------------------------------------------------------
-- Un propriétaire qui s'inscrit arrive **inactif** (`handle_new_auth_user` met
-- `active = false` pour ce seul type) : c'est la porte du modèle payant. Mais
-- jusqu'ici **personne n'était prévenu** — la seule alerte était un e-mail via
-- `notify-proprietaire`, qui utilisait un `RESEND_API_KEY` jamais renseigné.
-- Résultat : le candidat attendait sur l'écran « votre compte sera activé »,
-- et l'administrateur ne le savait que s'il pensait à ouvrir « Utilisateurs ».
--
-- On passe donc par le système de notifications déjà en place. **Trigger** et
-- non appel côté client : la notification ne dépend alors ni du navigateur, ni
-- d'une edge function, ni d'un secret — quelle que soit la voie d'inscription,
-- la ligne est créée dans la même transaction que le compte.
-- =============================================================================
create or replace function public.notify_super_admins_nouveau_proprietaire()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text;
  v_nom  text;
begin
  select code into v_code
  from public."User_Types_Reference"
  where id = new.type_user_id;

  -- Seuls les propriétaires passent par une validation.
  if v_code is distinct from 'proprietaire' then return new; end if;
  -- Déjà actif (création par un admin, migration…) : rien à valider.
  if new.active then return new; end if;

  -- Le nom est saisi par l'inscrit et le corps est rendu en **Markdown** côté
  -- app : on échappe les caractères actifs, sinon un nom comme
  -- « [cliquez ici](http://malveillant) » deviendrait un lien cliquable dans
  -- la boîte de l'administrateur.
  v_nom := regexp_replace(
    coalesce(nullif(trim(new.full_name), ''), new.email, 'Un utilisateur'),
    '([][\\`*_(){}#+.!>-])', E'\\\\\\1', 'g'
  );

  insert into public."Notifications"
    (proprietaire_id, recipient_id, type, title, body, is_read)
  select
    new.id,
    a.id,
    'nouveau_proprietaire',
    'Nouvelle demande de compte propriétaire',
    v_nom || ' vient de s''inscrire et attend l''activation de son compte. '
          || 'Ouvrez « Utilisateurs » pour l''activer.',
    false
  from public."Users_Client" a
  join public."User_Types_Reference" t on t.id = a.type_user_id
  where t.code = 'super_admin'
    and a.active;

  return new;
end;
$$;

drop trigger if exists trg_notify_super_admins_nouveau_proprietaire
  on public."Users_Client";
create trigger trg_notify_super_admins_nouveau_proprietaire
  after insert on public."Users_Client"
  for each row
  execute function public.notify_super_admins_nouveau_proprietaire();
