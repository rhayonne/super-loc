-- Corrige lacuna de RLS descoberta ao implementar « garant per-preneur » no
-- bail location : la policy `proprietaire_read_garants` ne matchait que
-- via `etat_de_lieux.locataire_id = Garants.locataire_id`, qui est NULL sur
-- l'EDL commune d'un bail location (plusieurs preneurs, pas de locataire_id
-- unique) -> le propriétaire ne pouvait jamais lire les garants actifs de
-- SES preneurs dans ce cas (le nouveau bloc UI aurait toujours affiché
-- "Aucun garant actif" même quand un garant existait).
create policy "proprietaire_read_garants_preneur"
on public."Garants"
for select
using (
  exists (
    select 1
    from public.etat_de_lieux e
    join public.etat_de_lieux_preneurs p on p.etat_de_lieux_id = e.id
    where e.proprietaire_id = (select auth.uid())
      and p.locataire_id = "Garants".locataire_id
  )
);
