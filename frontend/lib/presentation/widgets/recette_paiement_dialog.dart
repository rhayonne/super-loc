import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

// Dialogue « Marquer reçu » (W4-2) : date de réception, mode de règlement,
// montant reçu (inférieur au dû = paiement partiel). La logique de validation
// et de calcul du nouvel état est **pure** (testée sans widget) et le sélecteur
// de date est injectable.

final _dateFmt = DateFormat('dd/MM/yyyy');
final _eurFmt = NumberFormat.currency(
  locale: 'fr_FR',
  symbol: '€',
  decimalDigits: 2,
);

double _r2(double v) => (v * 100).roundToDouble() / 100;
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Ce que l'utilisateur a saisi dans le dialogue.
class PaiementInput {
  final DateTime date;
  final String mode;

  /// Montant reçu **lors de ce paiement** (pas le cumul).
  final double montant;
  const PaiementInput({
    required this.date,
    required this.mode,
    required this.montant,
  });
}

/// Nouvel état d'une recette après [PaiementInput] — prêt pour
/// `RecettesDatasource.recordPayment`.
class PaiementUpdate {
  /// `recu` si soldé ; sinon le statut d'origine (jamais de statut `partiel`).
  final String statut;
  final DateTime date;
  final String mode;

  /// Cumul encaissé (acomptes précédents + ce paiement).
  final double montantRecuTotal;
  final bool solde;
  const PaiementUpdate({
    required this.statut,
    required this.date,
    required this.mode,
    required this.montantRecuTotal,
    required this.solde,
  });
}

/// Lit un montant saisi à la française : « 450 », « 450,5 », « 1 234,56 »,
/// « 450.00 », « 450,00 € ». `null` si illisible.
double? parseMontant(String text) {
  var t = text
      .replaceAll('€', '')
      .replaceAll(RegExp(r'[\s  ]'), '')
      .replaceAll(',', '.');
  if (t.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(t)) return null;
  return double.tryParse(t);
}

/// Résultat de validation : [erreurs] bloquantes, [avertissement] non
/// bloquant, [info] (paiement partiel).
class PaiementValidation {
  final String? montantError;
  final String? dateError;
  final String? modeError;
  final String? dateWarning;
  final String? partielInfo;
  const PaiementValidation({
    this.montantError,
    this.dateError,
    this.modeError,
    this.dateWarning,
    this.partielInfo,
  });

  bool get isValid =>
      montantError == null && dateError == null && modeError == null;
}

/// Règles du dialogue (pure).
///  * montant : > 0 et ≤ reste dû ;
///  * date : obligatoire, pas dans le futur ; antérieure à l'échéance =
///    **avertissement** seulement (un dépôt est souvent payé avant le bail) ;
///  * mode : obligatoire ;
///  * montant < reste dû → info « paiement partiel ».
PaiementValidation validatePaiement({
  required RecetteModel recette,
  required String montantText,
  required DateTime? date,
  required String? mode,
  required DateTime today,
}) {
  final solde = recette.solde;
  final m = parseMontant(montantText);
  String? montantError;
  String? partiel;
  if (m == null) {
    montantError = 'Saisissez un montant valide (ex. 450,00).';
  } else if (m <= 0) {
    montantError = 'Le montant doit être supérieur à 0.';
  } else if (_r2(m) > solde + 0.005) {
    montantError = 'Le montant dépasse le solde dû (${_eurFmt.format(solde)}).';
  } else if (_r2(m) < solde - 0.005) {
    partiel =
        'Paiement partiel : il restera '
        '${_eurFmt.format(_r2(solde - m))} à '
        '${recette.isRemboursement ? 'payer' : 'recevoir'}.';
  }

  String? dateError;
  String? dateWarning;
  if (date == null) {
    dateError = 'Choisissez une date.';
  } else if (_day(date).isAfter(_day(today))) {
    dateError = 'La date ne peut pas être dans le futur.';
  } else if (_day(date).isBefore(_day(recette.dateEcheance))) {
    dateWarning =
        'Cette date est antérieure à l\'échéance '
        '(${_dateFmt.format(recette.dateEcheance)}). Vous pouvez continuer.';
  }

  final modeError = (mode == null || !kModesPaiement.containsKey(mode))
      ? 'Choisissez un mode de paiement.'
      : null;

  return PaiementValidation(
    montantError: montantError,
    dateError: dateError,
    modeError: modeError,
    dateWarning: dateWarning,
    partielInfo: partiel,
  );
}

/// Nouvel état de [recette] après encaissement de [input] (pure).
PaiementUpdate computePaiementUpdate(
  RecetteModel recette,
  PaiementInput input,
) {
  final total = _r2(recette.montantRecuEffectif + input.montant);
  final solde = total >= _r2(recette.montant) - 0.005;
  return PaiementUpdate(
    statut: solde ? 'recu' : recette.statut,
    date: input.date,
    mode: input.mode,
    montantRecuTotal: total,
    solde: solde,
  );
}

/// Sélecteur de date injectable (tests) — défaut : [showAppDatePicker].
typedef RecetteDatePicker = Future<DateTime?> Function(
  BuildContext context,
  DateTime initial,
  DateTime first,
  DateTime last,
);

