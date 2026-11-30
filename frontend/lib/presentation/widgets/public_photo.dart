import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' show BaseCacheManager;
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/presentation/widgets/photo_unavailable.dart';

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
///
/// Si l'original lui-même est introuvable (référence cassée, fichier perdu), et
/// sans [errorWidget] fourni, on montre [PhotoUnavailable] — « Photo
/// indisponible » — plutôt qu'un trou invisible. Sur la cible `pg` il n'y a pas
/// de miniature (pas d'imgproxy) : l'URL demandée EST l'original, donc une seule
/// requête par photo.
class PublicPhoto extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final WidgetBuilder? placeholder;
  final WidgetBuilder? errorWidget;

  /// Gestionnaire de cache d'image — **uniquement pour les tests** (simuler un
  /// fichier introuvable sans réseau ni `path_provider`). `null` = celui de
  /// `cached_network_image`.
  @visibleForTesting
  final BaseCacheManager? cacheManager;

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
    this.cacheManager,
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
              cacheManager: cacheManager,
              imageUrl: url,
              fit: fit,
              width: width,
              height: height,
              errorWidget: (c, _, _) =>
                  errorWidget?.call(c) ?? const PhotoUnavailable(),
            );

        return CachedNetworkImage(
          cacheManager: cacheManager,
          imageUrl: thumb,
          fit: fit,
          width: width,
          height: height,
          placeholder:
              placeholder == null ? null : (c, _) => placeholder!(c),
          errorWidget: (c, _, _) => thumb != url
              ? original(c)
              : (errorWidget?.call(c) ?? const PhotoUnavailable()),
        );
      },
    );
  }
}
