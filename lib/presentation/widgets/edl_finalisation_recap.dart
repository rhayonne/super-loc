import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/private_image.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/currency.dart';
import 'package:habitafrance/utils/signature_pad.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Récapitulatif de finalisation d'un EDL (côté propriétaire)
//
// « Finaliser et signer » verrouille l'EDL et prévient le locataire : on montre
// d'abord ce que l'on s'apprête à faire. Le texte est construit par une
// fonction **pure** ([buildEdlFinalisationResume]) pour être testé sans widget.

/// Valeur affichée quand une donnée n'est pas renseignée (jamais « null »).
const String kResumeNonRenseigne = 'Non renseigné';

/// Une ligne « libellé : valeur » du récapitulatif.
class EdlResumeLine {
  final String label;
  final String value;
  const EdlResumeLine(this.label, this.value);

  @override
  String toString() => '$label : $value';
}

/// Contenu du récapitulatif : lignes d'information + conséquences.
///
/// [warnings] : alertes **non bloquantes** (ex. lignes d'inventaire sans état
/// d'usure) affichées au-dessus des conséquences.
class EdlFinalisationResume {
  final List<EdlResumeLine> lines;
  final List<String> consequences;
  final List<String> warnings;
  const EdlFinalisationResume({
    required this.lines,
    required this.consequences,
    this.warnings = const [],
  });
}

String _nonVide(String? s) =>
    (s == null || s.trim().isEmpty) ? kResumeNonRenseigne : s.trim();

/// « 1 mois » / « 1,5 mois » (pas de « 1.0 »).
String _moisLabel(double mois) {
  final rond = mois == mois.roundToDouble();
  final txt = rond
      ? mois.toInt().toString()
      : mois.toString().replaceAll('.', ',');
  return '$txt mois';
}

/// Liste « A », « A et B », « A, B et C ».
String joinNomsFr(List<String> noms) {
  if (noms.isEmpty) return '';
  if (noms.length == 1) return noms.first;
  return '${noms.sublist(0, noms.length - 1).join(', ')} et ${noms.last}';
}

