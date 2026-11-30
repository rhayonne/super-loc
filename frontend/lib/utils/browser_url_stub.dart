import 'package:flutter/foundation.dart' show visibleForTesting;

/// Hors web : l'URL n'existe pas, rien à nettoyer. Les appels sont consignés
/// pour les tests (voir [debugReplacedUrls]).
final List<Uri> _replaced = [];

@visibleForTesting
List<Uri> get debugReplacedUrls => _replaced;

/// Remplace l'URL courante **sans** créer d'entrée d'historique
/// (`history.replaceState`). Sert à retirer le jeton `ott` d'un lien e-mail
/// avant de l'utiliser : il ne reste ni dans la barre d'adresse ni dans
/// l'historique du navigateur.
void replaceBrowserUrl(Uri uri) => _replaced.add(uri);
