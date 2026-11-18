-- W0-1 (Leantime #71) — Notifications : accès par DESTINATAIRE uniquement.
--
-- Problème : en plus des policies `recipient_*_notifications`
-- (`recipient_id = auth.uid()`), la table gardait les policies historiques
-- `notifications_select/update/delete` fondées sur `proprietaire_id = auth.uid()`
-- (le SELECT avec en plus `OR is_super_admin()`). Or `proprietaire_id` n'est pas
-- le destinataire : `notify_super_admins_nouveau_proprietaire` y met le compte
-- candidat, `notify_edl_locataire` y met le bailleur… → ces personnes lisaient /
-- modifiaient / supprimaient des notifications destinées à quelqu'un d'autre, et
-- le super admin lisait celles de tout le monde.
--
-- Correctif :
--   1) rattrape `recipient_id` des lignes legacy (NULL → proprietaire_id), AVANT
--      de retirer les policies legacy, sinon ces lignes deviendraient invisibles ;
--   2) supprime les policies legacy `notifications_*` ;
--   3) (ré)crée, de façon idempotente, les 3 policies destinataire
--      (SELECT/UPDATE/DELETE sur `recipient_id = auth.uid()`).
-- INSERT : aucune policy → refusé pour anon/authenticated ; la création passe
-- uniquement par les RPC SECURITY DEFINER (`notify_edl_proprietaire`,
-- `notify_edl_locataire`, `notify_nouvelle_demande`, `admin_broadcast_notification`)
-- et le trigger `notify_super_admins_nouveau_proprietaire`, qui posent tous
-- `recipient_id` (et contournent la RLS en tant que propriétaire de la fonction).
-- Plus aucun accès « super admin à tout » : le client lit via `listForRecipient`.

-- 1) Rattrapage des lignes legacy.
update public."Notifications"
   set recipient_id = proprietaire_id
 where recipient_id is null;

-- 2) Fin des policies historiques fondées sur proprietaire_id / is_super_admin().
drop policy if exists "notifications_select" on public."Notifications";
drop policy if exists "notifications_update" on public."Notifications";
drop policy if exists "notifications_delete" on public."Notifications";

-- 3) Policies destinataire (idempotentes ; `(select auth.uid())` = évalué 1 fois).
alter table public."Notifications" enable row level security;

drop policy if exists "recipient_select_notifications" on public."Notifications";
create policy "recipient_select_notifications"
  on public."Notifications" for select to authenticated
  using (recipient_id = (select auth.uid()));

drop policy if exists "recipient_update_notifications" on public."Notifications";
create policy "recipient_update_notifications"
  on public."Notifications" for update to authenticated
  using (recipient_id = (select auth.uid()))
  with check (recipient_id = (select auth.uid()));

drop policy if exists "recipient_delete_notifications" on public."Notifications";
create policy "recipient_delete_notifications"
  on public."Notifications" for delete to authenticated
  using (recipient_id = (select auth.uid()));
