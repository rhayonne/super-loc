-- =============================================================================
-- Ticket W0-4 (Leantime #74) — Génération des échéances d'un bail CÔTÉ SERVEUR
-- =============================================================================
-- PROBLÈME : les échéances (`Recettes`) n'étaient générées que par le client, et
-- seulement quand c'est le PROPRIÉTAIRE qui signe le bail en dernier
-- (`setBailSignature` → `ensureBailEcheances`). Si le locataire signe en dernier,
-- la RLS (`owner_all_recettes`) interdit l'INSERT → aucune échéance (EDL 4 : 0
-- ligne alors que les 2 signatures existent). EDL 5 : bug de comptage (11 loyers
-- au lieu de 12) corrigé côté Dart par `RecettesDatasource.computeBailMonths`.
--
-- SOLUTION : UNE source de vérité SQL, idempotente, déclenchée par la signature
-- (trigger), appelable par RPC (rattrapage à l'ouverture), + rattrapage des
-- données existantes (instruction finale).
--
--   bail_months_count(debut, fin, duree)   règle unique du nombre de mois
--                                          (= `RecettesDatasource.computeBailMonths`)
--   generate_bail_echeances_core(edl)      SECURITY DEFINER, interne, idempotent
--   generate_bail_echeances(edl)           wrapper RPC avec garde (authenticated)
--   trg_generate_bail_echeances            AFTER UPDATE OF bail_*_signature_url
--
-- IDEMPOTENCE : n'insère QUE les lignes manquantes (dépôt s'il n'existe pas,
-- un loyer par date manquante) ; ne modifie ni ne supprime jamais une ligne
-- existante (payée ou non). Verrou consultatif par EDL contre la concurrence.
--
-- RÉSILIATION : si `bail_fin_effective` est posée, les échéances au-delà du mois
-- de fin effective ne sont JAMAIS recréées (elles ont été supprimées
-- volontairement par `deleteFutureInstallments`). La restauration après
-- annulation de la résiliation reste le travail de
-- `RecettesDatasource.regenerateMissingInstallments` (qui réaligne aussi les
-- montants prorata).
--
-- À appliquer en LOCAL (jamais `supabase db reset` sur des données à garder) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261116010000_generer_echeances_bail.sql
-- =============================================================================

