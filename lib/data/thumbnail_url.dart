/// Miniatures des photos publiques — logique **pure** (ni widget ni Supabase),
/// testée dans `test/data/thumbnail_url_test.dart`.
///
/// Le Storage Supabase sert deux routes pour un même fichier public :
/// - `/storage/v1/object/public/photos/<chemin>` → l'original (jusqu'à 2400 px,
///   1 à 4 Mo après la compression à l'upload) ;
/// - `/storage/v1/render/image/public/photos/<chemin>?width=N` → une version
///   redimensionnée à la volée par **imgproxy** (quelques dizaines de Ko).
///
/// Une carte de liste n'a besoin que de ~400 px : servir l'original y est le
/// premier poste de lenteur de l'accueil et de la carte.
///
/// ⚠️ La route `render` n'existe que là où imgproxy tourne : Supabase **local**
/// (`[storage.image_transformation]` dans `supabase/config.toml`) et **Coolify**
/// (service `imgproxy` du compose). Sur le **cloud Free**, elle répond
/// `403 FeatureNotEnabled` — d'où l'interrupteur [enabled], piloté par cible
/// dans `EnvConfig.imageTransformEnabled`.
library;

/// Largeurs servies (en pixels physiques). On arrondit **vers le haut** à l'une
/// d'elles plutôt que de demander la largeur exacte : chaque largeur distincte
/// est une URL distincte, donc une entrée de cache distincte — un
/// redimensionnement de fenêtre ne doit pas déclencher une rafale de rendus.
const List<int> kThumbnailWidths = [200, 400, 800, 1200, 1600];

/// Qualité JPEG/WebP des miniatures (imgproxy). 75 est indiscernable de
/// l'original à ces tailles et nettement plus léger que le défaut (80).
const int kThumbnailQuality = 75;

/// Largeur servie pour un besoin de [targetPx] pixels physiques, ou `null` si
/// le besoin dépasse la plus grande largeur (on sert alors l'original — un
/// rendu plus grand que 1600 px ne ferait gagner presque rien).
int? thumbnailWidthFor(double targetPx) {
  if (targetPx.isNaN || targetPx <= 0) return kThumbnailWidths.first;
  for (final w in kThumbnailWidths) {
    if (w >= targetPx) return w;
  }
  return null;
}

/// URL de la miniature de [url] pour [targetPx] pixels physiques.
///
/// Renvoie [url] **inchangée** dès qu'un doute existe :
/// - [enabled] faux (cible sans imgproxy, ex. cloud Free) ;
/// - URL d'un autre hôte que [supabaseUrl] (photo externe, autre base) ;
/// - URL hors du bucket public `photos` (un `doc:` privé, une signature…) ;
/// - URL portant déjà des paramètres ;
/// - besoin supérieur à la plus grande largeur.
String thumbnailUrlFor(
  String url, {
  required double targetPx,
  required String supabaseUrl,
  required bool enabled,
}) {
  if (!enabled || url.isEmpty || url.contains('?')) return url;

  final base = supabaseUrl.endsWith('/')
      ? supabaseUrl.substring(0, supabaseUrl.length - 1)
      : supabaseUrl;
  const objectRoute = '/storage/v1/object/public/';
  const renderRoute = '/storage/v1/render/image/public/';
  if (!url.startsWith('$base${objectRoute}photos/')) return url;

  final width = thumbnailWidthFor(targetPx);
  if (width == null) return url;

  return '$base$renderRoute${url.substring(base.length + objectRoute.length)}'
      '?width=$width&quality=$kThumbnailQuality';
}