/// Construit le récapitulatif affiché avant la finalisation.
///
/// - [individuel] : bail individuel (loyer = celui de la chambre) ; sinon
///   bail de location (loyer = celui de l'immeuble) — c'est à l'appelant de
///   fournir [loyer]/[depotMois] correspondants.
/// - [entree] : pour une **sortie**, seules les lignes locataire + bien sont
///   pertinentes (pas de loyer/caution/bail).
/// - [locataires] : tous les locataires de l'EDL ; [notifies] : ceux qui seront
///   réellement prévenus (comptes existants).
/// - [garantNoms] : noms des garants rattachés (« Avec garant : A et B »).
/// - [beneficiaire] : bailleur à qui le loyer est dû (ligne « Loyer à verser
///   à », omise si vide). Sert à la vue locataire « Conditions du bail ».
/// - [avertissements] : alertes non bloquantes (cf. [EdlFinalisationResume]).
/// - [nonActives] : locataires (parmi [notifies]) dont le compte n'est **pas
///   encore activé** (invitation en attente). Ils reçoivent bien l'e-mail mais
///   ne peuvent rien signer avant d'avoir activé leur compte : on le dit, sinon
///   le bailleur attend une signature qui ne peut pas venir.
EdlFinalisationResume buildEdlFinalisationResume({
  required bool individuel,
  required bool entree,
  required List<String> locataires,
  List<String>? notifies,
  required String immeuble,
  String? chambre,
  double? loyer,
  double? depotMois,
  DateTime? dateDebut,
  DateTime? dateFin,
  int? dureeMois,
  String? cautionMode,
  int? avenantWindowDays,
  bool? avecGarant,
  List<String> garantNoms = const [],
  String? beneficiaire,
  List<String> avertissements = const [],
  List<String> nonActives = const [],
}) {
  final noms = locataires.where((n) => n.trim().isNotEmpty).toList();
  final prevenus = (notifies ?? noms).where((n) => n.trim().isNotEmpty).toList();
  final fmt = DateFormat('dd/MM/yyyy');

  final lines = <EdlResumeLine>[
    EdlResumeLine(
      noms.length > 1 ? 'Locataires' : 'Locataire',
      noms.isEmpty ? kResumeNonRenseigne : joinNomsFr(noms),
    ),
    EdlResumeLine('Immeuble', _nonVide(immeuble)),
    if (individuel) EdlResumeLine('Chambre', _nonVide(chambre)),
  ];

  if (entree) {
    final String depot;
    if (depotMois == null) {
      depot = kResumeNonRenseigne;
    } else if (loyer == null) {
      depot = _moisLabel(depotMois);
    } else {
      depot =
          '${_moisLabel(depotMois)} × ${formatEuros(loyer)} = '
          '${formatEuros(depotMois * loyer)}';
    }
    lines.addAll([
      EdlResumeLine(
        'Loyer mensuel',
        loyer == null ? kResumeNonRenseigne : formatEuros(loyer),
      ),
      if (beneficiaire != null && beneficiaire.trim().isNotEmpty)
        EdlResumeLine('Loyer à verser à', beneficiaire.trim()),
      EdlResumeLine('Dépôt de garantie', depot),
      EdlResumeLine(
        'Début du bail',
        dateDebut == null ? kResumeNonRenseigne : fmt.format(dateDebut),
      ),
      EdlResumeLine(
        'Fin du bail',
        dateFin == null
            ? kResumeNonRenseigne
            : '${fmt.format(dateFin)}'
                  '${dureeMois != null ? ' ($dureeMois mois)' : ''}',
      ),
      EdlResumeLine('Règlement de la caution', _nonVide(cautionMode)),
      EdlResumeLine(
        "Fenêtre d'avenant",
        avenantWindowDays == null
            ? kResumeNonRenseigne
            : avenantWindowDays <= 0
            ? 'Sans avenant'
            : '$avenantWindowDays jours',
      ),
      EdlResumeLine(
        'Garant',
        avecGarant == null
            ? kResumeNonRenseigne
            : avecGarant
            ? (garantNoms.where((n) => n.trim().isNotEmpty).isEmpty
                  ? 'Avec garant'
                  : 'Avec garant : ${joinNomsFr([
                      for (final n in garantNoms)
                        if (n.trim().isNotEmpty) n.trim(),
                    ])}')
            : 'Sans garant',
      ),
    ]);
  }

  final consequences = <String>[
    "L'état des lieux sera verrouillé (plus de modification).",
    if (prevenus.isEmpty)
      "Aucun locataire disposant d'un compte n'est rattaché : personne ne "
          'sera prévenu automatiquement.'
    else if (prevenus.length == 1)
      '${prevenus.first} sera notifié(e) par e-mail et devra '
          "l'accepter et le signer."
    else
      '${joinNomsFr(prevenus)} seront notifié(e)s par e-mail et devront '
          "l'accepter et le signer.",
    ?edlComptesNonActivesNote(nonActives),
  ];

  return EdlFinalisationResume(
    lines: lines,
    consequences: consequences,
    warnings: avertissements,
  );
}

/// Précision du récapitulatif quand un ou plusieurs locataires n'ont pas
/// encore activé leur compte (`null` si tous sont actifs).
String? edlComptesNonActivesNote(List<String> nonActives) {
  final noms = [
    for (final n in nonActives)
      if (n.trim().isNotEmpty) n.trim(),
  ];
  if (noms.isEmpty) return null;
  if (noms.length == 1) {
    return "${noms.first} n'a pas encore activé son compte : la signature ne "
        "sera possible qu'après l'activation (lien reçu dans l'e-mail "
        "d'invitation — « Renvoyer » depuis « Locataires invités » si besoin).";
  }
  return "${joinNomsFr(noms)} n'ont pas encore activé leur compte : la "
      "signature ne sera possible qu'après l'activation (lien reçu dans "
      "l'e-mail d'invitation — « Renvoyer » depuis « Locataires invités » si "
      'besoin).';
}

