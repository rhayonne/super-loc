-- Correctif : `v_manques || 'texte'` faisait interpréter la chaîne comme un
-- littéral de tableau (« malformed array literal »). Comme le trigger est
-- BEFORE INSERT sur `Users_Client`, l'exception remontait jusqu'à
-- `handle_new_auth_user` et **faisait échouer l'inscription entière** dès que
-- l'une des adresses manquait. On construit donc le tableau avec `array[]`.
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
  v_manques text[] := array[]::text[];
begin
  select code into v_code
  from public."User_Types_Reference"
  where id = new.type_user_id;

  if v_code is distinct from 'proprietaire' then return new; end if;
  if new.active then return new; end if;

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
    v_manques := v_manques || array['réception des demandes']::text[];
  end if;
  if v_support is null then
    v_manques := v_manques || array['support']::text[];
  end if;

  if cardinality(v_manques) > 0 then
    v_corps := v_corps
      || E'\n\n⚠️ **Aucun e-mail n''a été envoyé à cette personne.** '
      || 'Adresse manquante : ' || array_to_string(v_manques, ', ')
      || '. Renseignez-la dans « Configuration → Emails administration », '
      || 'puis prévenez l''intéressé depuis sa fiche '
      || '(« Envoyer l''e-mail d''activation »).';
  end if;

  -- Une notification ne doit jamais empêcher une inscription : si quoi que ce
  -- soit échoue ici, on laisse le compte se créer.
  begin
    insert into public."Notifications"
      (proprietaire_id, recipient_id, type, title, body, is_read)
    select new.id, a.id, 'nouveau_proprietaire',
           'Nouvelle demande de compte propriétaire', v_corps, false
    from public."Users_Client" a
    join public."User_Types_Reference" t on t.id = a.type_user_id
    where t.code = 'super_admin' and a.active;
  exception when others then
    raise warning 'notify_super_admins_nouveau_proprietaire: %', sqlerrm;
  end;

  return new;
end;
$$;
