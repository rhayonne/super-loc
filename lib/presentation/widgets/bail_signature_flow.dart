import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/datasources/notifications.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_preview_page.dart';
import 'package:habitafrance/data/models/bail_notifications.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/utils/signature_pad.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Résultat du flux « garant » sur un bail.
typedef BailGarantResult = ({EtatDesLieuxModel edl, bool blocked});

/// Vérifie, **à la génération du bail** par le propriétaire, si le bail
/// nécessite un garant :
/// 1. Si le choix n'a pas encore été fait (`bailAvecGarant == null`), pose la
///    question « Ce bail nécessite-t-il un garant ? » (Oui/Non) et l'enregistre.
/// 2. Si un garant est requis mais que le locataire n'en a enregistré aucun :
///    - notifie le locataire (in-app → Messages + tableau de bord) ;
///    - prévient le propriétaire ;
///    - retourne `blocked: true` → l'impression du bail sera bloquée.
///
/// Retourne `null` uniquement si le propriétaire ferme la question sans choisir
/// (l'appelant n'ouvre alors pas le bail). Réservé au rôle propriétaire.
Future<BailGarantResult?> ensureBailGarant(
  BuildContext context,
  EtatDesLieuxModel edl,
) async {
  var current = edl;

  // 1) Décision si pas encore prise.
  if (current.bailAvecGarant == null) {
    final avecGarant = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Garant du bail'),
        content: const Text(
          'Ce bail nécessite-t-il un garant (caution) ?\n\n'
          "Si oui, le locataire devra enregistrer au moins un garant et le bail "
          "ne pourra être imprimé qu'une fois ce garant renseigné.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Non, sans garant'),
          ),
          FilledButton(
            style: AppTheme.saveButtonStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Oui, avec garant'),
          ),
        ],
      ),
    );
    if (!context.mounted) return null;
    if (avecGarant == null) return null; // fermé → on annule l'ouverture
    await EtatDesLieuxDatasource.setBailAvecGarant(current.id, avecGarant);
    current = await EtatDesLieuxDatasource.findById(current.id) ?? current;
  }

  // 2) Garant requis → vérifier qu'au moins un est enregistré.
  if (current.bailAvecGarant == true) {
    final garants = await BailPdfData.garantsForEdl(current);
    if (garants.isEmpty) {
      // Notifier le locataire (apparaît dans « Interactions » + tableau de bord).
      await NotificationsDatasource.notifyEdlLocataire(
        edlId: current.id,
        type: 'bail_garant_requis',
        title: 'Garant requis pour votre bail',
        body: "Votre bailleur demande l'enregistrement d'au moins un garant "
            "(caution) pour votre bail. Rendez-vous dans « Documents › Garants » "
            "pour en ajouter un.",
      );
      // Notifier aussi le propriétaire (suivi côté Interactions).
      await NotificationsDatasource.notifyEdlProprietaire(
        edlId: current.id,
        type: 'bail_garant_requis',
        title: 'Bail en attente — garant du locataire',
        body: "Le locataire doit enregistrer un garant pour générer le bail. "
            "Ouvrez ce message pour voir les documents requis et relancer le "
            "locataire.",
      );
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Garant manquant'),
            content: const Text(
              "Le locataire n'a pas encore enregistré de garant. "
              "Une demande vient de lui être envoyée.\n\n"
              "Vous pouvez consulter le bail, mais il ne pourra être imprimé "
              "qu'une fois au moins un garant enregistré.",
            ),
            actions: [
              FilledButton(
                style: AppTheme.saveButtonStyle,
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Compris'),
              ),
            ],
          ),
        );
      }
      return (edl: current, blocked: true);
    }
  }

  return (edl: current, blocked: false);
}

/// Ouvre l'aperçu du bail en mode « confirmation de signature » : le
/// signataire relit le contrat, puis confirme (`true`) ou annule (`false`/`null`
/// — bouton « Annuler », retour système). **Aucune écriture** n'a lieu ici.
Future<bool?> openBailSignaturePreview(
  BuildContext context,
  EtatDesLieuxModel edl, {
  required String role,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => BailPdfPreviewPage(
        edl: edl,
        role: role,
        confirmSignatureMode: true,
      ),
      fullscreenDialog: true,
    ),
  );
}

