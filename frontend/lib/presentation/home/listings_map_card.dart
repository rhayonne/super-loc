import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/photo_carousel.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// L'aperçu d'une annonce, ouvert **au-dessus du marqueur** cliqué sur la
/// carte (via `flutter_map_marker_popup`, voir `ListingsMapView`).
///
/// Volontairement plus court que la fiche détail : on est en train de balayer
/// une zone, pas de lire une fiche. **Carrousel de photos** ([PhotoCarousel] —
/// le même composant que les fiches détail, « réutiliser en toute galerie »
/// est la règle du projet), intitulé, lieu, **puces** (surface, meublé, dépôt,
/// durée du bail), **disponibilité** (badge sur la photo), prix, et un bouton
/// pour ouvrir la vraie fiche.
///
/// Prix, puces et disponibilité passent par les **mêmes fonctions** que
/// `ChambreCard` (`chambre_conditions.dart`) : la popup et la carte de la
/// liste ne peuvent pas se contredire (« 450,00 € » ici, « 450 € » là).
class ListingMapCard extends StatelessWidget {
  /// Hauteur d'une page du carrousel de chambres ([ListingMapHeroCard]) — de
  /// quoi loger le contenu le plus haut (sous-titre sur 2 lignes + puces +
  /// prix). Vit ici parce que c'est le contenu de CETTE carte qui la dicte.
  static const double heroPageHeight = 332;

  /// Hauteur approximative de la fiche simple (photo + textes + boutons) —
  /// sert à `ListingsMapView` pour décaler le centre de la carte afin que la
  /// fiche entière tienne dans le cadre. Une estimation suffit : l'écart réel
  /// (sous-titre sur 1 ou 2 lignes, puces présentes ou non) reste sous 40 px.
  static const double estimatedHeight = 320;

  /// Hauteur de la rangée de puces : une seule ligne, le surplus est rogné —
  /// la hauteur de la popup reste prévisible (le hero a une hauteur fixe).
  static const double _chipsHeight = 24;

  /// Puces de l'annonce : surface puis conditions connues.
  static List<String> chipsOf(ListingItem item) => switch (item) {
    ChambreListing(chambre: final c) => [
      if (c.m2 != null) '${c.m2!.toStringAsFixed(0)} m²',
      ...chambreConditionChips(c),
    ],
    ImmeubleListing(immeuble: final i) => [
      if (i.totalM2 != null) '${i.totalM2!.toStringAsFixed(0)} m²',
      if (i.locationMeuble != null)
        i.locationMeuble! ? 'Meublé' : 'Non meublé',
    ],
  };

  final ListingItem item;

  /// Largeur maximale — bornée à l'écran par l'appelant (une popup peut
  /// déborder près d'un bord d'écran étroit).
  final double maxWidth;

  final VoidCallback onClose;
  final VoidCallback onOpen;

  /// Ouvre le dialogue « D'où partez-vous ? » puis trace l'itinéraire sur la
  /// carte. `null` masque le bouton (pas de coordonnées connues pour ce bien).
  final VoidCallback? onItineraire;

  /// false quand la carte est une page d'un [ListingMapHeroCard] (plusieurs
  /// chambres du même immeuble) : le bouton fermer, alors unique, vit au
  /// niveau du hero, pas répété sur chaque page du carrousel.
  final bool showCloseButton;

  /// false quand la carte est nichée dans un [ListingMapHeroCard] — le cadre
  /// (bordure/ombre/largeur) appartient alors au hero, une carte à l'intérieur
  /// d'une carte doublerait le contour.
  final bool decorated;

  const ListingMapCard({
    super.key,
    required this.item,
    required this.onClose,
    required this.onOpen,
    this.onItineraire,
    this.maxWidth = 300,
    this.showCloseButton = true,
    this.decorated = true,
  });

