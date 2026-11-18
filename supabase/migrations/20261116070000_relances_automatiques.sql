-- =============================================================================
-- Ticket W4-4 (Leantime #100) — Relances et statut « en retard » AUTOMATIQUES,
-- avec réglage du propriétaire (ACTIVÉ PAR DÉFAUT, désactivable)
-- =============================================================================
-- Contexte : jusqu'ici une échéance dépassée restait « à recevoir » tant que le
-- propriétaire ne cliquait pas « marquer en retard » (`markEnRetard`), et
-- personne n'était prévenu. Ce ticket automatise le suivi, sans l'imposer.
--
-- CONTENU
--   A. Table `Proprietaire_Settings` (1 ligne par propriétaire) : `relances_auto`
--      (défaut TRUE). Ligne ABSENTE = réglage par défaut = activé. RLS : le
--      propriétaire seul (une seule règle, `owner_id = auth.uid()`), sans
--      exception super admin.
--      Pourquoi une table dédiée et pas une colonne de `Users_Client` : cette
--      table a un trigger de garde sur ses colonnes et des politiques SELECT
--      larges (bailleur lié, admin de groupe, super admin).
--   B. `Recettes.rappel_envoye_at` / `Recettes.derniere_relance_at` : mémoire du
--      job. Deux colonnes plutôt qu'une table de journal : il n'y a qu'UN état
--      à retenir par ligne (« rappel J-3 déjà envoyé ? », « dernière relance
--      quand ? »), il se lit dans la même requête que la ligne, et il disparaît
--      avec elle. Un journal demanderait un `max(...) group by` à chaque
--      passage pour le même résultat. L'historique visible reste `Notifications`.
--   C. `process_echeances_relances()` (SECURITY DEFINER, search_path fixé,
--      réservée au cron / service_role) — idempotente. Pour chaque ligne
--      `sens = 'recevoir'`, non soldée (solde = montant − montant_recu > 0),
--      d'un propriétaire dont le réglage n'est PAS désactivé :
--        (a) échéance dans 0 à 3 jours, encore `a_recevoir`, rappel jamais
--            envoyé → notification `echeance_rappel` au(x) locataire(s) ;
--        (b) échéance dépassée, encore `a_recevoir` → `statut = 'en_retard'`
--            + notification `echeance_en_retard` au(x) locataire(s) ET au
--            propriétaire ;
--        (c) déjà `en_retard` (par le job ou à la main) et dernière relance
--            vieille d'au moins 7 jours (ou inexistante) → nouvelle relance
--            au(x) locataire(s) seulement.
--      Réglage désactivé → RIEN n'est marqué ni envoyé (le marquage manuel
--      `markEnRetard` reste disponible). Dates en heure de Paris.
--      Anti-doublon : une notification identique encore NON LUE (même ligne,
--      même destinataire, même type) n'est jamais doublée.
--      Destinataires DÉRIVÉS de la ligne (`locataire_id`, sinon les preneurs de
--      l'EDL — même repli que `notify_quittance_disponible`). Textes construits
--      côté serveur, sans nom de personne ; nom du bien échappé (Markdown).
--   D. Planification pg_cron — tous les jours à 07:00 heure de Paris — SEULEMENT
--      si l'extension est installée (sinon avis, rien n'est inventé).
--      pg_cron tourne en GMT (`cron.timezone`) : le job est planifié à 05:00 ET
--      06:00 GMT et ne s'exécute que lorsqu'il est 7 h à Paris (été/hiver).
--
-- Aucun e-mail dans cette migration (in-app + realtime uniquement).
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261116070000_relances_automatiques.sql
-- =============================================================================