/// Vérifie qu'une signature est apposée sur le bail [edl] **avant** de l'ouvrir
/// (aperçu / impression), pour le [role] indiqué (`proprietaire` = bailleur,
/// `locataire`). Flux :
/// 1. Si le bail porte déjà la signature du rôle → retourne l'EDL tel quel.
/// 2. Sinon, propose dans un pop-up d'y apposer sa signature.
///    - « Continuer sans signer » → retourne l'EDL inchangé (consultation).
///    - « Signer » → récupère la signature sauvegardée ; à défaut, ouvre le
///      pop-up de création de signature ; **puis ouvre l'aperçu du bail**
///      (« Confirmer ma signature » / « Annuler ») : celui qui signe doit
///      relire le contrat. Ce n'est qu'à la confirmation que la signature est
///      enregistrée sur le bail (+ audit) ; annuler n'écrit **rien** et
///      retourne `null`.
///
/// Retourne `null` si l'utilisateur ferme/annule le flux (l'appelant n'ouvre
/// alors pas le document).
///
/// Les paramètres `…Override` n'existent que pour les tests (sans Supabase ni
/// PDF) ; en production, les implémentations réelles sont utilisées.
Future<EtatDesLieuxModel?> ensureBailSignature(
  BuildContext context,
  EtatDesLieuxModel edl, {
  required String role,
  VoidCallback? onVoirFinances,
  @visibleForTesting Future<String?> Function()? savedSignatureOverride,
  @visibleForTesting
  Future<bool?> Function(BuildContext, EtatDesLieuxModel)? previewOverride,
  @visibleForTesting
  Future<void> Function(int id, String role, String url)? saveOverride,
  @visibleForTesting
  Future<void> Function(BuildContext, int id, String role)? outcomeOverride,
  @visibleForTesting Future<EtatDesLieuxModel?> Function(int id)? reloadOverride,
}) async {
  final bool isLocataire = role == 'locataire';

  // 1) Le BAIL porte-t-il déjà la signature de ce rôle ? (colonnes bail_,
  //    distinctes de la signature de l'EDL) → rien à faire.
  if (edl.bailSignedBy(role)) return edl;

  // 2) Demander à l'utilisateur s'il veut signer.
  final choice = await showDialog<_SignChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Bail non signé'),
      content: Text(
        isLocataire
            ? "Ce bail ne porte pas encore votre signature. "
                "Voulez-vous y apposer votre signature maintenant ?"
            : "Ce bail ne porte pas encore votre signature. "
                "Voulez-vous y apposer votre signature de bailleur maintenant ?",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(_SignChoice.skip),
          child: const Text('Continuer sans signer'),
        ),
        FilledButton.icon(
          style: AppTheme.saveButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(_SignChoice.sign),
          icon: const Icon(Icons.draw_outlined, size: 18),
          label: const Text('Signer'),
        ),
      ],
    ),
  );

  if (!context.mounted) return null;
  if (choice == null) return null; // fermé sans choisir → on annule l'ouverture
  if (choice == _SignChoice.skip) return edl; // consultation sans signature

  // 3) Récupérer la signature sauvegardée, sinon proposer d'en créer une.
  String? sigUrl = await (savedSignatureOverride ?? SignaturesDatasource.getSavedUrl)();
  if (!context.mounted) return null;
  if (sigUrl == null) {
    final res = await showSignatureDialog(context);
    if (res == null || !context.mounted) return null; // annulé → on n'ouvre pas
    sigUrl = res.url;
  }

  // 4) Relecture obligatoire : aperçu du bail AVANT toute écriture. Annuler
  //    (ou revenir en arrière) n'enregistre rien.
  final confirmed = await (previewOverride ??
      (c, e) => openBailSignaturePreview(c, e, role: role))(context, edl);
  if (confirmed != true || !context.mounted) return null;

  // 5) Apposer la signature sur le bail, puis relire l'EDL à jour (pour que
  //    l'aperçu/PDF affiche bien la signature fraîchement enregistrée).
  try {
    await (saveOverride ??
        (id, r, url) => EtatDesLieuxDatasource.setBailSignature(
              id: id,
              role: r,
              signatureUrl: url,
            ))(edl.id, role, sigUrl);
    // Message clair sur la SUITE (au lieu d'un snackbar fugace) : qui doit
    // encore signer, ou « dépôt + N loyers créés ».
    if (context.mounted) {
      await (outcomeOverride ??
          (c, id, r) => showBailSignatureOutcomeDialog(
                c,
                edlId: id,
                role: r,
                onVoirFinances: onVoirFinances,
              ))(context, edl.id, role);
    }
    return await (reloadOverride ?? EtatDesLieuxDatasource.findById)(edl.id) ??
        edl;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impossible d\'enregistrer la signature. ${userMessage(e)}',
            // Le thème peint le texte des snackbars pour un fond neutre ;
            // ici le fond est la couleur d'erreur, donc son propre « on ».
            style: TextStyle(color: AppColors.onError),
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
    return null;
  }
}

