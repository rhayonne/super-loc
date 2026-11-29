import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';

/// Carrousel de photos réutilisable (fiches immeuble & chambre) :
/// - **défilement automatique** toutes les 5 s ;
/// - **barre de progression** blanche fine en bas (indique le prochain
///   changement de photo) ;
/// - **flèches** ‹ › et compteur ;
/// - **clic = plein écran** zoomable (`InteractiveViewer`) avec flèches pour
///   changer de photo (aussi au clavier : ← → et Échap). Le défilement
///   automatique **s'arrête** pendant le zoom plein écran et reprend à la
///   fermeture ;
/// - **accessibilité** : un bouton **Pause/Lecture** permet d'arrêter le
///   défilement (WCAG 2.2.2), et il n'y a **aucun défilement automatique** si le
///   système demande de réduire les animations (`MediaQuery.disableAnimations`).
class PhotoCarousel extends StatefulWidget {
  final List<String> photos;
  final double height;
  final IconData placeholderIcon;

  /// Arrondi du cadre. Par défaut les quatre coins ; un parent qui pose le
  /// carrousel **en tête d'une carte** (popup de la carte géographique) passe
  /// seulement les coins hauts — sinon les coins bas arrondis laissent voir
  /// deux coins du fond de la carte sous la photo.
  final BorderRadius? borderRadius;

  const PhotoCarousel({
    super.key,
    required this.photos,
    this.height = 360,
    this.placeholderIcon = Icons.photo_library_outlined,
    this.borderRadius,
  });

  @override
  State<PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<PhotoCarousel>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  final CarouselSliderController _ctrl = CarouselSliderController();
  late final AnimationController _progress;
  bool _paused = false;

  /// L'utilisateur a mis le défilement en pause avec le bouton dédié.
  bool _userPaused = false;

  /// Le système demande de réduire les animations → pas d'auto-avance.
  bool _reduceMotion = false;

  static const _interval = Duration(seconds: 5);

  bool get _multi => widget.photos.length > 1;

  /// Le défilement automatique est-il permis en ce moment ?
  bool get _autoplay => _multi && !_userPaused && !_reduceMotion;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: _interval)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            mounted &&
            !_paused &&
            _autoplay) {
          _ctrl.nextPage(duration: const Duration(milliseconds: 450));
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final premiere = !_started;
    if (premiere || reduce != _reduceMotion) {
      _reduceMotion = reduce;
      _started = true;
      _restartAutoplay();
    }
  }

  bool _started = false;

  /// (Re)lance la minuterie si le défilement est permis, sinon l'arrête et
  /// remet la barre à zéro.
  void _restartAutoplay() {
    if (_autoplay && !_paused) {
      _progress.forward(from: 0);
    } else {
      _progress.stop();
      _progress.value = 0;
    }
  }

  void _toggleUserPause() {
    setState(() => _userPaused = !_userPaused);
    _restartAutoplay();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onPage(int i) {
    setState(() => _index = i);
    if (_autoplay && !_paused) _progress.forward(from: 0);
  }

  Future<void> _openFullscreen(int initialIndex) async {
    // Stoppe le défilement auto pendant le zoom.
    _paused = true;
    _progress.stop();
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _FullscreenGallery(
          photos: widget.photos,
          initialIndex: initialIndex,
        ),
      ),
    );
    if (!mounted) return;
    _paused = false;
    _restartAutoplay();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.photos.isEmpty) {
      return Container(
        height: widget.height,
        color: AppColors.surfaceContainerLow,
        alignment: Alignment.center,
        child:
            Icon(widget.placeholderIcon, size: 56, color: AppColors.outline),
      );
    }

    return ClipRRect(
      borderRadius: widget.borderRadius ?? AppRadius.borderLg,
      child: Stack(
        children: [
          CarouselSlider(
            carouselController: _ctrl,
            items: widget.photos.asMap().entries.map((entry) {
              return Semantics(
                button: true,
                label: 'Agrandir la photo ${entry.key + 1} sur '
                    '${widget.photos.length}',
                onTap: () => _openFullscreen(entry.key),
                excludeSemantics: true,
                child: GestureDetector(
                onTap: () => _openFullscreen(entry.key),
                // Miniature calée sur la largeur du carrousel ; le plein écran
                // (_FullscreenGallery) garde l'original, zoom oblige.
                //
                // `SizedBox.expand` : la photo remplit TOUTE la diapositive
                // (largeur ET hauteur) et `BoxFit.cover` rogne le surplus.
                // Avec la seule largeur imposée, l'image prenait sa hauteur
                // naturelle : une photo un peu plus panoramique que le cadre
                // laissait de fines bandes du fond au-dessus/en-dessous.
                child: SizedBox.expand(
                  child: PublicPhoto(
                    url: entry.value,
                    width: double.infinity,
                    height: double.infinity,
                    placeholder: (_) =>
                        Container(color: AppColors.surfaceContainerLow),
                    errorWidget: (_) => Container(
                      color: AppColors.surfaceContainerLow,
                      alignment: Alignment.center,
                      child: Icon(widget.placeholderIcon,
                          size: 56, color: AppColors.outline),
                    ),
                  ),
                ),
              ));
            }).toList(),
            options: CarouselOptions(
              height: widget.height,
              viewportFraction: 1,
              enableInfiniteScroll: _multi,
              onPageChanged: (i, _) => _onPage(i),
            ),
          ),

          // Compteur "1 / N"
          if (_multi)
            Positioned(
              top: AppSpacing.sm,
              right: AppSpacing.sm,
              child: _Badge(text: '${_index + 1} / ${widget.photos.length}'),
            ),

          // Flèches
          if (_multi) ...[
            Positioned(
              left: AppSpacing.sm,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ArrowButton(
                  icon: Icons.chevron_left,
                  tooltip: 'Photo précédente',
                  onTap: () => _ctrl.previousPage(),
                ),
              ),
            ),
            Positioned(
              right: AppSpacing.sm,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ArrowButton(
                  icon: Icons.chevron_right,
                  tooltip: 'Photo suivante',
                  onTap: () => _ctrl.nextPage(),
                ),
              ),
            ),
          ],

          // Pause / lecture du défilement (absent si le système réduit déjà
          // les animations : il n'y a alors rien à arrêter).
          if (_multi && !_reduceMotion)
            Positioned(
              top: AppSpacing.xs,
              left: AppSpacing.xs,
              child: _ArrowButton(
                key: const ValueKey('carousel-pause'),
                icon: _userPaused ? Icons.play_arrow : Icons.pause,
                tooltip: _userPaused
                    ? 'Reprendre le défilement des photos'
                    : 'Mettre en pause le défilement des photos',
                onTap: _toggleUserPause,
              ),
            ),

          // Barre de progression (timelapse) — fine, blanche, en bas. Sans
          // défilement automatique elle n'a rien à indiquer.
          if (_autoplay)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _progress,
                builder: (_, _) => LinearProgressIndicator(
                  value: _progress.value,
                  minHeight: 3,
                  backgroundColor: Colors.white24,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(text,
          style: const TextStyle(color: Colors.white, fontSize: 12)),
    );
  }
}

