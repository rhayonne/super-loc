-- ── Additions (« ajouts ») après finalisation d'un EDL ───────────────────────
-- Un ajout = observation avec is_addition=true, créée APRÈS finalisation, dans
-- la fenêtre d'1 mois à partir de date_finalisation. Sa date/heure = created_at.

alter table public.etat_de_lieux_observations
  add column if not exists is_addition boolean not null default false;

-- Helpers (SECURITY DEFINER, lisent etat_de_lieux malgré la RLS).
create or replace function public.edl_is_finalise(p_edl_id integer)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from etat_de_lieux e
    where e.id = p_edl_id and e.situation = 'finalise'
  );
$$;

create or replace function public.edl_additions_open(p_edl_id integer)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from etat_de_lieux e
    where e.id = p_edl_id
      and e.situation = 'finalise'
      and (e.date_finalisation is null
           or now() < (e.date_finalisation::timestamptz + interval '1 month'))
  );
$$;
revoke execute on function public.edl_is_finalise(integer) from anon;
revoke execute on function public.edl_additions_open(integer) from anon;

-- ── Propriétaire : SELECT toujours ; INSERT bloqué après finalisation sauf
-- addition dans la fenêtre ; UPDATE/DELETE bloqués après finalisation. ─────────
drop policy if exists proprietaire_gere_ses_observations on public.etat_de_lieux_observations;

create policy proprietaire_select_observations on public.etat_de_lieux_observations
  for select to authenticated
  using (exists (select 1 from etat_de_lieux e
                 where e.id = etat_de_lieux_id
                   and e.proprietaire_id = (select auth.uid())));

create policy proprietaire_insert_observations on public.etat_de_lieux_observations
  for insert to authenticated
  with check (
    exists (select 1 from etat_de_lieux e
            where e.id = etat_de_lieux_id
              and e.proprietaire_id = (select auth.uid()))
    and (not edl_is_finalise(etat_de_lieux_id)
         or (is_addition and edl_additions_open(etat_de_lieux_id)))
  );

create policy proprietaire_update_observations on public.etat_de_lieux_observations
  for update to authenticated
  using (exists (select 1 from etat_de_lieux e
                 where e.id = etat_de_lieux_id
                   and e.proprietaire_id = (select auth.uid()))
         and not edl_is_finalise(etat_de_lieux_id))
  with check (exists (select 1 from etat_de_lieux e
                      where e.id = etat_de_lieux_id
                        and e.proprietaire_id = (select auth.uid()))
              and not edl_is_finalise(etat_de_lieux_id));

create policy proprietaire_delete_observations on public.etat_de_lieux_observations
  for delete to authenticated
  using (exists (select 1 from etat_de_lieux e
                 where e.id = etat_de_lieux_id
                   and e.proprietaire_id = (select auth.uid()))
         and not edl_is_finalise(etat_de_lieux_id));

-- ── Preneur (parties communes via is_edl_preneur) : mêmes règles. ────────────
drop policy if exists preneur_insere_ses_observations on public.etat_de_lieux_observations;
create policy preneur_insere_ses_observations on public.etat_de_lieux_observations
  for insert to authenticated
  with check (
    is_edl_preneur((etat_de_lieux_id)::bigint) and author_role = 'locataire'
    and (not edl_is_finalise(etat_de_lieux_id)
         or (is_addition and edl_additions_open(etat_de_lieux_id)))
  );

drop policy if exists preneur_modifie_ses_observations on public.etat_de_lieux_observations;
create policy preneur_modifie_ses_observations on public.etat_de_lieux_observations
  for update to authenticated
  using (is_edl_preneur((etat_de_lieux_id)::bigint) and author_role = 'locataire'
         and not edl_is_finalise(etat_de_lieux_id))
  with check (is_edl_preneur((etat_de_lieux_id)::bigint) and author_role = 'locataire'
              and not edl_is_finalise(etat_de_lieux_id));

drop policy if exists preneur_supprime_ses_observations on public.etat_de_lieux_observations;
create policy preneur_supprime_ses_observations on public.etat_de_lieux_observations
  for delete to authenticated
  using (is_edl_preneur((etat_de_lieux_id)::bigint) and author_role = 'locataire'
         and not edl_is_finalise(etat_de_lieux_id));

-- ── Locataire du privatif (etat_de_lieux.locataire_id) : peut INSÉRER des
-- additions sur SON privatif dans la fenêtre, même sans être « preneur ». ──────
create policy locataire_insere_additions on public.etat_de_lieux_observations
  for insert to authenticated
  with check (
    is_addition and author_role = 'locataire'
    and edl_additions_open(etat_de_lieux_id)
    and exists (select 1 from etat_de_lieux e
                where e.id = etat_de_lieux_id
                  and e.locataire_id = (select auth.uid()))
  );
