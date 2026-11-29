import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_pdf_builder.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart'
    show PartyAddress;

export 'package:habitafrance/presentation/finances/quittance_model.dart'
    show bailleurAdresseManquante;

/// Porte d'entrée BAILLEUR des quittances / reçus : l'adresse du bailleur est
/// une mention obligatoire (art. 21 de la loi du 6 juillet 1989 : la quittance
/// identifie les parties), donc on ne génère pas un document qui sortirait
/// avec « Adresse à compléter ».
///
/// Ne concerne QUE le propriétaire qui émet : le locataire télécharge des
/// documents déjà générés (`locataire_recettes_view.dart`) et n'est jamais
/// bloqué.

/// Message du dialogue bloquant (cas d'une quittance).
const kQuittanceAdresseBailleurMessage =
    'Complétez votre adresse (Mon Profil) : elle est obligatoire sur une '
    'quittance';

/// Message du dialogue selon le document ([kind] : quittance de loyer ou reçu)
/// et l'action en cours ([avantPrevenir] : « Prévenir le locataire »).
String quittanceAdresseBailleurMessage({
  QuittanceKind? kind,
  bool avantPrevenir = false,
}) {
  final doc = switch (kind) {
    null => 'une quittance / un reçu',
    QuittanceKind.quittance => 'une quittance',
    QuittanceKind.recuDepot || QuittanceKind.recuPartiel => 'un reçu',
  };
  final base =
      'Complétez votre adresse (Mon Profil) : elle est obligatoire sur $doc';
  return avantPrevenir ? '$base, avant de prévenir le locataire' : base;
}

/// Dialogue bloquant (« Mon Profil » / « Fermer »). `true` = le bailleur veut
/// aller compléter son profil.
Future<bool> showBailleurAdresseManquanteDialog(
  BuildContext context, {
  String message = kQuittanceAdresseBailleurMessage,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Adresse du bailleur manquante'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Mon Profil'),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Lit le domicile de l'utilisateur courant (`null` = illisible).
Future<PartyAddress?> _loadMonAdresse() async {
  final p = await AuthService.loadCurrentProfile();
  if (p == null) return null;
  return PartyAddress(
    adresse: p.adresse,
    codePostal: p.codePostal,
    ville: p.ville,
  );
}

/// Porte commune côté bailleur : `true` = on peut continuer (adresse présente
/// ou non vérifiable), `false` = dialogue bloquant affiché (et « Mon Profil »
/// a appelé [onOuvrirProfil]).
///
/// Une lecture du profil en échec, ou une ligne émise par un autre bailleur que
/// l'utilisateur courant (adresse non lisible ici), ne bloque pas : le PDF
/// garde alors sa mention « Adresse à compléter ».
///
/// [adresseLoader] : injectable pour les tests.
Future<bool> bailleurAdresseOk(
  BuildContext context,
  RecetteModel r, {
  VoidCallback? onOuvrirProfil,
  Future<PartyAddress?> Function()? adresseLoader,
  bool avantPrevenir = false,
}) async {
  PartyAddress? adresse;
  var verifiable = true;
  try {
    if (adresseLoader == null && r.ownerId != AuthService.currentUser?.id) {
      verifiable = false;
    } else {
      adresse = await (adresseLoader ?? _loadMonAdresse)();
      verifiable = adresse != null;
    }
  } catch (_) {
    verifiable = false;
  }
  if (!context.mounted) return false;

  if (verifiable && bailleurAdresseManquante(adresse)) {
    final aller = await showBailleurAdresseManquanteDialog(
      context,
      message: quittanceAdresseBailleurMessage(
        kind: quittanceKindOf(r),
        avantPrevenir: avantPrevenir,
      ),
    );
    if (aller && onOuvrirProfil != null) onOuvrirProfil();
    return false;
  }
  return true;
}

/// Ouvre l'aperçu de la quittance / du reçu de [r] **côté bailleur**.
///
/// Si l'adresse du bailleur est absente : dialogue bloquant, le document n'est
/// PAS généré, et « Mon Profil » appelle [onOuvrirProfil] (voir
/// [bailleurAdresseOk]).
Future<void> openQuittanceBailleur(
  BuildContext context,
  RecetteModel r, {
  VoidCallback? onOuvrirProfil,
  Future<PartyAddress?> Function()? adresseLoader,
}) async {
  final ok = await bailleurAdresseOk(
    context,
    r,
    onOuvrirProfil: onOuvrirProfil,
    adresseLoader: adresseLoader,
  );
  if (!ok || !context.mounted) return;
  await showQuittancePreview(context, r);
}