Future<DateTime?> _defaultPicker(
  BuildContext c,
  DateTime initial,
  DateTime first,
  DateTime last,
) => showAppDatePicker(c, initial: initial, firstDate: first, lastDate: last);

/// Ouvre le dialogue ; retourne la saisie validée ou `null` si annulé.
Future<PaiementInput?> showRecettePaiementDialog(
  BuildContext context,
  RecetteModel recette, {
  DateTime? now,
  RecetteDatePicker? pickDate,
}) {
  return showDialog<PaiementInput>(
    context: context,
    builder: (_) =>
        RecettePaiementDialog(recette: recette, now: now, pickDate: pickDate),
  );
}

class RecettePaiementDialog extends StatefulWidget {
  final RecetteModel recette;
  final DateTime? now;
  final RecetteDatePicker? pickDate;
  const RecettePaiementDialog({
    super.key,
    required this.recette,
    this.now,
    this.pickDate,
  });

  @override
  State<RecettePaiementDialog> createState() => _RecettePaiementDialogState();
}

class _RecettePaiementDialogState extends State<RecettePaiementDialog> {
  late final DateTime _today = _day(widget.now ?? DateTime.now());
  late DateTime _date = _today;
  String? _mode;
  late final TextEditingController _montantCtrl;
  bool _submitted = false;

  RecetteModel get _r => widget.recette;

  @override
  void initState() {
    super.initState();
    // Défaut = le reste dû (pour un 1er paiement : le montant de l'échéance).
    _montantCtrl = TextEditingController(
      text: _r.solde.toStringAsFixed(2).replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    _montantCtrl.dispose();
    super.dispose();
  }

  PaiementValidation get _v => validatePaiement(
    recette: _r,
    montantText: _montantCtrl.text,
    date: _date,
    mode: _mode,
    today: _today,
  );

  Future<void> _choisirDate() async {
    final picker = widget.pickDate ?? _defaultPicker;
    final d = await picker(context, _date, DateTime(_today.year - 2), _today);
    if (d != null && mounted) setState(() => _date = _day(d));
  }

  void _valider() {
    setState(() => _submitted = true);
    final v = _v;
    if (!v.isValid) return;
    Navigator.pop(
      context,
      PaiementInput(
        date: _date,
        mode: _mode!,
        montant: _r2(parseMontant(_montantCtrl.text)!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final rembours = _r.isRemboursement;
    final width = (MediaQuery.sizeOf(context).width - 80).clamp(260.0, 420.0);
    final labelStyle = AppTypography.labelMd.copyWith(
      color: AppColors.onSurfaceVariant,
    );
    return AlertDialog(
      title: Text(rembours ? 'Marquer payé' : 'Marquer reçu'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Rappel de la ligne : sans lui, deux lignes de même montant
              // restent indiscernables.
              Text(
                _r.libelle,
                style: AppTypography.bodyMd.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [
                  'Échéance ${_dateFmt.format(_r.dateEcheance)}',
                  _eurFmt.format(_r.montant),
                  if (_r.isPartiel)
                    'déjà reçu ${_eurFmt.format(_r.montantRecuEffectif)}',
                ].join(' · '),
                style: AppTypography.dataSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              if (_r.locataireNom != null)
                Text(
                  _r.locataireNom!,
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: AppSpacing.md),

              // Le libellé vit DANS le champ (`labelText`) : il reste lisible
              // au focus, lu par les lecteurs d'écran, et le champ « date » est
              // annoncé comme un bouton qui ouvre un calendrier.
              Semantics(
                button: true,
                label: rembours ? 'Date de paiement' : 'Date de réception',
                value: _dateFmt.format(_date),
                hint: 'Ouvre le calendrier',
                excludeSemantics: true,
                onTap: _choisirDate,
                child: InkWell(
                  key: const Key('paiement_date'),
                  onTap: _choisirDate,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: rembours
                          ? 'Date de paiement'
                          : 'Date de réception',
                      isDense: true,
                      suffixIcon: const Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                      ),
                      errorText: _submitted ? v.dateError : null,
                    ),
                    child: Text(
                      _dateFmt.format(_date),
                      style: AppTypography.dataMd,
                    ),
                  ),
                ),
              ),
              if (v.dateWarning != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    v.dateWarning!,
                    key: const Key('paiement_date_warning'),
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),

              Text('Mode de paiement', style: labelStyle),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final e in kModesPaiement.entries)
                    ChoiceChip(
                      key: Key('mode_${e.key}'),
                      label: Text(e.value),
                      selected: _mode == e.key,
                      onSelected: (_) => setState(() => _mode = e.key),
                    ),
                ],
              ),
              if (_submitted && v.modeError != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    v.modeError!,
                    key: const Key('paiement_mode_error'),
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),

              TextField(
                key: const Key('paiement_montant'),
                controller: _montantCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: AppTypography.dataMd,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: rembours ? 'Montant payé (€)' : 'Montant reçu (€)',
                  isDense: true,
                  suffixText: '€',
                  errorText: v.montantError,
                ),
              ),
              if (v.partielInfo != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    v.partielInfo!,
                    key: const Key('paiement_partiel_info'),
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.secondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        AppButton.cancel(
          label: 'Annuler',
          onPressed: () => Navigator.pop(context),
        ),
        AppButton.save(label: 'Enregistrer', onPressed: _valider),
      ],
    );
  }
}