enum _SignChoice { sign, skip }

/// `true` quand [after] vient d'être signé par [role] alors que [before] ne
/// l'était pas : la signature vient d'être posée (l'aperçu de relecture a déjà
/// été vu et le dialogue de succès fermé). Les appelants s'en servent pour ne
/// **pas** rouvrir le PDF du bail et revenir à la liste. Une simple
/// consultation (« Continuer sans signer ») ou un bail déjà signé → `false`.
bool bailJustSigned({
  required EtatDesLieuxModel before,
  required EtatDesLieuxModel? after,
  required String role,
}) =>
    after != null && !before.bailSignedBy(role) && after.bailSignedBy(role);

/// Dialogue de confirmation affiché juste après la signature du bail par
/// [role] : dit si l'autre partie doit encore signer, ou — bail signé des deux
/// côtés — « dépôt de garantie + N loyers créés ». Le bouton « Voir mes
/// échéances » n'apparaît que si des échéances existent ET que l'appelant
/// fournit [onVoirFinances] (navigation propre à chaque écran). Le contenu est
/// calculé par [bailSignatureOutcome] (Dart pur, testé).
Future<void> showBailSignatureOutcomeDialog(
  BuildContext context, {
  required int edlId,
  required String role,
  VoidCallback? onVoirFinances,
}) async {
  final res = await EtatDesLieuxDatasource.bailSignatureOutcomeFor(edlId, role);
  if (!context.mounted) return;
  final o = res.outcome;
  final voirFinances = o.offerFinances && onVoirFinances != null;
  final goFinances = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(
        o.fullySigned ? Icons.task_alt : Icons.check_circle_outline,
        color: o.fullySigned && !o.echeancesCreated
            ? AppColors.error
            : AppColors.success,
        size: 36,
      ),
      title: Text(o.title),
      content: Text(o.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Fermer'),
        ),
        if (voirFinances)
          FilledButton(
            style: AppTheme.saveButtonStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Voir mes échéances'),
          ),
      ],
    ),
  );
  if (goFinances == true) onVoirFinances?.call();
}

/// Flux complet « Signer bail », **partagé** par les deux pages d'EDL
/// (collectif/location et individuel) :
/// 1. relit l'EDL **frais** (les choix faits dans la page — `bail_avec_garant`,
///    signatures — ne sont pas dans l'instantané `widget.existingEdl`) ;
/// 2. côté **propriétaire** seulement : passe par [ensureBailGarant] (le choix
///    avec/sans garant lui appartient) et **s'arrête** si `blocked` (garant
///    requis mais absent) ;
/// 3. appose la signature du [role] via [ensureBailSignature].
///
/// Retourne l'EDL à jour (signé ou consulté sans signer), ou `null` si le flux
/// a été annulé/bloqué — l'appelant vérifie `signed.bailSignedBy(role)` avant
/// de mettre à jour son état local.
Future<EtatDesLieuxModel?> runSignerBailFlow(
  BuildContext context, {
  required int edlId,
  required EtatDesLieuxModel fallback,
  required String role,
  VoidCallback? onVoirFinances,
}) async {
  var edl = await EtatDesLieuxDatasource.findById(edlId) ?? fallback;
  if (!context.mounted) return null;
  if (role != 'locataire') {
    final garantRes = await ensureBailGarant(context, edl);
    if (garantRes == null || !context.mounted) return null;
    if (garantRes.blocked) return null;
    edl = garantRes.edl;
  }
  return ensureBailSignature(
    context,
    edl,
    role: role,
    onVoirFinances: onVoirFinances,
  );
}
