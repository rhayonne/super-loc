import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/presentation/home/listings_model.dart' show ChambreListing;
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_charge.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/presentation/widgets/listing_type_badge.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Card visual de um quarto na grid pública.
class ChambreCard extends StatefulWidget {
  final ChambreModel chambre;
  final VoidCallback onTap;

  /// Équipements à afficher (articles d'inventaire « dans l'annonce » de cette
  /// chambre). Vide = aucun chip d'équipement.
  final List<String> equipementLabels;

  /// Charges locatives associées à cette chambre.
  final List<ChambreChargeModel> charges;

  /// Disponibilité (RPC `chambre_disponibilite`) — `null` = pas encore chargée
  /// (aucun badge affiché). Quand la chambre est louée, affiche la date de
  /// libération connue ou « Actuellement louée » si elle est inconnue.
  final ChambreDisponibiliteModel? disponibilite;

  /// true = superpose un badge « Colocation » sur la photo (grille mixte de
  /// la home, où Location et Colocation apparaissent ensemble).
  final bool showTypeBadge;

  const ChambreCard({
    super.key,
    required this.chambre,
    required this.onTap,
    this.equipementLabels = const [],
    this.charges = const [],
    this.disponibilite,
    this.showTypeBadge = false,
  });

  @override
  State<ChambreCard> createState() => _ChambreCardState();
}

class _ChambreCardState extends State<ChambreCard> {
  /// Máximo de chips de équipements listados antes do indicador "+N".
  static const _maxOptionChips = 4;

  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final chambre = widget.chambre;
    final onTap = widget.onTap;
    final equipementLabels = widget.equipementLabels;
    final charges = widget.charges;
    final disponibilite = widget.disponibilite;

    // Photo principale d'abord — même ordre que la fiche détail et la carte
    // (`ChambreListing.photos`), pas simplement la 1re de la liste.
    final cover = ChambreListing(chambre).photos.firstOrNull;

    // Conditions connues (Meublée / Dépôt / Bail) : en tête des puces, avant
    // les équipements — c'est ce que le visiteur compare d'abord.
    final conditions = chambreConditionChips(chambre);
    final shown = equipementLabels.take(_maxOptionChips).toList();
    final extra = equipementLabels.length - shown.length;

    // Résumé des charges (inclus + variable + fixe avec montant)
    final inclus = charges.where((c) => c.type == 'inclus').toList();
    final hasVar = charges.any((c) => c.type == 'variable');
    final fixe = charges.where((c) => c.type == 'fixe').toList();
    final totalFixe = fixe.fold<double>(0, (s, c) => s + (c.montant ?? 0));

    // Survol : la carte se soulève légèrement + ombre portée (feedback subtil).
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _hover ? -6 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: AppRadius.borderLg,
          boxShadow: _hover
              ? [
                  BoxShadow(
                    color: AppColors.onSurface.withValues(alpha: 0.18),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ]
              : const [],
        ),
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            // Un seul arrêt de focus par annonce : le bouton « Voir détails »
            // (libellé explicite, activable au clavier) porte le focus ; la
            // surface de la carte reste cliquable à la souris/au doigt.
            canRequestFocus: false,
            child: LayoutBuilder(
              builder: (context, cell) {
                final photo = Stack(
                  fit: StackFit.expand,
                  children: [
                    cover != null
                        ? PublicPhoto(
                            url: cover,
                            placeholder: (_) =>
                                Container(color: AppColors.surfaceContainerLow),
                            errorWidget: (_) => _placeholder(),
                          )
                        : _placeholder(),
                    if (widget.showTypeBadge || disponibilite != null)
                      Positioned(
                        top: AppSpacing.sm,
                        left: AppSpacing.sm,
                        right: AppSpacing.sm,
                        child: Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            if (widget.showTypeBadge)
                              const ListingTypeBadge(
                                type: ListingType.colocation,
                              ),
                            if (disponibilite != null)
                              DisponibiliteBadge.of(disponibilite, chambre),
                          ],
                        ),
                      ),
                  ],
                );

