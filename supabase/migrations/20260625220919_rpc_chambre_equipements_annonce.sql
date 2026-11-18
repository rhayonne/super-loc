-- Expose UNIQUEMENT les noms des articles d'inventaire marqués « dans l'annonce »,
-- pour la carte publique et le filtre. Ne fuite aucune donnée financière.
-- p_chambre_ids NULL => tous (sert à alimenter les chips du filtre).
create or replace function public.chambre_equipements_annonce(
  p_chambre_ids bigint[] default null
)
returns table(chambre_id bigint, nom text)
language sql
stable
security definer
set search_path = public
as $$
  select i.chambre_id,
         coalesce(i.nom_custom, mr.nom) as nom
  from "Inventaire" i
  left join "Meubles_Reference" mr on mr.id = i.meuble_ref_id
  join "Chambres" c on c.id = i.chambre_id
  join "Immeubles" im on im.id = c.immeuble_id
  where i.dans_annonce = true
    and i.chambre_id is not null
    and c.is_active is not false
    and im.is_active is not false
    and (p_chambre_ids is null or i.chambre_id = any(p_chambre_ids))
    and coalesce(i.nom_custom, mr.nom) is not null;
$$;

revoke all on function public.chambre_equipements_annonce(bigint[]) from public;
grant execute on function public.chambre_equipements_annonce(bigint[]) to anon, authenticated;