/// Message de confirmation affiché après la finalisation.
String edlFinalisationConfirmation(List<String> notifies) {
  final noms = notifies.where((n) => n.trim().isNotEmpty).toList();
  if (noms.isEmpty) return 'État des lieux finalisé.';
  if (noms.length == 1) {
    return 'État des lieux finalisé. ${noms.first} a été notifié(e).';
  }
  return 'État des lieux finalisé. ${joinNomsFr(noms)} ont été notifié(e)s.';
}

// ─────────────────────────────────────────────────────────────────────────────
// Lignes « libellé : valeur » (partagées : dialogue + vue locataire)

/// Affiche les [lines] d'un récapitulatif (libellé à gauche, valeur à droite ;
/// empilés sous 480 px).
class EdlResumeLinesView extends StatelessWidget {
  final List<EdlResumeLine> lines;
  const EdlResumeLinesView({super.key, required this.lines});

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final l in lines) _resumeRow(l, narrow)],
    );
  }
}

Widget _resumeRow(EdlResumeLine l, bool narrow) {
  final label = Text(
    l.label,
    style: AppTypography.labelMd.copyWith(color: AppColors.onSurfaceVariant),
  );
  final value = Text(
    l.value,
    style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w600),
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: narrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [label, value],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 170, child: label),
              Expanded(child: value),
            ],
          ),
  );
}

