{{flutter_js}}
{{flutter_build_config}}

/*
 * Bootstrap personnalisé (remplace celui que Flutter génère par défaut).
 *
 * Problème traité : après un déploiement, un navigateur déjà visité continuait
 * à servir l'ANCIEN build (HTTP cache de index.html / main.dart.js sur GitHub
 * Pages = max-age 10 min, et — pour les clients venus de versions anciennes de
 * Flutter — service worker « offline-first »). Deux mesures, sans dépendre des
 * en-têtes du serveur :
 *
 *  1. `version.json` (écrit par `flutter build web` : version + build) est lu
 *     avec `cache: 'no-store'` AVANT de charger l'appli ; sa valeur est ajoutée
 *     en `?v=` à `main.dart.js` → un nouveau build n'est jamais servi par un
 *     ancien fichier en cache HTTP.
 *  2. Pendant l'utilisation, `version.json` est relu régulièrement (et au
 *     retour sur l'onglet). Si la version a changé, un bandeau discret propose
 *     « Actualiser » — jamais de rechargement forcé (on ne perd pas un
 *     formulaire en cours de saisie).
 *
 * `serviceWorkerSettings` est conservé : en Flutter 3.47 le fichier
 * `flutter_service_worker.js` est un worker de NETTOYAGE (il se désinscrit et
 * recharge les onglets) — c'est ce qui guérit les clients encore sous l'ancien
 * service worker. Ne pas le retirer tant que des clients anciens existent.
 *
 * Tout est protégé par try/catch : en cas de problème l'appli démarre comme
 * avec le bootstrap par défaut.
 */
(function () {
  var POLL_MS = 5 * 60 * 1000;
  var FETCH_TIMEOUT_MS = 3000;
  var BANNER_ID = 'hf-update-banner';
  var loadedVersion = null;

  function fetchVersion() {
    var req = fetch('version.json?t=' + Date.now(), { cache: 'no-store' })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (j) {
        return j && j.version ? String(j.version) + '+' + String(j.build_number || '') : null;
      })
      .catch(function () { return null; });
    var timeout = new Promise(function (resolve) {
      setTimeout(function () { resolve(null); }, FETCH_TIMEOUT_MS);
    });
    return Promise.race([req, timeout]);
  }

  function bustEntrypoints(version) {
    try {
      var builds = (window._flutter.buildConfig || {}).builds || [];
      var q = '?v=' + encodeURIComponent(version);
      builds.forEach(function (b) {
        if (b && typeof b.mainJsPath === 'string' && b.mainJsPath.indexOf('?') < 0) {
          b.mainJsPath = b.mainJsPath + q;
        }
      });
    } catch (e) { /* le chargement continue sans cache-busting */ }
  }

  function showBanner() {
    if (document.getElementById(BANNER_ID)) return;
    var bar = document.createElement('div');
    bar.id = BANNER_ID;
    bar.setAttribute('role', 'status');
    bar.setAttribute('aria-live', 'polite');
    bar.style.cssText =
      'position:fixed;left:50%;bottom:16px;transform:translateX(-50%);z-index:2147483647;' +
      'display:flex;align-items:center;gap:12px;max-width:calc(100vw - 32px);' +
      'padding:10px 14px;border-radius:8px;background:#1f2933;color:#fff;' +
      'font:14px/1.3 system-ui,-apple-system,"Segoe UI",sans-serif;' +
      'box-shadow:0 4px 16px rgba(0,0,0,.35)';
    var text = document.createElement('span');
    text.textContent = 'Une nouvelle version est disponible.';
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = 'Actualiser';
    btn.style.cssText =
      'cursor:pointer;border:0;border-radius:6px;padding:8px 12px;min-height:36px;' +
      'background:#fff;color:#1f2933;font:600 14px system-ui,sans-serif';
    btn.onclick = function () { window.location.reload(); };
    var close = document.createElement('button');
    close.type = 'button';
    close.setAttribute('aria-label', 'Fermer');
    close.textContent = '×';
    close.style.cssText =
      'cursor:pointer;border:0;background:transparent;color:#fff;font-size:20px;' +
      'line-height:1;padding:4px 8px;min-width:36px;min-height:36px';
    close.onclick = function () { bar.remove(); };
    bar.appendChild(text);
    bar.appendChild(btn);
    bar.appendChild(close);
    document.body.appendChild(bar);
  }

  function checkForUpdate() {
    if (!loadedVersion) return;
    fetchVersion().then(function (v) {
      if (v && v !== loadedVersion) showBanner();
    });
  }

  function startPolling() {
    try {
      setInterval(checkForUpdate, POLL_MS);
      document.addEventListener('visibilitychange', function () {
        if (document.visibilityState === 'visible') checkForUpdate();
      });
    } catch (e) { /* sans surveillance : l'appli fonctionne quand même */ }
  }

  function startApp() {
    _flutter.loader.load({
      serviceWorkerSettings: {
        serviceWorkerVersion: {{flutter_service_worker_version}}
      }
    });
  }

  var started = false;
  function startOnce() {
    if (started) return;
    started = true;
    startApp();
  }

  try {
    fetchVersion().then(function (v) {
      loadedVersion = v;
      if (v) bustEntrypoints(v);
      startOnce();
      if (v) startPolling();
    }).catch(startOnce);
  } catch (e) {
    startOnce();
  }
})();