  @override
  Widget build(BuildContext context) {
    final colocation = item is ChambreListing;
    final chips = chipsOf(item);
    final listing = item;

    // Page d'un hero (`decorated: false`) : la hauteur est FIXE
    // ([heroPageHeight]), dictée par la chambre au contenu le plus haut. Une
    // chambre plus sobre laissait un vide sous ses boutons ; ils sont donc
    // ancrés en bas de la page (juste au-dessus des puces de pagination), et
    // l'espace libre se place entre le texte et eux.
    final fillHeight = !decorated;

    final buttons = Row(
      children: [
        Expanded(
          child: AppButton.primary(
            size: AppButtonSize.compact,
            icon: Icons.visibility_outlined,
            label: 'Voir détails',
            fullWidth: true,
            onPressed: onOpen,
          ),
        ),
        if (onItineraire != null) ...[
          const SizedBox(width: AppSpacing.xs),
          AppButton.document(
            size: AppButtonSize.compact,
            icon: Icons.directions_outlined,
            label: 'Itinéraire',
            onPressed: onItineraire,
          ),
        ],
      ],
    );

    final body = Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.titleLg,
          ),
          if (item.subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                item.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: SizedBox(
                height: _chipsHeight,
                width: double.infinity,
                child: Wrap(
                  clipBehavior: Clip.hardEdge,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [for (final c in chips) _Chip(label: c)],
                ),
              ),
            ),
          // Même formatteur que `ChambreCard` (« 450 € / mois », jamais
          // « 450,00 € ») ; rien si le loyer est inconnu ou nul.
          if (hasLoyer(item.price))
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              // Chiffres tabulaires : un prix se compare d'une fiche à
              // l'autre.
              child: LoyerText(prix: item.price, style: AppTypography.dataSm),
            ),
          if (fillHeight)
            const Spacer()
          else
            const SizedBox(height: AppSpacing.xs),
          buttons,
        ],
      ),
    );

    final content = Column(
      mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            PhotoCarousel(
              photos: item.photos,
              height: 140,
              // Coins hauts seulement : la photo est en tête de carte, des
              // coins bas arrondis laisseraient voir le fond dessous.
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.lg),
              ),
              placeholderIcon: colocation
                  ? Icons.bed_outlined
                  : Icons.apartment_outlined,
            ),
            // Disponibilité — en bas à gauche de la photo : le haut est pris
            // par le compteur de chambres du hero (gauche) et le bouton
            // fermer (droite).
            if (listing is ChambreListing)
              Positioned(
                left: AppSpacing.sm,
                right: AppSpacing.sm,
                bottom: AppSpacing.sm,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DisponibiliteBadge.of(
                    listing.disponibilite,
                    listing.chambre,
                  ),
                ),
              ),
            // Fermer — toujours accessible sans dépendre du clic « à côté »
            // (utile notamment au clavier/lecteur d'écran).
            if (showCloseButton)
              Positioned(top: 4, right: 4, child: _CloseButton(onTap: onClose)),
          ],
        ),
        if (fillHeight) Expanded(child: body) else body,
      ],
    );

    if (!decorated) return content;

    return Container(
      width: maxWidth,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: content,
    );
  }
}

/// Puce d'information (surface, meublé, dépôt…) — mêmes jetons que les puces
/// de `ChambreCard`, en plus compact.
class _Chip extends StatelessWidget {
  final String label;
  const _Chip({required this.label});

  @override
  Widget build(BuildContext context) {
    // ⚠️ Pas d'`alignment` ni de hauteur imposée via `Container` : dans un
    // `Wrap` (largeur lâche), un `Container` aligné s'étire à toute la
    // largeur — même piège que `_MapPill`.
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: AppColors.primaryFixed,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(
        label,
        maxLines: 1,
        style: AppTypography.labelSm.copyWith(
          color: AppColors.onPrimaryFixedVariant,
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _CloseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Fermer',
      child: Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: const Padding(
            padding: EdgeInsets.all(6),
            child: Icon(Icons.close, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
