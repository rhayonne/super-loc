# Polices embarquées (RGPD, W4-12) — COMPLET

`google_fonts` cherche ici `<Famille>-<Variante>.ttf` avant tout réseau.

Présents (6/6), depuis le redesign « mural + conversation » :
Nunito-{Regular,SemiBold,Bold,ExtraBold,Black}, Caveat-Bold,
IBMPlexMono-{Regular,Medium}. Licence SIL OFL 1.1 (textes : `OFL-Nunito.txt`,
`OFL-Caveat.txt` ; mêmes termes pour IBM Plex Mono).

Origine : dépôt officiel google/fonts. Nunito et Caveat y sont des polices
VARIABLES : les graisses ont été extraites en fichiers statiques avec
`fonttools varLib.instancer` (Nunito : wght 400/600/700/800/900 ; Caveat :
wght 700). IBM Plex Mono-Medium est le .ttf statique officiel.

Archivo et Public Sans ont été retirés avec le redesign : plus aucune ligne de
code ne les demandait, et chaque .ttf part dans le bundle web.

Le build de production passe `--dart-define=FONTS_BUNDLED=true` (déjà dans
`.github/workflows/deploy.yml`) : plus aucune requête vers fonts.gstatic.com.
Si une nouvelle graisse est utilisée dans le code, AJOUTER son .ttf ici, sinon
le build « bundled » lève une erreur au lieu de télécharger la police.

Les graisses demandées par `lib/theme/app_typography.dart` :
- Nunito 400 → corps (`bodyLg`, `bodyMd`)
- Nunito 600 → libellés (`labelMd`, `labelSm`)
- Nunito 700 → titres de carte (`titleLg`, `titleLs`)
- Nunito 800 → titres d'écran (`headlineLg`, `headlineMd`)
- Nunito 900 → titres de page (`displayLg`, `displayMd`)
- Caveat 700 → l'accent manuscrit (`handLg`, `handMd`)
- IBM Plex Mono 400/500 → les données (`dataSm`, `dataMd`)
