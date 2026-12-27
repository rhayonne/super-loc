-- Thème intégré « Kolok » — l'identité TaKolok issue du redesign
-- « mural + conversation » (maquette « TaKolok, proposta de redesign ») :
-- papier crème, terre cuite et vert coloc.
--
-- Comme les autres thèmes intégrés (is_builtin), ses couleurs vivent dans le
-- code (frontend/lib/theme/app_palette.dart → AppPalettes.kolok) et non en
-- base : la ligne ne sert qu'à le proposer aux utilisateurs et à permettre au
-- super admin de l'activer/désactiver. D'où les color_* à NULL.
--
-- Il devient le thème **par défaut** à la place d'« Ardoise » : c'est lui que
-- voit un visiteur de takolok.fr. Ardoise reste actif et sélectionnable — le
-- choix déjà enregistré par un compte n'est jamais écrasé (voir
-- ThemeController : le thème par défaut ne concerne que les visiteurs et les
-- comptes qui n'ont rien choisi).
--
-- Idempotent : ré-exécuter ne crée pas de doublon (le code est unique).

-- L'index unique partiel `themes_single_default` n'autorise qu'une seule ligne
-- par défaut : on libère la place AVANT d'insérer.
update "Themes_Reference"
   set is_default = false
 where is_default
   and code <> 'kolok';

insert into "Themes_Reference"
  (code, label, description, is_builtin, is_active, is_default, ordre)
values
  ('kolok', 'Kolok',
   'Papier crème, terre cuite et vert coloc. Le thème par défaut.',
   true, true, true, 0)
on conflict (code) do update
  set label       = excluded.label,
      description = excluded.description,
      is_builtin  = true,
      is_active   = true,
      is_default  = true,
      ordre       = excluded.ordre;

-- La description d'Ardoise annonçait qu'il était le thème par défaut.
update "Themes_Reference"
   set description = 'Bleu pétrole et fond froid.'
 where code = 'ardoise';