/// Bouton rond posé SUR une photo (flèches, fermer, pause) : vrai bouton
/// focalisable au clavier, **44 px**, avec infobulle + libellé pour les lecteurs
/// d'écran. Fond sombre + icône blanche : exception assumée, le fond est une
/// photo (pas une surface du thème).
class _ArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _ArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: 24),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        fixedSize: const Size(44, 44),
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Galerie plein écran zoomable avec flèches pour changer de photo.
class _FullscreenGallery extends StatefulWidget {
  final List<String> photos;
  final int initialIndex;
  const _FullscreenGallery({required this.photos, required this.initialIndex});

  @override
  State<_FullscreenGallery> createState() => _FullscreenGalleryState();
}

class _FullscreenGalleryState extends State<_FullscreenGallery> {
  late int _index;
  late final PageController _pageCtrl;

  bool get _multi => widget.photos.length > 1;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final n = widget.photos.length;
    final next = (_index + delta) % n;
    _pageCtrl.animateToPage(
      next < 0 ? next + n : next,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Clavier : ← / → changent de photo, Échap ferme (un utilisateur sans
    // souris n'avait aucun moyen de sortir ou de naviguer ici).
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (_multi) _go(-1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (_multi) _go(1);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(autofocus: true, child: _buildGallery(context)),
    );
  }

  Widget _buildGallery(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageCtrl,
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: widget.photos[i],
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),

          // Fermer
          Positioned(
            top: AppSpacing.md,
            right: AppSpacing.md,
            child: _ArrowButton(
              icon: Icons.close,
              tooltip: 'Fermer la photo en plein écran',
              onTap: () => Navigator.of(context).pop(),
            ),
          ),

          // Flèches navigation
          if (_multi) ...[
            Positioned(
              left: AppSpacing.md,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ArrowButton(
                  icon: Icons.chevron_left,
                  tooltip: 'Photo précédente',
                  onTap: () => _go(-1),
                ),
              ),
            ),
            Positioned(
              right: AppSpacing.md,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ArrowButton(
                  icon: Icons.chevron_right,
                  tooltip: 'Photo suivante',
                  onTap: () => _go(1),
                ),
              ),
            ),
            Positioned(
              bottom: AppSpacing.xl,
              left: 0,
              right: 0,
              child: Center(
                child: _Badge(text: '${_index + 1} / ${widget.photos.length}'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
