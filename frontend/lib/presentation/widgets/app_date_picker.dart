import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/theme/app_theme.dart';

/// Sélecteur de **date unique** — LE sélecteur de date standard de l'app.
///
/// Même langage visuel que [showEdlDateRangePicker] (pop-up centré, fond flouté,
/// champ de date, calendrier mensuel avec flèches, raccourcis, pied
/// Annuler/Enregistrer), mais en **sélection simple**. À utiliser **partout**
/// à la place de `showDatePicker` natif.
///
/// * **Saisie au clavier** : le champ « DATE » accepte `JJ/MM/AAAA` (les « / »
///   s'insèrent seuls), synchronisé dans les deux sens avec le calendrier.
///   Une date inexistante (31/02) ou hors [firstDate]/[lastDate] est refusée
///   avec un message, et « Enregistrer » reste désactivé.
/// * **Saut mois/année** : toucher « Novembre 2026 » ouvre une liste d'années
///   défilante, puis une grille de mois (comme le sélecteur Material).
/// * La grille fait **toujours 6 lignes** : la flèche « Mois précédent » ne
///   bouge jamais d'un mois à l'autre.
///
/// Paramètres :
/// * [initial] — date **sélectionnée** à l'ouverture (`null` = aucune).
/// * [focusDate] — mois **affiché** à l'ouverture quand [initial] est `null`,
///   SANS rien sélectionner (ex. une date de naissance s'ouvre sur « il y a
///   25 ans » sans pré-remplir une date que la personne n'a jamais choisie).
/// * [showShortcuts] — puces « Aujourd'hui / Demain / Dans 7 j » (défaut
///   `true`). À mettre à `false` pour une date de naissance ou toute date
///   passée lointaine : ces raccourcis n'y ont aucun sens. Voir aussi
///   [showAppBirthDatePicker].
/// * [showFutureShortcuts] — quand les raccourcis sont affichés, retire les
///   deux puces **tournées vers l'avenir** (« Demain », « Dans 7 j ») et ne
///   garde que « Aujourd'hui » : pour une date qui ne peut pas être future
///   (date de paiement, de remise…) sans perdre le raccourci utile. Défaut
///   `true`.
///
/// Retour : la date choisie, ou `null` si annulé.
Future<DateTime?> showAppDatePicker(
  BuildContext context, {
  DateTime? initial,
  DateTime? firstDate,
  DateTime? lastDate,
  DateTime? focusDate,
  bool showShortcuts = true,
  bool showFutureShortcuts = true,
}) {
  return showGeneralDialog<DateTime>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (context, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
    pageBuilder: (context, _, _) => BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      child: Center(
        child: _DatePopup(
          initial: initial,
          firstDate: firstDate,
          lastDate: lastDate,
          focusDate: focusDate,
          showShortcuts: showShortcuts,
          showFutureShortcuts: showFutureShortcuts,
        ),
      ),
    ),
  );
}

/// Date d'ouverture « pertinente » d'une date de naissance : aujourd'hui moins
/// [yearsAgo] ans (25 par défaut), ramenée dans `[firstDate, lastDate]`.
DateTime defaultBirthFocusDate({
  int yearsAgo = 25,
  DateTime? firstDate,
  DateTime? lastDate,
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  var d = DateTime(n.year - yearsAgo, n.month, n.day);
  if (lastDate != null && d.isAfter(lastDate)) d = lastDate;
  if (firstDate != null && d.isBefore(firstDate)) d = firstDate;
  return DateTime(d.year, d.month, d.day);
}

/// [showAppDatePicker] réglé pour une **date de naissance** : sans raccourcis
/// (« Aujourd'hui », « Demain »… n'ont pas de sens), ouvert sur « il y a
/// [yearsAgo] ans » mais **sans rien pré-sélectionner** tant que [initial] est
/// `null`.
Future<DateTime?> showAppBirthDatePicker(
  BuildContext context, {
  DateTime? initial,
  DateTime? firstDate,
  DateTime? lastDate,
  int yearsAgo = 25,
}) {
  return showAppDatePicker(
    context,
    initial: initial,
    firstDate: firstDate ?? DateTime(1920),
    lastDate: lastDate,
    focusDate: defaultBirthFocusDate(
      yearsAgo: yearsAgo,
      firstDate: firstDate ?? DateTime(1920),
      lastDate: lastDate,
    ),
    showShortcuts: false,
  );
}

/// Applique `JJ/MM/AAAA` à ce qui est tapé : chiffres uniquement (8 max), les
/// « / » sont insérés automatiquement.
class _DateMaskFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final d = digits.length > 8 ? digits.substring(0, 8) : digits;
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 4) b.write('/');
      b.write(d[i]);
    }
    final text = b.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Lit strictement `JJ/MM/AAAA` : `null` si incomplet ou si la date n'existe
