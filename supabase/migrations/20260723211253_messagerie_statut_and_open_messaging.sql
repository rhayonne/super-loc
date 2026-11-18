-- 1) Statut de la demande (remplace l'acceptation contact_etabli comme pilote).
--    nouveau     : demande créée, le propriétaire ne l'a pas encore ouverte
--    non_repondu : le propriétaire a vu le fil mais n'a pas répondu
--    repondu     : le propriétaire a répondu (≥1 message de sa part)
--    ignore      : le propriétaire a cliqué « Ignorer »
alter table public."Demandes_Contact"
  add column if not exists statut text not null default 'nouveau';

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'demandes_contact_statut_check'
  ) then
    alter table public."Demandes_Contact"
      add constraint demandes_contact_statut_check
      check (statut in ('nouveau','non_repondu','repondu','ignore'));
  end if;
end $$;

-- Backfill : les demandes déjà « contact établi » sont considérées répondues.
update public."Demandes_Contact"
   set statut = 'repondu'
 where contact_etabli = true and statut = 'nouveau';

-- 2) Messagerie ouverte sans acceptation préalable : les deux parties d'une
--    demande peuvent s'écrire dès sa création. On retire le gate
--    `demande_est_acceptee` ; `can_access_demande` (locataire OU propriétaire
--    de l'immeuble) reste la seule condition — la RLL SELECT reste inchangée.
drop policy if exists participant_insert_messages on public."Messages";
create policy participant_insert_messages on public."Messages"
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and recipient_id <> auth.uid()
    and can_access_demande(demande_id)
  );
