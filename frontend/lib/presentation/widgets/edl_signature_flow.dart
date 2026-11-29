import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_pdf_preview_page.dart';
import 'package:habitafrance/presentation/widgets/edl_finalisation_recap.dart';
import 'package:habitafrance/utils/signature_pad.dart';

/// Flux de signature côté **locataire** (« Accepter et signer l'EDL ») :
/// 1. Vérifie que l'utilisateur a une signature ; sinon ouvre l'écran de
///    création de signature.
/// 2. Affiche l'aperçu du document PDF de l'EDL avec un bouton « Signer ».
/// 3. Retourne l'URL de signature à enregistrer **si** l'utilisateur confirme,
///    ou `null` s'il annule à une étape quelconque.
///
/// L'appelant n'a plus qu'à appeler `EtatDesLieuxDatasource.locataireAccepter`
/// avec l'URL retournée.
Future<String?> runLocataireSignatureFlow(
  BuildContext context,
  EtatDesLieuxModel edl,
) async {
  // 1) Signature : récupérer la sauvegardée, sinon proposer d'en créer une.
  String? sigUrl = await SignaturesDatasource.getSavedUrl();
  if (!context.mounted) return null;
  if (sigUrl == null) {
    final res = await showSignatureDialog(context);
    if (res == null || !context.mounted) return null;
    sigUrl = res.url;
  }

  // 2) Aperçu du document avec bouton « Accepter et signer l'EDL ».
  final bool? confirmed;
  if (edl.partie == PartieEdl.privative && edl.edlCollectifId != null) {
    confirmed = await openEdlIndividuelPdfPreview(
      context: context,
      collectifId: edl.edlCollectifId!,
      privatifId: edl.id,
      enableSign: true,
    );
  } else {
    confirmed = await openEdlCollectifPdfPreview(
      context: context,
      edlId: edl.id,
      enableSign: true,
    );
  }
  if (confirmed != true) return null;

  return sigUrl;
}

/// Flux de finalisation côté **propriétaire** (« Finaliser et signer ») :
/// récapitulatif obligatoire (ce qui sera verrouillé / qui sera notifié) puis
/// signature.
///
/// - Signature enregistrée (`getSavedUrl`) → montrée dans le récapitulatif et
///   utilisée **sans ouvrir le pad** ; « Dessiner une autre signature pour ce
///   document » n'écrase jamais la signature du profil (case « principale »
///   décochée par défaut).
/// - Aucune signature enregistrée → pad une seule fois, case cochée.
///
/// Retourne la référence de la signature à passer à
/// `EtatDesLieuxDatasource.finaliser` (qui la copie dans l'espace de l'EDL via
/// `SignaturesDatasource.materializeForEdl`), ou `null` si annulé.
Future<String?> runProprietaireFinalisationFlow(
  BuildContext context, {
  required EdlFinalisationResume resume,
}) {
  return showEdlFinalisationRecapDialog(
    context,
    resume: resume,
    // Lue à l'instant (pas de cache de page : il peut être périmé).
    loadSavedSignature: SignaturesDatasource.getSavedUrl,
  );
}