-- ─── A. Réglages du propriétaire ─────────────────────────────────────────────
create table if not exists public."Proprietaire_Settings" (
  owner_id      uuid primary key references auth.users(id) on delete cascade,
  relances_auto boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

comment on table public."Proprietaire_Settings" is
  'Réglages du propriétaire (1 ligne par propriétaire). Ligne absente = valeurs par défaut (relances_auto = true). RLS : le propriétaire seul.';

alter table public."Proprietaire_Settings" enable row level security;

drop policy if exists proprietaire_settings_owner on public."Proprietaire_Settings";
create policy proprietaire_settings_owner on public."Proprietaire_Settings"
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

revoke all on public."Proprietaire_Settings" from public, anon;
grant select, insert, update, delete on public."Proprietaire_Settings" to authenticated;
grant all on public."Proprietaire_Settings" to service_role;

create or replace function public.touch_proprietaire_settings()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_touch_proprietaire_settings on public."Proprietaire_Settings";
create trigger trg_touch_proprietaire_settings
  before update on public."Proprietaire_Settings"
  for each row execute function public.touch_proprietaire_settings();

-- ─── B. Mémoire du job sur la ligne ──────────────────────────────────────────
alter table public."Recettes"
  add column if not exists rappel_envoye_at    timestamptz,
  add column if not exists derniere_relance_at timestamptz;

comment on column public."Recettes".rappel_envoye_at is
  'Rappel « échéance à venir » (J-3) envoyé par process_echeances_relances(). NULL = pas encore.';
comment on column public."Recettes".derniere_relance_at is
  'Dernière notification « en retard » envoyée par process_echeances_relances() (au plus une tous les 7 jours).';

create index if not exists recettes_relances_idx
  on public."Recettes"(date_echeance)
  where sens = 'recevoir' and statut <> 'recu';

-- ─── C. Le job ───────────────────────────────────────────────────────────────
create or replace function public.process_echeances_relances()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today constant date := (now() at time zone 'Europe/Paris')::date;
  v_esc   constant text := '([][\\`*_(){}#+.!>~<|-])';
  r           record;
  v_recips    uuid[];
  v_uid       uuid;
  v_chambre   text;
  v_immeuble  text;
  v_lieu      text;
  v_montant   text;
  v_date      text;
  v_type      text;
  v_titre     text;
  v_body      text;
  v_owner     boolean;
  n_rappels   integer := 0;
  n_retards   integer := 0;
  n_relances  integer := 0;
  n_notifs    integer := 0;
begin
  -- Deux exécutions simultanées (cron + appel manuel) ne doivent pas doubler.
  perform pg_advisory_xact_lock(hashtext('process_echeances_relances'));

  for r in
    select rc.id, rc.owner_id, rc.locataire_id, rc.etat_de_lieux_id,
           rc.immeuble_id, rc.chambre_id, rc.date_echeance, rc.statut,
           rc.rappel_envoye_at, rc.derniere_relance_at,
           round(rc.montant - coalesce(rc.montant_recu, 0), 2) as solde
      from public."Recettes" rc
      left join public."Proprietaire_Settings" s on s.owner_id = rc.owner_id
      left join public.etat_de_lieux e on e.id = rc.etat_de_lieux_id
     where rc.sens = 'recevoir'
       and rc.statut in ('a_recevoir', 'en_retard')
       and round(rc.montant - coalesce(rc.montant_recu, 0), 2) > 0
       and coalesce(s.relances_auto, true)      -- réglage coupé → on ne touche à rien
       and coalesce(e.actif, true)              -- EDL désactivé (soft-delete) → ignoré
       and rc.date_echeance <= v_today + 3
     order by rc.id
       for update of rc
  loop
    v_type  := null;
    v_owner := false;

    if r.date_echeance >= v_today then
      -- (a) Rappel avant l'échéance : une seule fois.
      if r.statut = 'a_recevoir' and r.rappel_envoye_at is null then
        v_type := 'echeance_rappel';
        update public."Recettes" set rappel_envoye_at = now() where id = r.id;
        n_rappels := n_rappels + 1;
      end if;
    elsif r.statut = 'a_recevoir' then
      -- (b) Échéance dépassée : passage en retard + première notification.
      v_type  := 'echeance_en_retard';
      v_owner := true;
      update public."Recettes"
         set statut = 'en_retard', derniere_relance_at = now()
       where id = r.id;
      n_retards := n_retards + 1;
    elsif r.derniere_relance_at is null
       or (r.derniere_relance_at at time zone 'Europe/Paris')::date <= v_today - 7 then
      -- (c) Toujours en retard : relance, au plus une tous les 7 jours.
      v_type := 'echeance_relance';
      update public."Recettes" set derniere_relance_at = now() where id = r.id;
      n_relances := n_relances + 1;
    end if;

    continue when v_type is null;

    select room_name into v_chambre  from public."Chambres"  where id = r.chambre_id;
    select name      into v_immeuble from public."Immeubles" where id = r.immeuble_id;
    v_lieu := coalesce(nullif(concat_ws(' — ',
        nullif(regexp_replace(coalesce(v_chambre, ''),  v_esc, E'\\\\\\1', 'g'), ''),
        nullif(regexp_replace(coalesce(v_immeuble, ''), v_esc, E'\\\\\\1', 'g'), '')), ''), '');
    v_montant := replace(to_char(r.solde, 'FM999999990.00'), '.', ',') || ' €';
    v_date    := to_char(r.date_echeance, 'DD/MM/YYYY');

    if v_type = 'echeance_rappel' then
      v_titre := 'Échéance à venir';
      v_body  := 'Une échéance de ' || v_montant || ' est à régler au plus tard le '
                 || v_date || '.';
    else
      v_titre := case when v_type = 'echeance_relance'
                      then 'Rappel : échéance en retard'
                      else 'Échéance en retard' end;
      v_body  := 'Votre échéance du ' || v_date || ' n''a pas été réglée : il reste '
                 || v_montant || ' à payer.';
      v_type  := 'echeance_en_retard';   -- un seul type côté client
    end if;
    v_body := v_body
      || case when v_lieu <> '' then E'\n\n' || v_lieu else '' end
      || E'\n\nRetrouvez-la dans « Finances ».';

    -- Destinataires dérivés de la ligne (jamais d'une donnée cliente).
    select coalesce(array_agg(distinct x.uid), '{}') into v_recips from (
      select r.locataire_id as uid where r.locataire_id is not null
      union
      select p.locataire_id
        from public.etat_de_lieux_preneurs p
       where r.locataire_id is null and r.etat_de_lieux_id is not null
         and p.etat_de_lieux_id = r.etat_de_lieux_id and p.locataire_id is not null
    ) x;

    foreach v_uid in array v_recips loop
      continue when exists (
        select 1 from public."Notifications"
         where recette_id = r.id and recipient_id = v_uid
           and type = v_type and not is_read);
      insert into public."Notifications"
        (proprietaire_id, recipient_id, type, title, body, locataire_id, recette_id, is_read)
      values
        (r.owner_id, v_uid, v_type, v_titre, v_body, v_uid, r.id, false);
      n_notifs := n_notifs + 1;
    end loop;

    -- Le propriétaire n'est prévenu qu'au passage en retard (pas à chaque relance).
    if v_owner and not exists (
        select 1 from public."Notifications"
         where recette_id = r.id and recipient_id = r.owner_id
           and type = 'echeance_en_retard' and not is_read) then
      insert into public."Notifications"
        (proprietaire_id, recipient_id, type, title, body, locataire_id, recette_id, is_read)
      values
        (r.owner_id, r.owner_id, 'echeance_en_retard', 'Échéance en retard',
         'L''échéance du ' || v_date || ' n''a pas été réglée : il reste '
           || v_montant || ' à encaisser.'
           || case when v_lieu <> '' then E'\n\n' || v_lieu else '' end
           || E'\n\nElle est passée « en retard » et votre locataire a été prévenu. '
           || 'Les relances automatiques se règlent dans « Mon Profil ».',
         r.locataire_id, r.id, false);
      n_notifs := n_notifs + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'date', v_today,
    'rappels', n_rappels,
    'mises_en_retard', n_retards,
    'relances', n_relances,
    'notifications', n_notifs);
end;
$$;

comment on function public.process_echeances_relances() is
  'Job quotidien (cron / service_role) : rappel J-3, passage « en retard » et relances (7 j) des échéances non soldées, pour les propriétaires dont Proprietaire_Settings.relances_auto n''est pas false. Idempotent.';

revoke all on function public.process_echeances_relances() from public, anon, authenticated;
grant execute on function public.process_echeances_relances() to service_role;

-- ─── D. Planification (pg_cron, si installé) ─────────────────────────────────
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'echeances-relances-auto') then
      perform cron.unschedule('echeances-relances-auto');
    end if;
    -- 05:00 et 06:00 GMT ; seule l'exécution tombant à 7 h (Paris) agit.
    perform cron.schedule(
      'echeances-relances-auto',
      '0 5,6 * * *',
      $job$select public.process_echeances_relances() where extract(hour from (now() at time zone 'Europe/Paris')) = 7$job$);
  else
    raise notice 'pg_cron non installé : process_echeances_relances() n''est PAS planifiée (voir TODO_DOCS W4-4).';
  end if;
end;
$$;

notify pgrst, 'reload schema';
