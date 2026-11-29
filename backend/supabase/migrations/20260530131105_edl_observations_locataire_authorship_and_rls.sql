-- 1. Coluna de autoria das observações ('proprietaire' | 'locataire'; null = proprietaire/legado)
alter table public.etat_de_lieux_observations
  add column if not exists author_role text;

-- 2. Função: o usuário atual é preneur deste EDL?
create or replace function public.is_edl_preneur(p_edl_id bigint)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.etat_de_lieux_preneurs pr
    where pr.etat_de_lieux_id = p_edl_id
      and pr.locataire_id = (select auth.uid())
  );
$$;

-- 3. can_access_edl passa a incluir os preneurs (EDL collectif)
create or replace function public.can_access_edl(p_edl_id bigint)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.etat_de_lieux e
    where e.id = p_edl_id
      and (e.proprietaire_id = (select auth.uid())
        or e.locataire_id = (select auth.uid())
        or public.is_edl_preneur(p_edl_id)
        or public.is_super_admin())
  );
$$;

-- 4. EDL: preneur pode ler o état de lieux collectif
drop policy if exists locataire_preneur_select_etat_de_lieux on public.etat_de_lieux;
create policy locataire_preneur_select_etat_de_lieux on public.etat_de_lieux
  for select to authenticated
  using (public.is_edl_preneur(id));

-- 5. Pièces: preneur pode ler as pièces dos imóveis de EDLs onde é preneur
drop policy if exists preneur_select_pieces on public."Pieces";
create policy preneur_select_pieces on public."Pieces"
  for select to authenticated
  using (
    immeuble_id in (
      select e.immeuble_id from public.etat_de_lieux e
      join public.etat_de_lieux_preneurs pr on pr.etat_de_lieux_id = e.id
      where pr.locataire_id = (select auth.uid())
    )
  );

-- 6. Observations: preneur lê TODAS as observações dos seus EDLs
drop policy if exists preneur_lit_observations on public.etat_de_lieux_observations;
create policy preneur_lit_observations on public.etat_de_lieux_observations
  for select to authenticated
  using (public.is_edl_preneur(etat_de_lieux_id));

-- 7. Observations: preneur insere apenas observações marcadas 'locataire'
drop policy if exists preneur_insere_ses_observations on public.etat_de_lieux_observations;
create policy preneur_insere_ses_observations on public.etat_de_lieux_observations
  for insert to authenticated
  with check (public.is_edl_preneur(etat_de_lieux_id) and author_role = 'locataire');

-- 8. Observations: preneur edita apenas as próprias
drop policy if exists preneur_modifie_ses_observations on public.etat_de_lieux_observations;
create policy preneur_modifie_ses_observations on public.etat_de_lieux_observations
  for update to authenticated
  using (public.is_edl_preneur(etat_de_lieux_id) and author_role = 'locataire')
  with check (public.is_edl_preneur(etat_de_lieux_id) and author_role = 'locataire');

-- 9. Observations: preneur exclui apenas as próprias
drop policy if exists preneur_supprime_ses_observations on public.etat_de_lieux_observations;
create policy preneur_supprime_ses_observations on public.etat_de_lieux_observations
  for delete to authenticated
  using (public.is_edl_preneur(etat_de_lieux_id) and author_role = 'locataire');