-- ── 1. Nombre de mois d'un bail (règle unique, fonction pure) ────────────────
-- Miroir exact de `RecettesDatasource.computeBailMonths` :
--  1. durée contractuelle > 0 → prioritaire ;
--  2. sinon `fin` INCLUSIVE : mois calendaires de [debut, fin + 1 jour[, tout
--     mois commencé est dû, minimum 1 ;
--  3. sinon (ni durée ni fin, ou fin < debut) → 0 (= « missing_duree »).
create or replace function public.bail_months_count(
  p_debut date, p_fin date, p_duree integer
) returns integer
language plpgsql
immutable
set search_path = public
as $$
declare
  v_end    date;
  v_full   integer;
  v_anchor date;
  v_months integer;
begin
  if p_duree is not null and p_duree > 0 then
    return p_duree;
  end if;
  if p_debut is null or p_fin is null or p_fin < p_debut then
    return 0;
  end if;
  v_end  := p_fin + 1;  -- borne exclusive
  v_full := (extract(year from v_end)::int - extract(year from p_debut)::int) * 12
          + (extract(month from v_end)::int - extract(month from p_debut)::int);
  if extract(day from v_end) < extract(day from p_debut) then
    v_full := v_full - 1;
  end if;
  -- Ancre = début + v_full mois (Postgres ramène au dernier jour du mois si besoin).
  v_anchor := (p_debut + make_interval(months => v_full))::date;
  v_months := case when v_anchor < v_end then v_full + 1 else v_full end;
  return greatest(1, v_months);
end;
$$;

revoke all on function public.bail_months_count(date, date, integer)
  from public, anon, authenticated;

-- ── 2. Cœur : génération idempotente (interne, SECURITY DEFINER) ─────────────
create or replace function public.generate_bail_echeances_core(p_edl_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e          record;
  v_montant  numeric;
  v_depot    numeric;
  v_months   integer;
  v_first    date;
  v_cap      date;
  v_inserted integer := 0;
  n          integer;
begin
  -- Sérialise les générations concurrentes d'un même EDL (trigger de signature
  -- vs rattrapage par RPC). Verrou relâché en fin de transaction ; en READ
  -- COMMITTED, les lectures suivantes voient les lignes déjà commitées.
  perform pg_advisory_xact_lock(hashtext('bail_echeances'), p_edl_id::int);

  select id, proprietaire_id, locataire_id, immeuble_id, chambre_id, type_edl,
         montant, date_debut_bail, date_fin_bail, duree_bail_mois, actif,
         bail_proprietaire_signature_url, bail_locataire_signature_url,
         bail_fin_effective
    into e
    from public.etat_de_lieux
   where id = p_edl_id;

  if not found or coalesce(e.actif, true) = false or e.proprietaire_id is null then
    return jsonb_build_object('result', 'edl_not_found', 'inserted', 0);
  end if;
  if e.type_edl is distinct from 'entree' then
    return jsonb_build_object('result', 'not_entree', 'inserted', 0);
  end if;
  if e.bail_proprietaire_signature_url is null
     or e.bail_locataire_signature_url is null then
    return jsonb_build_object('result', 'bail_not_fully_signed', 'inserted', 0);
  end if;
  if e.date_debut_bail is null then
    return jsonb_build_object('result', 'missing_date_debut', 'inserted', 0);
  end if;

  -- Loyer mensuel : montant de l'EDL (rarement renseigné), sinon loyer de la
  -- chambre, sinon loyer de l'immeuble (bail location).
  v_montant := case when coalesce(e.montant, 0) > 0 then e.montant end;
  if v_montant is null and e.chambre_id is not null then
    select case when prix_loyer > 0 then prix_loyer end into v_montant
      from public."Chambres" where id = e.chambre_id;
  end if;
  if v_montant is null and e.immeuble_id is not null then
    select case when prix_loyer > 0 then prix_loyer end into v_montant
      from public."Immeubles" where id = e.immeuble_id;
  end if;
  if v_montant is null or v_montant <= 0 then
    return jsonb_build_object('result', 'missing_loyer', 'inserted', 0);
  end if;

  v_months := public.bail_months_count(
    e.date_debut_bail, e.date_fin_bail, e.duree_bail_mois);
  if v_months <= 0 then
    return jsonb_build_object('result', 'missing_duree', 'inserted', 0);
  end if;

  v_first := date_trunc('month', e.date_debut_bail)::date;
  -- Bail résilié : rien au-delà du mois de fin effective.
  v_cap := case when e.bail_fin_effective is not null
                then date_trunc('month', e.bail_fin_effective)::date
                else 'infinity'::date end;

  -- Dépôt de garantie = loyer × nb de mois de dépôt (chambre, sinon immeuble).
  if e.chambre_id is not null then
    select case when depot_garantie_mois > 0 then depot_garantie_mois end into v_depot
      from public."Chambres" where id = e.chambre_id;
  end if;
  if v_depot is null and e.immeuble_id is not null then
    select case when depot_garantie_mois > 0 then depot_garantie_mois end into v_depot
      from public."Immeubles" where id = e.immeuble_id;
  end if;

  if v_depot is not null and v_depot > 0 and v_first <= v_cap
     and not exists (
       select 1 from public."Recettes" r
        where r.etat_de_lieux_id = p_edl_id
          and r.sens = 'recevoir'
          and r.notes like 'Dépôt de garantie%') then
    insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id,
        immeuble_id, chambre_id, montant, date_echeance, statut, sens, notes)
    values (e.proprietaire_id, e.locataire_id, p_edl_id, e.immeuble_id,
        e.chambre_id, round(v_montant * v_depot, 2), v_first, 'a_recevoir',
        'recevoir', 'Dépôt de garantie (caution)');
    get diagnostics n = row_count;
    v_inserted := v_inserted + n;
  end if;

  -- Un loyer par mois du bail (1er du mois), uniquement les dates manquantes.
  insert into public."Recettes"(owner_id, locataire_id, etat_de_lieux_id,
      immeuble_id, chambre_id, montant, date_echeance, statut, sens)
  select e.proprietaire_id, e.locataire_id, p_edl_id, e.immeuble_id,
         e.chambre_id, v_montant, d.dt, 'a_recevoir', 'recevoir'
    from (select (v_first + make_interval(months => i))::date as dt
            from generate_series(0, v_months - 1) as i) d
   where d.dt <= v_cap
     and not exists (
       select 1 from public."Recettes" r
        where r.etat_de_lieux_id = p_edl_id
          and r.sens = 'recevoir'
          and r.date_echeance = d.dt
          and (r.notes is null or r.notes not like 'Dépôt de garantie%'));
  get diagnostics n = row_count;
  v_inserted := v_inserted + n;

  return jsonb_build_object(
    'result', case when v_inserted > 0 then 'generated' else 'already_exists' end,
    'inserted', v_inserted);
end;
$$;

-- Interne : jamais appelable depuis l'API (les ACL par défaut de Supabase
-- accordent EXECUTE explicitement à anon/authenticated → les retirer nommément).
revoke all on function public.generate_bail_echeances_core(bigint)
  from public, anon, authenticated;

