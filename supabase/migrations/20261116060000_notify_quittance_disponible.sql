-- =============================================================================
-- Ticket W4-3 (Leantime #99) — Notification « Votre quittance est disponible »
-- =============================================================================
-- Contexte : le propriétaire peut désormais générer une quittance de loyer, un
-- reçu de dépôt de garantie ou un reçu de paiement partiel (PDF généré côté
-- client à partir de la ligne `Recettes`). Il peut prévenir le locataire par une
-- notification in-app ; le locataire télécharge lui-même le document depuis
-- « Mes Finances ».
--
-- CONTENU
--   A. `Notifications.recette_id` (nullable, FK cascade) : ligne concernée.
--      Sert uniquement à l'idempotence (une seule notification NON LUE par
--      ligne et par destinataire). `etat_de_lieux_id` reste NULL volontairement :
--      les écrans de notification ouvrent le pop-up des documents du bail pour
--      tout type lié à un EDL, ce qui serait faux ici.
--   B. `notify_quittance_disponible(p_recette_id)` (SECURITY DEFINER) :
--        • appelant = propriétaire de la ligne (ou super admin) — sinon exception ;
--        • ligne `sens = 'recevoir'`, nature loyer ou dépôt (jamais remboursement
--          ni décompte), et quelque chose d'encaissé (`recu` ou montant_recu > 0) ;
--        • destinataire DÉRIVÉ de la ligne (jamais fourni par le client) :
--          `locataire_id`, sinon les preneurs de l'EDL (bail location, ligne sans
--          locataire_id — même repli que `notify_edl_locataire`) ;
--        • titre/corps construits côté serveur ; noms échappés (corps rendu en
--          Markdown, comme `notify_nouvelle_demande`) ;
--        • retourne le nombre de notifications créées (0 = déjà en attente).
--
-- Aucun e-mail (la fonction `send-quittance` n'a pas été créée : voir le ticket).
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261116060000_notify_quittance_disponible.sql
-- =============================================================================

alter table public."Notifications"
  add column if not exists recette_id bigint
  references public."Recettes"(id) on delete cascade;

create index if not exists notifications_recette_id_idx
  on public."Notifications"(recette_id) where recette_id is not null;

create or replace function public.notify_quittance_disponible(p_recette_id bigint)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  r        record;
  v_chambre   text;
  v_immeuble  text;
  v_lieu      text;
  v_nature    text;   -- 'loyer' | 'depot'
  v_titre     text;
  v_doc       text;
  v_mois      text;
  v_body      text;
  v_uid       uuid;
  v_count     integer := 0;
  v_esc constant text := '([][\\`*_(){}#+.!>~<|-])';
  v_mois_fr constant text[] := array['janvier','février','mars','avril','mai',
    'juin','juillet','août','septembre','octobre','novembre','décembre'];
begin
  select id, owner_id, locataire_id, etat_de_lieux_id, immeuble_id, chambre_id,
         montant, montant_recu, statut, sens, notes, date_echeance
    into r
    from public."Recettes" where id = p_recette_id;
  if not found then
    raise exception 'ligne introuvable';
  end if;
  if not (r.owner_id = (select auth.uid()) or public.is_super_admin()) then
    raise exception 'accès refusé : réservé au bailleur';
  end if;
  if r.sens is distinct from 'recevoir' then
    raise exception 'pas de quittance pour cette ligne';
  end if;

  v_nature := case
    when coalesce(r.notes, '') ~* '^\s*d[ée]p[ôo]t de garantie' then 'depot'
    when btrim(coalesce(r.notes, '')) = '' then 'loyer'
    else null end;
  if v_nature is null then
    raise exception 'pas de quittance pour cette ligne';
  end if;
  if not (r.statut = 'recu' or coalesce(r.montant_recu, 0) > 0) then
    raise exception 'aucun paiement enregistré';
  end if;

  select room_name into v_chambre from public."Chambres" where id = r.chambre_id;
  select name      into v_immeuble from public."Immeubles" where id = r.immeuble_id;
  v_lieu := coalesce(nullif(concat_ws(' — ',
      regexp_replace(coalesce(v_chambre, ''),  v_esc, E'\\\\\\1', 'g'),
      regexp_replace(coalesce(v_immeuble, ''), v_esc, E'\\\\\\1', 'g')), ''), '');

  v_mois := v_mois_fr[extract(month from r.date_echeance)::int] || ' '
            || extract(year from r.date_echeance)::int;
  v_doc := case
    when v_nature = 'depot' then 'Votre reçu de dépôt de garantie'
    when r.statut = 'recu' and (r.montant_recu is null or r.montant_recu >= r.montant - 0.004)
      then 'Votre quittance de ' || v_mois
    else 'Votre reçu de paiement de ' || v_mois end;
  v_titre := v_doc || ' est disponible';
  v_body := 'Vous pouvez ' || case when v_doc like 'Votre quittance%' then 'la' else 'le' end
    || ' télécharger dans « Finances »'
    || case when v_lieu <> '' then E'\n\n' || v_lieu else '' end;

  for v_uid in
    select x.uid from (
      select r.locataire_id as uid where r.locataire_id is not null
      union
      select p.locataire_id
        from public.etat_de_lieux_preneurs p
       where r.locataire_id is null and r.etat_de_lieux_id is not null
         and p.etat_de_lieux_id = r.etat_de_lieux_id and p.locataire_id is not null
    ) x
  loop
    if exists (select 1 from public."Notifications"
                where recette_id = p_recette_id and recipient_id = v_uid
                  and type = 'quittance_disponible' and not is_read) then
      continue;  -- une notification identique est déjà en attente
    end if;
    insert into public."Notifications"
      (proprietaire_id, recipient_id, type, title, body, locataire_id, recette_id, is_read)
    values
      (r.owner_id, v_uid, 'quittance_disponible', v_titre, v_body, v_uid, p_recette_id, false);
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

revoke all on function public.notify_quittance_disponible(bigint) from public, anon;
grant execute on function public.notify_quittance_disponible(bigint) to authenticated;

notify pgrst, 'reload schema';
