import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:habitafrance/data/datasources/inventaire.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/models/inventaire.dart';
import 'package:habitafrance/presentation/widgets/field_help_icon.dart';
import 'package:habitafrance/presentation/widgets/photo_picker_field.dart';
import 'package:habitafrance/presentation/widgets/quantity_stepper.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/currency.dart';
import 'package:habitafrance/utils/meuble_search.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Pop-up « Ajouter un électroménager » : reprend les champs du formulaire
/// d'article (nom via autocomplete Meubles_Reference, quantité, valeur,
/// description, photos) **sans** le sélecteur d'immeuble — l'article est
/// rattaché automatiquement à l'immeuble en cours de création.
///
/// Ne touche pas la base : renvoie un [ArticleDraft] (les photos sont déjà
/// uploadées dans le bucket public `photos`).
///
/// [onAjouterEtContinuer] (optionnel) ajoute le bouton **« Ajouter et
/// continuer »** : l'article est remis à l'appelant, le formulaire se vide et
/// reste ouvert pour le suivant (confirmation discrète « Article ajouté »).
/// Sans lui, le pop-up garde son comportement d'origine (un article, puis
/// fermeture). Si le callback lève une exception, rien n'est vidé et l'erreur
/// est affichée.
Future<ArticleDraft?> showElectromenagerDialog(
  BuildContext context, {
  Future<void> Function(ArticleDraft article)? onAjouterEtContinuer,
  @visibleForTesting
  Future<List<MeubleReferenceModel>> Function()? refsLoader,
}) {
  return showDialog<ArticleDraft>(
    context: context,
    builder: (_) => Dialog(
      child: ElectromenagerForm(
        onAjouterEtContinuer: onAjouterEtContinuer,
        refsLoader: refsLoader,
      ),
    ),
  );
}

/// Corps du pop-up (public pour les tests de widget).
@visibleForTesting
class ElectromenagerForm extends StatefulWidget {
  final Future<void> Function(ArticleDraft article)? onAjouterEtContinuer;

  /// Source du catalogue (défaut : `InventaireDatasource.listMeubleReferences`).
  final Future<List<MeubleReferenceModel>> Function()? refsLoader;

  const ElectromenagerForm({
    super.key,
    this.onAjouterEtContinuer,
    this.refsLoader,
  });

  @override
  State<ElectromenagerForm> createState() => _ElectromenagerFormState();
}

class _ElectromenagerFormState extends State<ElectromenagerForm> {
  late final Future<List<MeubleReferenceModel>> _refsFuture;

  MeubleReferenceModel? _ref;
  String _nom = '';
  int _quantite = 1;
  List<String> _photos = [];
  final _valeurCtrl = TextEditingController();
  final _valeurAchatCtrl = TextEditingController();
  DateTime? _dateAcquisition;
  final _descCtrl = TextEditingController();

  /// Incrémenté à chaque « Ajouter et continuer » : re-clé les champs qui
  /// gardent leur propre état (autocomplete du nom, photos) pour les vider.
  int _generation = 0;

  /// Nombre d'articles ajoutés pendant cette ouverture (« Ajouter et continuer »).
  int _ajoutes = 0;

  /// Nom du dernier article ajouté — alimente la confirmation discrète.
  String? _dernierAjoute;
  bool _busy = false;

  /// Ne garde que les meubles de la catégorie « Électroménager »
  /// (comparaison insensible à la casse/aux accents).
  static bool _isElectro(MeubleReferenceModel r) {
    final c = (r.categorie ?? '').toLowerCase();
    return c.contains('lectrom'); // « électroménager » / « electromenager »
  }

  @override
  void initState() {
    super.initState();
    _refsFuture =
        (widget.refsLoader ?? InventaireDatasource.listMeubleReferences)();
  }

  @override
  void dispose() {
    _valeurCtrl.dispose();
    _valeurAchatCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  /// L'article saisi, ou null (avec un message) si le nom manque.
  ArticleDraft? _collect() {
    final nom = _nom.trim();
    if (nom.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Saisissez le nom de l'électroménager.")),
      );
      return null;
    }
    return ArticleDraft(
      ref: _ref,
      nomCustom: _ref == null ? nom : null,
      quantite: _quantite,
      valeur: parseEuros(_valeurCtrl.text),
      description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
      photos: _photos,
      valeurAchat: parseEuros(_valeurAchatCtrl.text),
      dateAcquisition: _dateAcquisition,
    );
  }

  void _save() {
    final article = _collect();
    if (article != null) Navigator.pop(context, article);
  }

