-- W3-10 (Leantime #95) — Barème de vétusté lisible par le locataire, sans erreur RLS.
--
-- Constat (E2E 11/2026, finding B3-22) : quand le LOCATAIRE ouvre son bail, le
-- client lisait `vetuste_bareme` du bailleur (article 8.4 du bail) et tentait
-- au passage de SEMER les lignes par défaut → « new row violates row-level
-- security policy for table "vetuste_bareme" ». La seule politique existante,
-- `owner_all_vetuste_bareme` (auth.uid() = owner_id), ne lui donnait d'ailleurs
-- aucune lecture : le bail du locataire sortait SANS la grille de vétusté alors
-- que celui du bailleur l'affichait (deux versions d'un même contrat).
--
-- Correctif :
--   1. `can_read_vetuste_bareme(owner)` — lecture ÉTROITE : uniquement le barème
--      d'un bailleur avec lequel l'appelant partage un EDL actif (`can_access_edl`,
--      la même règle que pour lire le bail lui-même) ou un décompte de vétusté
--      dont il est le locataire. Jamais « tous les barèmes ».
--   2. Politique SELECT `linked_read_vetuste_bareme` (authenticated).
--   3. Politique RESTRICTIVE d'INSERT : un compte locataire ne sème jamais de
--      barème (même pour lui-même) — le barème appartient à un bailleur.
--   4. `anon` n'a plus aucun privilège sur la table (il n'en avait pas l'usage ;
--      la RLS le bloquait déjà, ceci retire aussi le GRANT).
--
-- Écriture inchangée : seul le propriétaire du barème (`owner_all_vetuste_bareme`).
-- Idempotent.

create or replace function public.can_read_vetuste_bareme(p_owner_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select (select auth.uid()) is not null
     and p_owner_id is not null
     and (
       exists (
         select 1
           from public.etat_de_lieux e
          where e.proprietaire_id = p_owner_id
            and coalesce(e.actif, true)
            and public.can_access_edl(e.id)
       )
       or exists (
         select 1
           from public.vetuste_decompte d
          where d.owner_id = p_owner_id
            and d.locataire_id = (select auth.uid())
       )
     );
$$;

comment on function public.can_read_vetuste_bareme(uuid) is
  'Prédicat RLS : l''appelant peut lire le barème de vétusté de ce bailleur '
  '(EDL actif partagé via can_access_edl, ou décompte dont il est le locataire).';

-- Fonction-prédicat de RLS : doit rester exécutable par `authenticated`
-- (évaluée dans la politique) ; rien pour anon/PUBLIC.
revoke all on function public.can_read_vetuste_bareme(uuid) from public;
revoke all on function public.can_read_vetuste_bareme(uuid) from anon;
grant execute on function public.can_read_vetuste_bareme(uuid) to authenticated, service_role;

drop policy if exists linked_read_vetuste_bareme on public.vetuste_bareme;
create policy linked_read_vetuste_bareme
  on public.vetuste_bareme
  for select
  to authenticated
  using (public.can_read_vetuste_bareme(owner_id));

drop policy if exists vetuste_bareme_insert_not_locataire on public.vetuste_bareme;
create policy vetuste_bareme_insert_not_locataire
  on public.vetuste_bareme
  as restrictive
  for insert
  to authenticated
  with check (public.current_user_role() is distinct from 'locataire');

revoke all on table public.vetuste_bareme from anon;
