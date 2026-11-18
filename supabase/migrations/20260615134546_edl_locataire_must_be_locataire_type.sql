-- Garante que só um utilizador de type locataire (type_user_id = 1) pode ser
-- associado a um état des lieux (ni un propriétaire, ni un admin d'entreprise,
-- ni un super admin). S'applique au locataire_id de l'EDL et des preneurs.
create or replace function public.assert_locataire_type()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.locataire_id is not null then
    if not exists (
      select 1 from "Users_Client" u
      where u.id = new.locataire_id and u.type_user_id = 1
    ) then
      raise exception
        'Seul un utilisateur de type locataire peut être associé à un état des lieux (locataire_id=%).',
        new.locataire_id
        using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_edl_locataire_type on public.etat_de_lieux;
create trigger trg_edl_locataire_type
  before insert or update of locataire_id on public.etat_de_lieux
  for each row execute function public.assert_locataire_type();

drop trigger if exists trg_edl_preneur_locataire_type on public.etat_de_lieux_preneurs;
create trigger trg_edl_preneur_locataire_type
  before insert or update of locataire_id on public.etat_de_lieux_preneurs
  for each row execute function public.assert_locataire_type();