  /// Remet l'article à l'appelant, puis vide le formulaire sans le fermer.
  Future<void> _saveAndContinue() async {
    final article = _collect();
    if (article == null || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.onAjouterEtContinuer!(article);
      if (!mounted) return;
      setState(() {
        _ajoutes++;
        _dernierAjoute = article.displayNom;
        _ref = null;
        _nom = '';
        _quantite = 1;
        _photos = [];
        _dateAcquisition = null;
        _valeurCtrl.clear();
        _valeurAchatCtrl.clear();
        _descCtrl.clear();
        _generation++;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: FutureBuilder<List<MeubleReferenceModel>>(
          future: _refsFuture,
          builder: (context, snap) {
            final refs =
                (snap.data ?? const <MeubleReferenceModel>[])
                    .where(_isElectro)
                    .toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.kitchen_outlined),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text('Ajouter un électroménager',
                          style: AppTypography.titleLg),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: _ajoutes > 0 ? 'Fermer' : 'Annuler',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // ── Nom (autocomplete Meubles_Reference) ──────────────
                Autocomplete<MeubleReferenceModel>(
                  key: ValueKey('electro_nom_$_generation'),
                  displayStringForOption: (r) => r.nom,
                  // Sans accents + synonymes (« frigo » → Réfrigérateur).
                  optionsBuilder: (tev) =>
                      filterMeubleRefs(refs, tev.text, limit: 30),
                  onSelected: (r) => setState(() {
                    _ref = r;
                    _nom = r.nom;
                  }),
                  fieldViewBuilder: (ctx, ctrl, focus, submit) => TextField(
                    controller: ctrl,
                    focusNode: focus,
                    decoration: const InputDecoration(
                      labelText: "Nom de l'électroménager",
                      hintText: 'Saisir ou choisir un nom…',
                    ),
                    onChanged: (v) {
                      final match = exactMeubleRef(refs, v);
                      setState(() {
                        _nom = v;
                        _ref = match;
                      });
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                Row(
                  children: [
                    Text('Quantité', style: AppTypography.labelMd),
                    const SizedBox(width: AppSpacing.md),
                    QuantityStepper(
                      value: _quantite,
                      onChanged: (v) => setState(() => _quantite = v),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                TextField(
                  controller: _valeurCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Valeur (€)',
                    prefixText: '€ ',
                    suffixIcon: fieldHelpIcon(
                      'Valeur actuelle (de remplacement) du bien, '
                      "affichée dans l'inventaire.",
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                TextField(
                  controller: _valeurAchatCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: "Valeur d'achat (€) — vétusté",
                    prefixText: '€ ',
                    suffixIcon: fieldHelpIcon(
                      "Prix d'achat d'origine. Avec la date d'acquisition, "
                      'sert au calcul de la vétusté (abattement) lors d\'un '
                      'état des lieux de sortie.',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                InkWell(
                  onTap: () async {
                    final d = await showAppDatePicker(
                      context,
                      initial: _dateAcquisition ?? DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (d != null) setState(() => _dateAcquisition = d);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: "Date d'acquisition",
                      prefixIcon: Icon(Icons.event_outlined),
                    ),
                    child: Text(
                      _dateAcquisition != null
                          ? '${_dateAcquisition!.day.toString().padLeft(2, '0')}/${_dateAcquisition!.month.toString().padLeft(2, '0')}/${_dateAcquisition!.year}'
                          : 'Sélectionner…',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                PhotoPickerField(
                  key: ValueKey('electro_photos_$_generation'),
                  folder: 'photos',
                  initialPhotos: _photos,
                  onChanged: (urls) => _photos = urls,
                ),
                const SizedBox(height: AppSpacing.lg),

                // Confirmation discrète du dernier ajout (le pop-up reste
                // ouvert : un snackbar passerait derrière lui).
                if (_dernierAjoute != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Row(
                      key: const ValueKey('electro_article_ajoute'),
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            _ajoutes > 1
                                ? 'Article ajouté : $_dernierAjoute '
                                      '($_ajoutes ajoutés)'
                                : 'Article ajouté : $_dernierAjoute',
                            style: AppTypography.labelSm.copyWith(
                              color: AppColors.success,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],

                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (widget.onAjouterEtContinuer != null)
                      AppButton.edit(
                        icon: Icons.playlist_add,
                        label: 'Ajouter et continuer',
                        size: AppButtonSize.compact,
                        onPressed: _busy ? null : _saveAndContinue,
                      ),
                    AppButton.save(
                      label: 'Enregistrer',
                      size: AppButtonSize.compact,
                      onPressed: _busy ? null : _save,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