-- ── 3. Wrapper RPC (avec garde) ──────────────────────────────────────────────
-- Autorisés : propriétaire de l'EDL, son locataire (privatif), un preneur
-- (bail location : `locataire_id` est null, les signataires sont des preneurs)
-- et le super admin. Les autres reçoivent `not_owner` (EDL inexistant ou
-- étranger indistinguables : pas d'oracle d'existence).
create or replace function public.generate_bail_echeances(p_edl_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  e     record;
begin
  if v_uid is null then
    return jsonb_build_object('result', 'not_owner', 'inserted', 0);
  end if;
  select proprietaire_id, locataire_id into e
    from public.etat_de_lieux where id = p_edl_id;
  if not found
     or not (e.proprietaire_id = v_uid
             or e.locataire_id = v_uid
             or public.is_edl_preneur(p_edl_id)
             or public.is_super_admin()) then
    return jsonb_build_object('result', 'not_owner', 'inserted', 0);
  end if;
  return public.generate_bail_echeances_core(p_edl_id);
end;
$$;

revoke all on function public.generate_bail_echeances(bigint)
  from public, anon, authenticated;
grant execute on function public.generate_bail_echeances(bigint) to authenticated;

-- ── 4. Trigger : bail signé par les DEUX parties ─────────────────────────────
-- Peu importe qui signe en dernier : le trigger s'exécute en SECURITY DEFINER,
-- hors RLS. Best-effort : un échec de génération ne doit JAMAIS empêcher la
-- signature (le rattrapage par RPC à l'ouverture de l'EDL reprendra).
create or replace function public.trg_generate_bail_echeances()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  begin
    perform public.generate_bail_echeances_core(new.id);
  exception when others then
    raise warning 'generate_bail_echeances_core(%) a échoué : %', new.id, sqlerrm;
  end;
  return null;
end;
$$;

revoke all on function public.trg_generate_bail_echeances()
  from public, anon, authenticated;

drop trigger if exists trg_generate_bail_echeances on public.etat_de_lieux;
create trigger trg_generate_bail_echeances
  after update of bail_proprietaire_signature_url, bail_locataire_signature_url
  on public.etat_de_lieux
  for each row
  when (new.bail_proprietaire_signature_url is not null
        and new.bail_locataire_signature_url is not null)
  execute function public.trg_generate_bail_echeances();

-- ── 5. Rattrapage des baux déjà signés des deux côtés ────────────────────────
-- Idempotent : n'ajoute que le manquant (ex. EDL 4 : 0 → 13 lignes ; EDL 5 :
-- 12 → 13, le dépôt déjà « reçu » reste intact).
select id as edl_id, public.generate_bail_echeances_core(id) as rattrapage
  from public.etat_de_lieux
 where type_edl = 'entree'
   and coalesce(actif, true)
   and bail_proprietaire_signature_url is not null
   and bail_locataire_signature_url is not null
 order by id;
