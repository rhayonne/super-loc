pdf.js LOCAL (RGPD) — FAIT : fichiers présents (pdfjs-dist 6.2.108, Apache-2.0, LICENSE incluse)
============================================

Le paquet `printing` (5.15.1, voir pubspec.lock) charge pdf.js pour l'aperçu PDF
web. Par défaut : https://unpkg.com/pdfjs-dist@6.2.108/build/ (tiers => IP
transmise). web/index.html pose `window.dartPdfJsBaseUrl` vers ce dossier
DÈS QUE pdf.min.mjs y est servi (sinon repli CDN + avertissement console).

Déposer EXACTEMENT ces 2 fichiers, version pdfjs-dist 6.2.108
(la version codée en dur dans printing_web.dart `_pdfJsVersion`) :

  web/pdfjs/pdf.min.mjs
  web/pdfjs/pdf.worker.min.mjs

Source (à faire UNE fois, avec réseau) :

  npm pack pdfjs-dist@6.2.108
  tar xzf pdfjs-dist-6.2.108.tgz
  cp package/build/pdf.min.mjs package/build/pdf.worker.min.mjs web/pdfjs/

Si la version de `printing` change (pubspec.lock), relire `_pdfJsVersion` dans
~/.pub-cache/hosted/pub.dev/printing-<version>/lib/printing_web.dart et
embarquer la même version. Licence pdf.js : Apache-2.0 (ajouter LICENSE si
redistribué).

Vérification : build web, ouvrir un PDF, onglet Réseau => aucune requête vers
unpkg.com ; `pdfjs/pdf.min.mjs` et `pdfjs/pdf.worker.min.mjs` en 200.
