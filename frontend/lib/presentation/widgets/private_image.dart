import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/presentation/widgets/photo_unavailable.dart';

/// Affiche une image à partir d'une **référence** stockée en base, qu'elle
/// soit une URL publique (bucket `photos` / héritée) ou une référence privée
/// `doc:<path>` (bucket `documents`).
///
/// Trois régimes :
/// - **URL publique** → affichage direct avec cache ;
/// - **photo privée** (EDL, observations) → URL signée temporaire
///   ([StorageService.resolveUrl]) puis affichage avec cache ;
/// - **signature** ([StorageService.isSignatureRef]) → **aucun cache** :
///   octets téléchargés avec la session de l'utilisateur (la RLS est
///   revérifiée à chaque affichage), affichés depuis la mémoire
///   (`Image.memory`). Ni URL signée réutilisable, ni fichier écrit sur le
///   disque de l'appareil (le cache de `CachedNetworkImage` garde les images
///   jusqu'à 30 jours sur mobile).
///
/// Remplace `CachedNetworkImage(imageUrl: ref)` partout où [ref] peut désigner
/// un fichier sensible (signatures, photos d'EDL).
class PrivateImage extends StatefulWidget {
  final String ref;
  final BoxFit fit;
  final double? width;
  final double? height;

  const PrivateImage({
    super.key,
    required this.ref,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
  });

  @override
  State<PrivateImage> createState() => _PrivateImageState();
}

class _PrivateImageState extends State<PrivateImage> {
  /// Requête en cours (signature → octets, photo privée → URL signée). Gardée
  /// dans l'état pour ne pas relancer le réseau à chaque rebuild.
  Future<Object?>? _pending;

  @override
  void initState() {
    super.initState();
    _pending = _start();
  }

  @override
  void didUpdateWidget(PrivateImage old) {
    super.didUpdateWidget(old);
    if (old.ref != widget.ref) _pending = _start();
  }

  Future<Object?>? _start() {
    final ref = widget.ref;
    if (!StorageService.isPrivateRef(ref)) return null;
    if (StorageService.isSignatureRef(ref) || StorageService.isCoffreRef(ref)) {
      return StorageService.downloadBytes(ref);
    }
    return StorageService.resolveUrl(ref);
  }

  /// Fichier introuvable / accès refusé / réseau coupé : un espace réservé qui
  /// le dit (jamais un spinner sans fin ni un trou invisible).
  Widget get _broken => StorageService.isSignatureRef(widget.ref)
      ? const PhotoUnavailable(label: 'Signature indisponible')
      : const PhotoUnavailable();

  Widget _network(String url) => CachedNetworkImage(
        imageUrl: url,
        fit: widget.fit,
        width: widget.width,
        height: widget.height,
        placeholder: (_, _) => const SizedBox.shrink(),
        errorWidget: (_, _, _) => _broken,
      );

  @override
  Widget build(BuildContext context) {
    // URL publique : affichage direct (pas de résolution nécessaire).
    if (_pending == null) return _network(widget.ref);

    return FutureBuilder<Object?>(
      future: _pending,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final data = snap.data;
        if (snap.hasError || data == null) return _broken;
        if (data is Uint8List) {
          return Image.memory(
            data,
            fit: widget.fit,
            width: widget.width,
            height: widget.height,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _broken,
          );
        }
        return _network(data as String);
      },
    );
  }
}
