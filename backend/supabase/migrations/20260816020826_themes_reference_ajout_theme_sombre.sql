-- Thème intégré « Sombre » : le pendant nocturne d'Ardoise.
-- Comme les autres thèmes intégrés (is_builtin), ses couleurs vivent dans le
-- code (lib/theme/app_palette.dart → AppPalettes.sombre) et non en base : la
-- ligne ne sert qu'à le proposer aux utilisateurs et à permettre au super
-- admin de l'activer/désactiver. D'où les color_* à NULL.
--
-- Idempotent : ré-exécuter ne crée pas de doublon (le code est unique).
insert into "Themes_Reference"
  (code, label, description, is_builtin, is_active, is_default, ordre)
values
  ('sombre', 'Sombre',
   'Ardoise de nuit. Pour les pièces peu éclairées.',
   true, true, false, 4)
on conflict (code) do update
  set label       = excluded.label,
      description = excluded.description,
      is_builtin  = true,
      is_active   = true;
