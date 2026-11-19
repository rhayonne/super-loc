import 'package:url_launcher/url_launcher.dart';

/// Pages du **manuel utilisateur** (servi en statique avec l'app, sous
/// `manual/`). Source unique des destinations : le bouton « Manuel
/// utilisateur » de la barre latérale et le cartouche « Besoin d'aide ? » du
/// tableau de bord du locataire ouvrent le même manuel.
const String kManualIndexPage = 'manual/index.html';

/// « Signer son état des lieux » — contient la section « Puis le bail ».
const String kManualSignerPage = 'manual/locataire-signer-edl.html';

/// « Suivre ses échéances » — où et comment payer.
const String kManualPayerPage = 'manual/locataire-echeances.html';

/// URL absolue d'une page du manuel, **relative à la base de l'app**.
///
/// Relative (jamais `/manual/…`) : sur GitHub Pages l'app vit sous un préfixe
/// (`/super-loc/`), un chemin absolu y donnerait un 404. Comme les routes n'ont
/// qu'un segment, `resolve` conserve le préfixe.
Uri manualUri([String page = kManualIndexPage, Uri? base]) =>
    (base ?? Uri.base).resolve(page);

/// Ouvre [page] du manuel dans un nouvel onglet/une app externe. Retourne
/// `false` (sans lever) si l'ouverture échoue : l'aide est un confort, elle ne
/// doit jamais faire planter l'écran. [launch] est injectable (tests).
Future<bool> openUserManual({
  String page = kManualIndexPage,
  Uri? base,
  Future<bool> Function(Uri uri)? launch,
}) async {
  final uri = manualUri(page, base);
  try {
    return await (launch ??
        (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
  } catch (_) {
    return false;
  }
}
