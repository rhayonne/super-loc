# Polices embarquées (RGPD, W4-12)

`google_fonts` cherche ici `<Famille>-<Variante>.ttf` avant tout réseau.
Présents : PublicSans-Regular.ttf, IBMPlexMono-Regular.ttf.

À AJOUTER (téléchargement Google Fonts / GitHub officiel, licence OFL),
noms exacts :
- Archivo-SemiBold.ttf, Archivo-Bold.ttf, Archivo-ExtraBold.ttf
- PublicSans-Medium.ttf, PublicSans-SemiBold.ttf, PublicSans-Bold.ttf
- IBMPlexMono-Medium.ttf

Ensuite, builder avec `--dart-define=FONTS_BUNDLED=true` (désactive le
téléchargement runtime). Tant que la liste n'est pas complète, ne PAS
activer ce flag.