/// pas (31/02/2020, 00/01/2020…).
@visibleForTesting
DateTime? parseFrenchDate(String text) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final year = int.parse(m.group(3)!);
  if (year < 1000) return null;
  final d = DateTime(year, month, day);
  // Un jour hors du mois (31/02) « déborde » sur le mois suivant : refus.
  if (d.year != year || d.month != month || d.day != day) return null;
  return d;
}

enum _PickerView { days, years, months }

/// Grille d'années défilante, ouverte (via `initialScrollOffset`) sur
/// [currentYear] : la grille est construite paresseusement, sans ça l'année
/// affichée (ex. 1999 dans une liste qui commence en 1920) ne serait même pas
/// dans l'arbre.
class _YearGrid extends StatefulWidget {
  final int firstYear;
  final int lastYear;
  final int currentYear;
  final double rowHeight;
  final double viewportHeight;
  final Widget Function(int year) cellBuilder;
  const _YearGrid({
    super.key,
    required this.firstYear,
    required this.lastYear,
    required this.currentYear,
    required this.rowHeight,
    required this.viewportHeight,
    required this.cellBuilder,
  });

  @override
  State<_YearGrid> createState() => _YearGridState();
}

class _YearGridState extends State<_YearGrid> {
  static const _cols = 4;
  late final ScrollController _ctrl;

  @override
  void initState() {
    super.initState();
    final row = (widget.currentYear - widget.firstYear) ~/ _cols;
    // Centre la ligne de l'année courante dans la fenêtre visible.
    final offset = (row * widget.rowHeight -
            (widget.viewportHeight - widget.rowHeight) / 2)
        .clamp(0.0, double.infinity);
    _ctrl = ScrollController(initialScrollOffset: offset);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      controller: _ctrl,
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _cols,
        mainAxisExtent: widget.rowHeight,
        crossAxisSpacing: 4,
      ),
      itemCount: widget.lastYear - widget.firstYear + 1,
      itemBuilder: (context, i) => widget.cellBuilder(widget.firstYear + i),
    );
  }
}

class _DatePopup extends StatefulWidget {
  final DateTime? initial;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final DateTime? focusDate;
  final bool showShortcuts;
  final bool showFutureShortcuts;
  const _DatePopup({
    this.initial,
    this.firstDate,
    this.lastDate,
    this.focusDate,
    this.showShortcuts = true,
    this.showFutureShortcuts = true,
  });

  @override
  State<_DatePopup> createState() => _DatePopupState();
}

class _DatePopupState extends State<_DatePopup> {
  /// Hauteur d'une ligne du calendrier. La grille fait TOUJOURS 6 lignes
  /// ([_gridHeight]) : sinon la fenêtre (centrée) changeait de hauteur selon
  /// que le mois tient sur 4, 5 ou 6 semaines et la flèche « Mois précédent »
  /// sautait sous le doigt.
  static const double _rowHeight = 44;
  static const double _gridHeight = _rowHeight * 6;

  DateTime? _selected;
  late DateTime _month; // 1er du mois affiché
  _PickerView _view = _PickerView.days;
  late int _pendingYear; // année choisie dans la liste, avant le choix du mois
  late final TextEditingController _fieldCtrl;
  late final FocusNode _fieldFocus;
  String? _fieldError;

  static final _fieldFmt = DateFormat('EEEE dd MMMM yyyy', 'fr');
  static final _monthFmt = DateFormat('MMMM yyyy', 'fr');
  static final _inputFmt = DateFormat('dd/MM/yyyy');

