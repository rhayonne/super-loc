-- =============================================================================
-- Ticket W4-10 (Leantime #106) — Catalogue d'électroménager complet
-- =============================================================================
-- Constat (P-11) : dans « Ajouter un article » / « Ajouter un électroménager »,
-- taper « Réfri » ne trouvait rien — le catalogue ne connaissait que la marque
-- « Frigidaire ». Il manquait aussi le congélateur, les plaques et la hotte.
--
-- CONTENU
--   A. La catégorie « Électroménager » existe dans `Meuble_Categories_Reference`
--      (clé du barème de vétusté) — créée seulement si absente.
--   B. Les électroménagers usuels existent dans `Meubles_Reference`.
--
-- IDEMPOTENT ET SANS PERTE : aucune ligne n'est modifiée ni supprimée
-- (« Frigidaire » reste : des articles d'inventaire le référencent). Les tables
-- n'ont PAS de contrainte d'unicité sur `nom` : `ON CONFLICT DO NOTHING` seul ne
-- protégerait donc de rien — l'idempotence vient du `WHERE NOT EXISTS`
-- (comparaison insensible à la casse et aux espaces). Rejouable à volonté.
--
-- À appliquer en LOCAL (jamais `supabase db reset`) :
--   docker exec -i supabase_db_habitafrance psql -U postgres -1 -v ON_ERROR_STOP=1 \
--     < supabase/migrations/20261117000100_meubles_reference_electromenager_complet.sql
-- =============================================================================

-- Les séquences peuvent être en retard sur les ids insérés « en dur » par le
-- seed : on les réaligne avant d'insérer (sans jamais les faire reculer).
do $$
declare
  t text;
  seq text;
  cur bigint;
  mx bigint;
begin
  foreach t in array array['Meuble_Categories_Reference', 'Meubles_Reference'] loop
    seq := pg_get_serial_sequence(format('public.%I', t), 'id');
    if seq is null then continue; end if;
    execute format('select last_value from %s', seq) into cur;
    execute format('select coalesce(max(id), 0) from public.%I', t) into mx;
    if mx > cur then
      perform setval(seq, mx);
    end if;
  end loop;
end $$;

-- ── A. Catégorie ─────────────────────────────────────────────────────────────
insert into public."Meuble_Categories_Reference" (nom, ordre)
select 'Électroménager', 30
where not exists (
  select 1 from public."Meuble_Categories_Reference" c
  where lower(btrim(c.nom)) = lower('Électroménager')
)
on conflict do nothing;

-- ── B. Électroménagers usuels ────────────────────────────────────────────────
insert into public."Meubles_Reference" (nom, categorie)
select v.nom, 'Électroménager'
from (values
  ('Réfrigérateur'),
  ('Congélateur'),
  ('Lave-linge'),
  ('Sèche-linge'),
  ('Lave-vaisselle'),
  ('Four'),
  ('Micro-ondes'),
  ('Plaques de cuisson'),
  ('Hotte')
) as v(nom)
where not exists (
  select 1 from public."Meubles_Reference" m
  where lower(btrim(m.nom)) = lower(v.nom)
)
on conflict do nothing;
