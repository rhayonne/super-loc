import 'package:web/web.dart' as web;

/// Web : `history.replaceState` (pas de rechargement, pas d'entrée d'historique).
/// On ne passe que chemin + query + fragment : même origine garantie.
void replaceBrowserUrl(Uri uri) {
  try {
    final q = uri.hasQuery ? '?${uri.query}' : '';
    final f = uri.fragment.isEmpty ? '' : '#${uri.fragment}';
    web.window.history.replaceState(null, '', '${uri.path}$q$f');
  } catch (_) {
    // Nettoyage best-effort : ne doit jamais empêcher l'échange du lien.
  }
}