                // Padding vertical réduit + densité compacte (44pt) : évitait
                // le débordement de 16px en bas de la carte.
                final bouton = Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    _boutonPadTop,
                    AppSpacing.md,
                    _boutonPadBottom,
                  ),
                  child: AppButton.primary(
                    size: AppButtonSize.compact,
                    fullWidth: true,
                    icon: Icons.remove_red_eye,
                    label: 'Voir détails',
                    onPressed: onTap,
                  ),
                );

                // Hauteur de cellule inconnue (hors grille) : photo 16:9 puis
                // contenu à sa hauteur naturelle.
                if (!cell.hasBoundedHeight) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(aspectRatio: 16 / 9, child: photo),
                      _contenu(
                        tight: false,
                        chambre: chambre,
                        charges: charges,
                        conditions: conditions,
                        shown: shown,
                        extra: extra,
                        inclus: inclus.length,
                        hasVar: hasVar,
                        totalFixe: totalFixe,
                      ),
                      bouton,
                    ],
                  );
                }

                // Cellule de grille à hauteur FIXE : le contenu prend sa
                // hauteur naturelle, plafonnée à ce qui reste sous une photo
                // 16:9, et c'est la **photo** qui absorbe le surplus. Avant,
                // la photo était figée en 16:9 et le surplus (≈ 50 px sur une
                // carte étroite ou sans charges) restait en trou entre
                // l'adresse et les puces.
                final photoMin = cell.maxWidth * 9 / 16;
                final contenuMax =
                    (cell.maxHeight - photoMin - _boutonHauteur).clamp(
                      0.0,
                      double.infinity,
                    );
                // Cellule basse (téléphone, 2 colonnes) : nom + loyer
                // d'abord ; adresse et charges (répétées sur la fiche)
                // cèdent la place plutôt que de déborder.
                final tight = contenuMax - _contenuPadV < 100;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: photo),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: contenuMax),
                      child: _contenu(
                        tight: tight,
                        chambre: chambre,
                        charges: charges,
                        conditions: conditions,
                        shown: shown,
                        extra: extra,
                        inclus: inclus.length,
                        hasVar: hasVar,
                        totalFixe: totalFixe,
                      ),
                    ),
                    bouton,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static const double _boutonPadTop = AppSpacing.sm;
  static const double _boutonPadBottom = AppSpacing.md;

  /// Hauteur du bloc bouton (bouton compact + ses marges) — sert à calculer
  /// ce qui reste au contenu sous une photo 16:9.
  static double get _boutonHauteur =>
      AppButtonSizes.compact.height + _boutonPadTop + _boutonPadBottom;

  static const double _contenuPadTop = AppSpacing.sm;
  static const double _contenuPadBottom = AppSpacing.xs;
  static const double _contenuPadV = _contenuPadTop + _contenuPadBottom;

  /// Nom, loyer, adresse, charges et puces — à sa hauteur naturelle
  /// (`mainAxisSize.min`). Les puces sont le seul élément compressible
  /// (`Flexible` + `ClipRect`) : si la place manque, elles sont rognées
  /// plutôt que de faire déborder la carte.
  Widget _contenu({
    required bool tight,
    required ChambreModel chambre,
    required List<ChambreChargeModel> charges,
    required List<String> conditions,
    required List<String> shown,
    required int extra,
    required int inclus,
    required bool hasVar,
    required double totalFixe,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        _contenuPadTop,
        AppSpacing.md,
        _contenuPadBottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chambre.roomName,
            style: AppTypography.titleLg,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          // Loyer en évidence (rien si inconnu — jamais « null € »).
          if (hasLoyer(chambre.prixLoyer)) LoyerText(prix: chambre.prixLoyer),
          if (chambre.immeubleName != null && !tight) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              chambre.immeubleAddress != null
                  ? '${chambre.immeubleName} • ${chambre.immeubleAddress}'
                  : chambre.immeubleName!,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // ── Badge charges ───────────────────────────────────────────────
          if (charges.isNotEmpty && !tight) ...[
            const SizedBox(height: AppSpacing.xs),
            _ChargesBadge(
              inclus: inclus,
              hasVariable: hasVar,
              totalFixe: totalFixe,
            ),
          ],

          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: ClipRect(
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (chambre.m2 != null)
                    _Pill(label: '${chambre.m2!.toStringAsFixed(0)} m²'),
                  ...conditions.map((l) => _Pill(label: l)),
                  ...shown.map((l) => _Pill(label: l)),
                  if (extra > 0) _Pill(label: '+$extra', highlighted: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholder() => Container(
    color: AppColors.surfaceContainerLow,
    child: Icon(Icons.bed_outlined, size: 48, color: AppColors.outline),
  );
}

// ─────────────────────────────────────────────────────────────────────────────

/// Badge synthétique indiquant si des charges sont incluses ou leur montant total.
class _ChargesBadge extends StatelessWidget {
  final int inclus;
  final bool hasVariable;
  final double totalFixe;

  const _ChargesBadge({
    required this.inclus,
    required this.hasVariable,
    required this.totalFixe,
  });

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color bg;
    final Color fg;

    if (inclus > 0 && totalFixe == 0 && !hasVariable) {
      label = 'Charges incluses';
      bg = AppColors.tertiaryFixed;
      fg = AppColors.onTertiaryFixedVariant;
    } else if (inclus > 0 && totalFixe > 0) {
      label = 'Incluses + ${totalFixe.toStringAsFixed(0)} €/mois';
      bg = AppColors.tertiaryFixed;
      fg = AppColors.onTertiaryFixedVariant;
    } else if (inclus > 0 && hasVariable) {
      label = 'Incluses + variables';
      bg = AppColors.tertiaryFixed;
      fg = AppColors.onTertiaryFixedVariant;
    } else if (hasVariable && totalFixe > 0) {
      label = 'Variables + ${totalFixe.toStringAsFixed(0)} €/mois';
      bg = AppColors.surfaceContainerHigh;
      fg = AppColors.onSurface;
    } else if (hasVariable) {
      label = 'Charges variables';
      bg = AppColors.surfaceContainerHigh;
      fg = AppColors.onSurface;
    } else {
      label = '${totalFixe.toStringAsFixed(0)} €/mois de charges';
      bg = AppColors.surfaceContainerHigh;
      fg = AppColors.onSurface;
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.borderFull),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined, size: 12, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: AppTypography.labelSm.copyWith(color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Pill extends StatelessWidget {
  final String label;
  final bool highlighted;

  const _Pill({required this.label, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.primary : AppColors.primaryFixed,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(
        label,
        style: AppTypography.labelSm.copyWith(
          color: highlighted
              ? AppColors.onPrimary
              : AppColors.onPrimaryFixedVariant,
        ),
      ),
    );
  }
}