  static DateTime _dOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial != null ? _dOnly(widget.initial!) : null;
    final anchor = _selected ?? widget.focusDate ?? DateTime.now();
    _month = DateTime(anchor.year, anchor.month);
    _pendingYear = _month.year;
    _fieldCtrl = TextEditingController(
        text: _selected != null ? _inputFmt.format(_selected!) : '');
    _fieldFocus = FocusNode();
  }

  @override
  void dispose() {
    _fieldCtrl.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  bool _disabled(DateTime day) {
    if (widget.firstDate != null && day.isBefore(_dOnly(widget.firstDate!))) {
      return true;
    }
    if (widget.lastDate != null && day.isAfter(_dOnly(widget.lastDate!))) {
      return true;
    }
    return false;
  }

  /// Sélectionne [day] (calendrier / raccourci) et recopie dans le champ.
  void _jumpTo(DateTime day) {
    if (_disabled(day)) return;
    final d = _dOnly(day);
    final text = _inputFmt.format(d);
    // Ne réécrit le champ que s'il diffère (évite de se battre avec le curseur).
    if (_fieldCtrl.text != text) {
      _fieldCtrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    setState(() {
      _selected = d;
      _month = DateTime(d.year, d.month);
      _fieldError = null;
    });
  }

  /// Saisie au clavier → met le calendrier à jour.
  void _onTyped(String text) {
    if (text.length < 10) {
      // Incomplète : rien de sélectionné, pas encore d'erreur (on tape).
      setState(() {
        _selected = null;
        _fieldError = null;
      });
      return;
    }
    final d = parseFrenchDate(text);
    if (d == null) {
      setState(() {
        _selected = null;
        _fieldError = 'Date inexistante';
      });
      return;
    }
    if (_disabled(d)) {
      setState(() {
        _selected = null;
        _fieldError = _rangeMessage();
      });
      return;
    }
    setState(() {
      _selected = d;
      _month = DateTime(d.year, d.month);
      _fieldError = null;
    });
  }

  String _rangeMessage() {
    final a = widget.firstDate, b = widget.lastDate;
    if (a != null && b != null) {
      return 'Date hors limites (${_inputFmt.format(a)} – ${_inputFmt.format(b)})';
    }
    if (a != null) return 'Date antérieure au ${_inputFmt.format(a)}';
    if (b != null) return 'Date postérieure au ${_inputFmt.format(b)}';
    return 'Date invalide';
  }

  void _reset() {
    _fieldCtrl.clear();
    setState(() {
      _selected = null;
      _fieldError = null;
    });
    _fieldFocus.requestFocus();
  }

  void _save() {
    if (_selected == null) return;
    Navigator.of(context).pop(_selected);
  }

  int get _firstYear {
    var y = widget.firstDate?.year ?? DateTime.now().year - 100;
    if (_selected != null && _selected!.year < y) y = _selected!.year;
    return y;
  }

  int get _lastYear {
    var y = widget.lastDate?.year ?? DateTime.now().year + 30;
    if (_selected != null && _selected!.year > y) y = _selected!.year;
    return y;
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceContainerLowest,
      borderRadius: AppRadius.borderLg,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(),
              const SizedBox(height: AppSpacing.md),
              _field(),
              const SizedBox(height: AppSpacing.md),
              _monthNav(),
              const SizedBox(height: AppSpacing.sm),
              // Les jours de la semaine gardent leur place (invisibles) dans
              // les vues année/mois : la hauteur de la fenêtre ne change pas.
              Visibility(
                visible: _view == _PickerView.days,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: _weekdays(),
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                key: const Key('date_picker_body'),
                height: _gridHeight,
                child: switch (_view) {
                  _PickerView.days => _grid(),
                  _PickerView.years => _yearList(),
                  _PickerView.months => _monthGrid(),
                },
              ),
              if (widget.showShortcuts) ...[
                const SizedBox(height: AppSpacing.md),
                _quickChips(),
              ],
              const Divider(height: AppSpacing.xl),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Fermer',
        ),
        const Spacer(),
        TextButton(
          onPressed: _reset,
          child: const Text('Réinitialiser'),
        ),
      ],
    );
  }

  /// Champ de SAISIE `JJ/MM/AAAA` (et non plus un simple affichage qui avait
  /// l'air éditable). Une seule ligne d'aide/erreur est toujours réservée :
  /// la fenêtre ne change pas de hauteur quand une erreur apparaît.
  Widget _field() {
    final helper = _selected != null
        ? _capitalize(_fieldFmt.format(_selected!))
        : 'Saisissez la date : JJ/MM/AAAA';
    return TextField(
      key: const Key('date_picker_field'),
      controller: _fieldCtrl,
      focusNode: _fieldFocus,
      keyboardType: TextInputType.number,
      inputFormatters: [_DateMaskFormatter()],
      onChanged: _onTyped,
      onSubmitted: (_) => _save(),
      style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: 'DATE',
        hintText: 'JJ/MM/AAAA',
        prefixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
        helperText: helper,
        errorText: _fieldError,
        errorMaxLines: 1,
        helperMaxLines: 1,
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.primary, width: 1.6),
        ),
      ),
    );
  }

  Widget _monthNav() {
    final label = _capitalize(_monthFmt.format(_month));
    final inDays = _view == _PickerView.days;
    final open = _view != _PickerView.days;
    return Row(
      children: [
        // Le titre est un bouton : il ouvre la liste d'années (saut rapide).
        // `Expanded` (et non `Flexible` + `Spacer`, qui se partageaient l'espace
        // libre à parts égales et tronquaient « Mars 1999 » en « Mars 19… ») :
        // il prend TOUT l'espace laissé par les deux flèches ; l'ellipse
        // n'intervient plus qu'en dernier recours.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              key: const Key('date_picker_title'),
              borderRadius: AppRadius.borderMd,
              onTap: () => setState(() {
                _pendingYear = _month.year;
                _view = open ? _PickerView.days : _PickerView.years;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(label,
                          style: AppTypography.titleLg,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    Icon(open ? Icons.arrow_drop_up : Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Mois précédent',
          onPressed: inDays
              ? () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1))
              : null,
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Mois suivant',
          onPressed: inDays
              ? () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1))
              : null,
        ),
      ],
    );
  }

  Widget _weekdays() {
    const labels = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    return Row(
      children: [
        for (final l in labels)
          Expanded(
            child: Center(
              child: Text(l,
                  style: AppTypography.labelSm
                      .copyWith(color: AppColors.onSurfaceVariant)),
            ),
          ),
      ],
    );
  }

  /// Liste d'années DÉFILANTE (4 par ligne), ouverte sur l'année affichée.
  Widget _yearList() {
    final first = _firstYear, last = _lastYear;
    return _YearGrid(
      key: const Key('date_picker_years'),
      firstYear: first,
      lastYear: last,
      currentYear: _month.year.clamp(first, last),
      rowHeight: _rowHeight,
      viewportHeight: _gridHeight,
      cellBuilder: (year) => _pickerCell(
        label: '$year',
        selected: year == _month.year,
        highlighted: year == DateTime.now().year,
        onTap: () => setState(() {
          _pendingYear = year;
          _view = _PickerView.months;
        }),
      ),
    );
  }

  /// Grille 3×4 des mois de [_pendingYear] ; les mois hors limites sont grisés.
  Widget _monthGrid() {
    return GridView.builder(
      key: const Key('date_picker_months'),
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: _gridHeight / 4,
        crossAxisSpacing: 4,
      ),
      itemCount: 12,
      itemBuilder: (context, i) {
        final m = i + 1;
        return _pickerCell(
          label: _capitalize(
              DateFormat('MMM', 'fr').format(DateTime(_pendingYear, m))),
          selected: _pendingYear == _month.year && m == _month.month,
          disabled: _monthOutOfRange(_pendingYear, m),
          onTap: () => setState(() {
            _month = DateTime(_pendingYear, m);
            _view = _PickerView.days;
          }),
        );
      },
    );
  }

  bool _monthOutOfRange(int year, int month) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0);
    if (widget.firstDate != null && end.isBefore(_dOnly(widget.firstDate!))) {
      return true;
    }
    if (widget.lastDate != null && start.isAfter(_dOnly(widget.lastDate!))) {
      return true;
    }
    return false;
  }

  Widget _pickerCell({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool highlighted = false,
    bool disabled = false,
  }) {
    return Center(
      child: InkWell(
        onTap: disabled ? null : onTap,
        borderRadius: AppRadius.borderFull,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : null,
            borderRadius: AppRadius.borderFull,
            border: !selected && highlighted
                ? Border.all(color: AppColors.primary)
                : null,
          ),
          child: Text(
            label,
            style: AppTypography.bodyMd.copyWith(
              color: disabled
                  ? AppColors.outline
                  : selected
                      ? AppColors.onPrimary
                      : (highlighted ? AppColors.primary : AppColors.onSurface),
              fontWeight: selected || highlighted ? FontWeight.w700 : null,
            ),
          ),
        ),
      ),
    );
  }

  /// Toujours 6 lignes × 7 colonnes (cellules vides comprises).
  Widget _grid() {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1;
    final cells = <Widget>[];
    for (var i = 0; i < 42; i++) {
      final d = i - leading + 1;
      cells.add(d >= 1 && d <= daysInMonth
          ? _dayCell(DateTime(_month.year, _month.month, d))
          : const SizedBox.shrink());
    }
    return Column(
      key: const Key('date_picker_grid'),
      children: [
        for (var r = 0; r < 6; r++)
          SizedBox(
            height: _rowHeight,
            child: Row(children: [
              for (var j = r * 7; j < r * 7 + 7; j++) Expanded(child: cells[j]),
            ]),
          ),
      ],
    );
  }

  Widget _dayCell(DateTime day) {
    final selected = _selected != null && _same(day, _selected!);
    final isToday = _same(day, DateTime.now());
    final disabled = _disabled(day);
    return InkWell(
      key: Key('date_picker_day_${day.day}'),
      onTap: disabled ? null : () => _jumpTo(day),
      child: Center(
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: selected
              ? BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)
              : (isToday
                  ? BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.primary))
                  : null),
          child: Text(
            '${day.day}',
            style: AppTypography.bodyMd.copyWith(
              color: disabled
                  ? AppColors.outline
                  : selected
                      ? AppColors.onPrimary
                      : (isToday ? AppColors.primary : AppColors.onSurface),
              fontWeight: selected || isToday ? FontWeight.w700 : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickChips() {
    final today = _dOnly(DateTime.now());
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        _chip("Aujourd'hui", _selected != null && _same(_selected!, today),
            () => _jumpTo(today)),
        if (widget.showFutureShortcuts) ...[
          _chip(
              'Demain',
              _selected != null &&
                  _same(_selected!, today.add(const Duration(days: 1))),
              () => _jumpTo(today.add(const Duration(days: 1)))),
          _chip(
              'Dans 7 j',
              _selected != null &&
                  _same(_selected!, today.add(const Duration(days: 7))),
              () => _jumpTo(today.add(const Duration(days: 7)))),
        ],
      ],
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.borderFull,
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : null,
          borderRadius: AppRadius.borderFull,
          border: Border.all(
              color: active ? AppColors.primary : AppColors.outlineVariant),
        ),
        child: Text(label,
            style: AppTypography.labelMd.copyWith(
              color: active ? AppColors.onPrimary : AppColors.onSurface,
              fontWeight: FontWeight.w600,
            )),
      ),
    );
  }

  /// Boutons seuls, dans un `Wrap` : sur un écran très étroit (ou une police
  /// agrandie) « Enregistrer » passe sous « Annuler » au lieu de déborder.
  /// L'ancien libellé « Date sélectionnée / Aucune date » est supprimé : la
  /// ligne d'aide du champ (date en toutes lettres, ou consigne de saisie)
  /// dit déjà la même chose.
  Widget _footer() {
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton.icon(
          onPressed: _selected == null ? null : _save,
          style: AppTheme.saveButtonStyle,
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Enregistrer'),
        ),
      ],
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}
