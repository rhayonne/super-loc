# Ressources web locales (RGPD, W4-12)

Objectif : aucune requête vers gstatic.com / fonts.googleapis.com à l'exécution.

## CanvasKit
`fvm flutter build web --dart-define=ENV=prod --no-web-resources-cdn --release`
embarque CanvasKit dans `build/web/canvaskit/` (≈ +bundle, servi par l'origine).
`frontend/web/flutter_bootstrap.js` n'a pas besoin de changer (le chemin est dans
`{{flutter_build_config}}`). Déjà dans `.github/workflows/deploy.yml`.

## Polices (Archivo, Public Sans, IBM Plex Mono)
FAIT : les 9 .ttf sont dans `frontend/assets/google_fonts/` (voir son README.md : origine,
extraction des graisses des polices variables, licence) et `deploy.yml` build avec
`--dart-define=FONTS_BUNDLED=true`. Pour un build local sans réseau :
`fvm flutter build web --dart-define=FONTS_BUNDLED=true`.
## Polices des PDF (Noto Sans) — FAIT
Avant, `PdfGoogleFonts.notoSans*` (package printing) téléchargeait Noto Sans
chez Google à chaque génération de PDF. Désormais **aucune requête réseau** :
- `frontend/assets/fonts/NotoSans-{Regular,Bold,Italic,BoldItalic}.ttf` (déclarés dans
  `frontend/pubspec.yaml`) + licence SIL OFL 1.1 dans `frontend/assets/fonts/OFL-NotoSans.txt`.
- Helper unique `frontend/lib/utils/pdf_fonts.dart` : `loadPdfFonts()` (rootBundle +
  `pw.Font.ttf`, chargé une fois puis mis en cache) → `PdfFonts` (`regular`,
  `bold`, `italic`, `boldItalic`, `.theme`).
- Utilisé par TOUS les builders : bail, EDL, vétusté, quittance, acte de
  caution, résiliation. `BailPdfBuilder.build(testFonts:)` reste possible.
- Règle : ne plus jamais importer `PdfGoogleFonts` (`grep -rn PdfGoogleFonts lib`
  doit rester vide). Test : `frontend/test/utils/pdf_fonts_test.dart` (pdftotext).

## pdf.js de l'aperçu PDF (paquet `printing`) — CONFIGURÉ, fichiers à déposer
Constat (QA) : à l'ouverture du **premier** PDF, `printing` (5.15.1 ;
`printing_web.dart`) importe `https://unpkg.com/pdfjs-dist@6.2.108/build/pdf.min.mjs`
(+ `pdf.worker.min.mjs`) depuis un CDN tiers → l'IP du visiteur lui est transmise.

Le paquet prévoit un point d'extension : la variable JS globale
**`window.dartPdfJsBaseUrl`** (lue avant tout téléchargement) remplace la base
d'URL. Mise en place :
- `frontend/web/index.html` : petit script qui pose `dartPdfJsBaseUrl` = `<base>/pdfjs/`
  **uniquement si** `pdfjs/pdf.min.mjs` répond 200 (HEAD). Sinon → comportement
  par défaut (CDN) + `console.warn` : on ne casse pas l'aperçu PDF tant que les
  fichiers manquent.
- `frontend/web/pdfjs/README.txt` : les **2 fichiers exacts** à déposer —
  `pdf.min.mjs` et `pdf.worker.min.mjs` de **pdfjs-dist 6.2.108** (version
  codée en dur dans `printing` ; à réaligner si `printing` change) — et la
  commande `npm pack pdfjs-dist@6.2.108`.
- **NON FAIT faute de réseau** : aucun `pdf.min.mjs` n'existe sur ce disque
  (ni pub cache, ni node_modules — vérifié par `find`). Tant que les 2 fichiers
  ne sont pas committés, la fuite vers unpkg.com persiste. Vérification après
  dépôt : onglet Réseau, aucun appel `unpkg.com`.

## Polices de repli du moteur (fonts.gstatic.com : Roboto, Noto Sans Symbols…)
Constat : `--no-web-resources-cdn` (→ `useLocalCanvasKit`) ne couvre **que**
CanvasKit. Les polices de repli (glyphes absents de Public Sans : ✓, symboles,
emoji, écritures non latines) sont téléchargées par le moteur depuis
`fonts.gstatic.com`, ce que `flutter_tools` 3.47 ne configure pas du tout.
- Le moteur 3.47 expose bien l'option de config **`fontFallbackBaseUrl`**
  (défaut `https://fonts.gstatic.com/s/`, lue dans `engine.configuration`), donc
  `_flutter.loader.load({ config: { fontFallbackBaseUrl: 'fonts-fallback/' } })`
  dans `frontend/web/flutter_bootstrap.js` est techniquement possible.
- **NON ACTIVÉ** : le moteur demande des fichiers **woff2 par chemin Google**
  (`roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2`, puis ~167 fichiers
  `notosans*/vNN/<hash>.woff2` dont `notosanssymbols`, `notocoloremoji`…).
  Aucun n'est sur le disque (seuls des TTF Roboto génériques existent dans le
  SDK, sous d'autres noms). Pointer vers un dossier incomplet ferait passer
  chaque glyphe de repli en « tofu » (et le moteur désactive le service après
  des échecs répétés) : pire que l'état actuel.
- Pour le faire (avec réseau) : récupérer sous `web/fonts-fallback/` au moins
  `roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2` et `notosanssymbols*`
  (+ `notosanssymbols2`, `notocoloremoji` si les ✓/emoji sont conservés), puis
  ajouter `fontFallbackBaseUrl` au `load()` du bootstrap. La liste complète des
  noms attendus : `grep -o 'notosans[a-z0-9]*/v[0-9]*/[A-Za-z0-9_-]*\.woff2'
  <flutter>/bin/cache/flutter_web_sdk/kernel/ddcLibraryBundle-canvaskit/dart_sdk.js`.
- Alternative sans réseau, à moyen terme : ne plus dépendre du repli pour les
  glyphes courants (remplacer les « ✓ » textuels — 6 fichiers dans `frontend/lib/` — par
  `Icons.check`, ou embarquer une police qui les contient).
