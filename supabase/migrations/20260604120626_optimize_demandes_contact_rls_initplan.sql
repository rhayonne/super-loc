-- Demandes_Contact est publiée en realtime : on optimise les RLS en
-- enveloppant auth.uid() dans (select auth.uid()) → évalué une seule fois
-- par requête (initplan) au lieu d'une fois par ligne. Logique inchangée.
drop policy if exists locataire_insert_demande on public."Demandes_Contact";
create policy locataire_insert_demande on public."Demandes_Contact"
  for insert to authenticated
  with check (locataire_id = (select auth.uid()));

drop policy if exists locataire_select_demande on public."Demandes_Contact";
create policy locataire_select_demande on public."Demandes_Contact"
  for select to authenticated
  using (locataire_id = (select auth.uid()));

drop policy if exists proprietaire_select_demande on public."Demandes_Contact";
create policy proprietaire_select_demande on public."Demandes_Contact"
  for select to authenticated
  using (immeuble_id in (
    select "Immeubles".id from public."Immeubles"
    where "Immeubles".owner_id = (select auth.uid())));

drop policy if exists proprietaire_update_demande on public."Demandes_Contact";
create policy proprietaire_update_demande on public."Demandes_Contact"
  for update to authenticated
  using (immeuble_id in (
    select "Immeubles".id from public."Immeubles"
    where "Immeubles".owner_id = (select auth.uid())))
  with check (immeuble_id in (
    select "Immeubles".id from public."Immeubles"
    where "Immeubles".owner_id = (select auth.uid())));
