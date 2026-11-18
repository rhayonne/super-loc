import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';

/// Photo **publique** (bucket `photos`) affichée à la taille qu'elle occupe
/// vraiment : demande une **miniature** (imgproxy) calée sur la largeur réelle
/// du widget × densité de l'écran, au lieu de l'original (jusqu'à 2400 px).
///
/// À utiliser pour les cartes, listes, vignettes et carrousels. **Pas** pour
/// le plein écran zoomable (là, l'original a tout son sens) ni pour du contenu
/// privé (`doc:…` → [PrivateImage]).
///
/// Filet de sécurité : si la miniature échoue (imgproxy arrêté, cible mal
/// configurée), on retombe sur l'**original** avant d'afficher [errorWidget] —
/// une miniature ne doit jamais rendre une photo invisible.
class PublicPhoto extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final WidgetBuilder? placeholder;
  final WidgetBuilder? errorWidget;

  /// Largeur logique supposée quand la contrainte est infinie (ex. dans une
  /// `Row` non bornée).
  static const double _fallbackLogicalWidth = 400;

  const PublicPhoto({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final logical = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : (width ?? _fallbackLogicalWidth);
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
        final thumb = StorageService.thumbnailUrl(url, logical * dpr);

        Widget original(BuildContext ctx) => CachedNetworkImage(
              imageUrl: url,
              fit: fit,
              width: width,
              height: height,
              errorWidget: (c, _, _) =>
                  errorWidget?.call(c) ?? const SizedBox.shrink(),
            );

        return CachedNetworkImage(
          imageUrl: thumb,
          fit: fit,
          width: width,
          height: height,
          placeholder:
              placeholder == null ? null : (c, _) => placeholder!(c),
          errorWidget: (c, _, _) => thumb != url
              ? original(c)
              : (errorWidget?.call(c) ?? const SizedBox.shrink()),
        );
      },
    );
  }
}