/// Bandeau d'avertissement NON bloquant (icône + texte).
class EdlWarningNote extends StatelessWidget {
  final String text;
  final Key? noteKey;
  const EdlWarningNote({super.key, required this.text, this.noteKey});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: noteKey,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.errorContainer,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.error),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: AppColors.error, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: AppTypography.labelMd.copyWith(
                color: AppColors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dialogue

/// Pad de signature (injectable pour les tests).
typedef EdlSignatureDrawer = Future<SignatureResult?> Function(
  BuildContext context, {
  required bool hasSaved,
});

/// Aperçu d'une signature à partir de sa référence de stockage.
typedef EdlSignaturePreviewBuilder = Widget Function(String ref);

/// Affiche le récapitulatif et résout la signature à apposer.
///
/// Retourne la **référence** de la signature à utiliser, ou `null` si le
/// propriétaire annule (rien n'est alors finalisé).
/// - signature enregistrée → elle est montrée et utilisée **sans pad** ;
/// - lien « Dessiner une autre signature » → pad avec la case « principale »
///   **décochée** (la signature enregistrée n'est jamais remplacée sans
///   demande explicite) ;
/// - aucune signature enregistrée → le pad s'ouvre une fois, case cochée.
Future<String?> showEdlFinalisationRecapDialog(
  BuildContext context, {
  required EdlFinalisationResume resume,
  required Future<String?> Function() loadSavedSignature,
  EdlSignatureDrawer? drawSignature,
  EdlSignaturePreviewBuilder? signaturePreview,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EdlFinalisationRecapDialog(
      resume: resume,
      loadSavedSignature: loadSavedSignature,
      drawSignature: drawSignature ?? _defaultDrawer,
      signaturePreview: signaturePreview ?? _defaultPreview,
    ),
  );
}

Future<SignatureResult?> _defaultDrawer(
  BuildContext context, {
  required bool hasSaved,
}) => showSignatureDialog(context, saveAsPrincipalInitial: !hasSaved);

Widget _defaultPreview(String ref) =>
    PrivateImage(ref: ref, fit: BoxFit.contain, height: 70);

class EdlFinalisationRecapDialog extends StatefulWidget {
  final EdlFinalisationResume resume;
  final Future<String?> Function() loadSavedSignature;
  final EdlSignatureDrawer drawSignature;
  final EdlSignaturePreviewBuilder signaturePreview;

  const EdlFinalisationRecapDialog({
    super.key,
    required this.resume,
    required this.loadSavedSignature,
    required this.drawSignature,
    required this.signaturePreview,
  });

  @override
  State<EdlFinalisationRecapDialog> createState() =>
      _EdlFinalisationRecapDialogState();
}

class _EdlFinalisationRecapDialogState
    extends State<EdlFinalisationRecapDialog> {
  bool _loading = true;
  String? _savedRef;
  String? _drawnRef; // signature dessinée pour CE document seulement
  bool _busy = false;

  String? get _currentRef => _drawnRef ?? _savedRef;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? ref;
    try {
      ref = await widget.loadSavedSignature();
    } catch (_) {
      ref = null; // pas de signature lisible → le pad s'ouvrira
    }
    if (mounted) {
      setState(() {
        _savedRef = ref;
        _loading = false;
      });
    }
  }

  Future<SignatureResult?> _draw() async {
    setState(() => _busy = true);
    try {
      return await widget.drawSignature(context, hasSaved: _savedRef != null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _drawOther() async {
    final res = await _draw();
    if (res != null && mounted) setState(() => _drawnRef = res.url);
  }

  Future<void> _confirm() async {
    var ref = _currentRef;
    if (ref == null) {
      // Aucune signature enregistrée : le pad s'ouvre une seule fois.
      final res = await _draw();
      if (res == null || !mounted) return; // reste sur le récapitulatif
      ref = res.url;
    }
    if (mounted) Navigator.of(context).pop(ref);
  }

  Widget _signatureBlock() {
    final ref = _currentRef;
    final hasSaved = _savedRef != null;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: LinearProgressIndicator(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'VOTRE SIGNATURE',
          style: AppTypography.labelSm.copyWith(
            color: AppColors.onSurfaceVariant,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (ref != null)
          Container(
            key: const ValueKey('recap-signature-preview'),
            height: 80,
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              // Une signature est un tracé noir sur papier : fond blanc fixe.
              color: Colors.white,
              borderRadius: AppRadius.borderSm,
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: widget.signaturePreview(ref),
          )
        else
          Text(
            "Vous n'avez pas encore de signature enregistrée : vous la "
            "dessinerez à l'étape suivante.",
            key: const ValueKey('recap-no-signature'),
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        if (hasSaved) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _drawnRef != null
                ? 'Signature dessinée pour ce document uniquement : votre '
                      'signature enregistrée ne change pas.'
                : 'Votre signature enregistrée sera utilisée automatiquement.',
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              TextButton(
                key: const ValueKey('recap-draw-other'),
                onPressed: _busy ? null : _drawOther,
                child: const Text(
                  'Dessiner une autre signature pour ce document',
                ),
              ),
              if (_drawnRef != null)
                TextButton(
                  key: const ValueKey('recap-use-saved'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _drawnRef = null),
                  child: const Text('Utiliser ma signature enregistrée'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text("Finaliser et signer l'état des lieux"),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Builder(
            // ⚠️ Pas de LayoutBuilder : l'AlertDialog mesure ses dimensions
            // intrinsèques (IntrinsicWidth), ce que LayoutBuilder interdit.
            builder: (context) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EdlResumeLinesView(lines: widget.resume.lines),
                  const SizedBox(height: AppSpacing.sm),
                  Divider(color: AppColors.outlineVariant),
                  const SizedBox(height: AppSpacing.xs),
                  // Alertes non bloquantes (ex. lignes sans état d'usure).
                  for (var i = 0; i < widget.resume.warnings.length; i++)
                    EdlWarningNote(
                      noteKey: ValueKey('recap-warning-$i'),
                      text: widget.resume.warnings[i],
                    ),
                  for (final txt in widget.resume.consequences)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: AppColors.secondary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(txt, style: AppTypography.bodyMd),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  _signatureBlock(),
                ],
              );
            },
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          style: AppTheme.cancelButtonStyle,
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('recap-confirm'),
          onPressed: (_loading || _busy) ? null : _confirm,
          style: AppTheme.saveButtonStyle,
          child: const Text('Finaliser et signer'),
        ),
      ],
    );
  }
}
