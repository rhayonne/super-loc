# Polices embarquées (RGPD, W4-12) — COMPLET

`google_fonts` cherche ici `<Famille>-<Variante>.ttf` avant tout réseau.
Présents (9/9) : Archivo-{SemiBold,Bold,ExtraBold}, PublicSans-{Regular,Medium,
SemiBold,Bold}, IBMPlexMono-{Regular,Medium}. Licence SIL OFL 1.1 (texte :
`OFL-Archivo.txt` ; mêmes termes pour Public Sans et IBM Plex Mono).

Origine : dépôt officiel google/fonts. Archivo et Public Sans y sont des polices
VARIABLES : les graisses ont été extraites en fichiers statiques avec
`fonttools varLib.instancer` (Archivo : wght 600/700/800, wdth 100 ; Public Sans :
wght 500/600/700). IBM Plex Mono-Medium est le .ttf statique officiel.

Le build de production passe `--dart-define=FONTS_BUNDLED=true` (déjà dans
`.github/workflows/deploy.yml`) : plus aucune requête vers fonts.gstatic.com.
Si une nouvelle graisse est utilisée dans le code, AJOUTER son .ttf ici, sinon
le build « bundled » lève une erreur au lieu de télécharger la police.
