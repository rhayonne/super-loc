/// Validation des liens externes avant `launchUrl`.
///
/// Les corps de notifications sont rendus en Markdown et une partie de leur
/// texte vient d'autres utilisateurs (RPC `notify_edl_*`). Un lien
/// `[Cliquez ici](javascript:…)` ou `data:`/`file:`/`intent:` ne doit jamais
/// être ouvert : seuls `http(s)` (avec un hôte) et `mailto` sont acceptés.
library;

const Set<String> _allowedSchemes = {'http', 'https', 'mailto'};

/// Retourne l'[Uri] si [href] est un lien externe sûr, sinon `null`.
Uri? safeExternalUri(String? href) {
  if (href == null) return null;
  final trimmed = href.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (!_allowedSchemes.contains(scheme)) return null;
  if ((scheme == 'http' || scheme == 'https') && uri.host.isEmpty) return null;
  if (scheme == 'mailto' && uri.path.isEmpty) return null;
  return uri;
}
