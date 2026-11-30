import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:habitafrance/data/thumbnail_url.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Upload/lecture/suppression d'images dans le Storage Supabase **ou** dans les
/// fichiers du nouveau backend (cible `pg`, E8b : `/storage/v1` du gateway →
/// Garage S3, voir [PgStorageApi]). L'API publique est la même sur les deux
/// cibles ; seules les différences de contrat sont signalées ci-dessous.
///
/// Deux buckets :
/// - **`photos`** (public) — contenu non sensible affiché publiquement
///   (photos d'immeubles, de chambres, de pièces de l'annonce). Les URLs
///   publiques sont stables et stockées telles quelles.
/// - **`documents`** (privé) — contenu sensible (signatures, photos d'EDL).
///   On ne stocke PAS une URL publique mais une **référence** `doc:<path>` ;
///   à l'affichage, on génère une **URL signée temporaire** ([resolveUrl]).
///   L'accès est contrôlé par RLS (can_access_edl pour les EDL ; propriétaire
///   du fichier pour les signatures).
///
/// Convention de chemins :
/// - public  : `{folder}/{ownerId}/{timestamp}.{ext}`
/// - EDL     : `etat_de_lieux/{edlId}/{kind}/{ownerId}/{timestamp}.{ext}`
/// - signat. : `signatures/{userId}/{timestamp}.{ext}`
///
/// **Sur `pg`** le nom final est choisi par le **serveur**
/// (`{folder}/{uid du JWT}/{32 hex}.{ext}`) : les chemins ci-dessus ne sont plus
/// que la forme, et le chemin à stocker est toujours celui **rendu** par
/// [upload]/[uploadDocument]. Différences de contrat : `gif` refusé (formats :
/// JPEG/PNG/WebP, PDF pour le coffre), 10 Mo max pour les fichiers d'EDL,
/// 2 Mo pour les signatures, jamais d'URL signée pour signatures/coffre.
class StorageService {
  StorageService._();

  static final SupabaseClient _client = Supabase.instance.client;
  static const String publicBucket = 'photos';

  static const String privateBucket = 'documents';

  /// Au-delà de cette taille, une photo est recompressée avant l'envoi
  /// (une photo de 48 MP peut peser 15-25 Mo, bien plus que nécessaire pour
  /// un affichage web). Le bucket `photos` accepte jusqu'à 20 Mo : on vise
  /// large en-dessous pour garder de la marge.
  static const int _compressTargetBytes = 4 * 1024 * 1024; // 4 Mo

  /// Dimension max (plus grand côté) après compression — largement
  /// suffisant pour le plein écran zoomable de [PhotoCarousel].
  static const int _compressMaxDimension = 2400;

  /// `Cache-Control: max-age=…` des photos **publiques** : 1 an.
  ///
  /// Sans risque, car une photo publique n'est **jamais réécrite** : chaque
  /// envoi crée un chemin neuf (`…/{timestamp}.{ext}`, `upsert: false`) ;
  /// remplacer une photo = nouvelle URL. Le navigateur (et plus tard un CDN
  /// devant le domaine) peut donc la garder sans jamais revalider. Le Storage
  /// applique la même valeur aux **miniatures** imgproxy (vérifié).
  ///
  /// Les fichiers **privés** gardent le défaut du SDK (1 h) : les signatures
  /// d'EDL sont réécrites au même chemin (`upsert: true`).
  static const String publicPhotoCacheSeconds = '31536000';

  /// `Cache-Control: max-age=0` des **signatures** : aucun cache ne peut les
  /// resservir sans redemander au serveur (qui revérifie la RLS). Le Storage
  /// préfixe toujours `max-age=` — `no-store` n'est pas exprimable ici.
  static const String signatureCacheSeconds = '0';

  /// True si [ref] désigne une **signature** (privée) : la signature
  /// enregistrée d'un utilisateur (`signatures/{uid}/…`) ou sa copie dans un
  /// EDL (`etat_de_lieux/{edlId}/signatures/…`). Ces fichiers ne passent
  /// jamais par une URL signée ni par un cache disque — voir [PrivateImage].
  static bool isSignatureRef(String ref) {
    if (!isPrivateRef(ref)) return false;
    final parts = pathOfRef(ref).split('/');
    return parts.first == 'signatures' ||
        (parts.length > 2 &&
            parts[0] == 'etat_de_lieux' &&
            parts[2] == 'signatures');
  }

  /// True si [ref] désigne un document du **coffre** (`coffre/{uid}/…`) :
  /// pièces d'identité, revenus… Comme les signatures, jamais d'URL signée
  /// réutilisable ni de cache disque — l'accès du bailleur s'arrête avec le
  /// contrat, un cache le ferait survivre.
  static bool isCoffreRef(String ref) =>
      isPrivateRef(ref) && pathOfRef(ref).startsWith('coffre/');

  /// Préfixe d'une référence vers un fichier privé (au lieu d'une URL).
  static const String docPrefix = 'doc:';

  /// Un dossier est « privé » (bucket documents) s'il s'agit d'une signature
  /// ou d'un fichier d'état des lieux.
  static bool _isPrivateFolder(String folder) =>
      folder == 'signatures' || folder.startsWith('etat_de_lieux');

  /// True si [ref] désigne un fichier privé (`doc:<path>`).
  static bool isPrivateRef(String ref) => ref.startsWith(docPrefix);

  /// Extrait le chemin Storage d'une référence privée.
  static String pathOfRef(String ref) =>
      isPrivateRef(ref) ? ref.substring(docPrefix.length) : ref;

  // ── Upload ────────────────────────────────────────────────────────────────

  /// Upload générique. Route automatiquement vers le bon bucket selon [folder].
  /// Retourne soit une **URL publique** (contenu public), soit une **référence**
  /// `doc:<path>` (contenu privé) à stocker en base.
  static Future<String> upload({
    required Uint8List bytes,
    required String filename,
    required String folder,
  }) async {
    var uploadBytes = bytes;
    var ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : 'jpg';

    // Les signatures (petits PNG transparents du pad) ne sont jamais
    // recompressées : la transparence doit être préservée et elles sont déjà
    // minuscules. Les photos (immeubles/chambres/pièces/inventaire/EDL) au-delà
    // de [_compressTargetBytes] sont recompressées pour tenir dans le bucket
    // sans sacrifier la lisibilité à l'écran (voir [_compressPhoto]).
    if (folder != 'signatures' && bytes.length > _compressTargetBytes) {
      try {
        uploadBytes = await compute(
          _compressPhoto,
          _PhotoCompressRequest(bytes, _compressMaxDimension, _compressTargetBytes),
        );
        ext = 'jpg';
      } catch (_) {
        // Best-effort : en cas d'échec de la compression, on tente l'envoi
        // des octets d'origine (l'erreur de téléversement reste visible).
      }
    }

    // Nouveau backend : le serveur choisit le nom et valide le contenu.
    if (EnvConfig.usesOwnBackend) return _uploadPg(uploadBytes, folder);

    final ownerId = AuthService.currentUser!.id;
    final ts = DateTime.now().millisecondsSinceEpoch;

    if (_isPrivateFolder(folder)) {
      // Privé : on insère l'ownerId juste avant le nom de fichier pour
      // conserver l'edlId (folder index 2) en tête de chemin pour la RLS.
      final path = '$folder/$ownerId/$ts.$ext';
      await _client.storage.from(privateBucket).uploadBinary(
            path,
            uploadBytes,
            fileOptions: FileOptions(
              contentType: _mimeType(ext),
              upsert: false,
              cacheControl: _privateCacheFor(path),
            ),
          );
      return '$docPrefix$path';
    }

    final path = '$folder/$ownerId/$ts.$ext';
    await _client.storage.from(publicBucket).uploadBinary(
          path,
          uploadBytes,
          fileOptions: FileOptions(
            contentType: _mimeType(ext),
            upsert: false,
            cacheControl: publicPhotoCacheSeconds,
          ),
        );
    return _client.storage.from(publicBucket).getPublicUrl(path);
  }

  /// Upload bas niveau vers un chemin explicite du bucket privé. Utilisé pour
  /// copier une signature dans l'espace d'un EDL (`etat_de_lieux/{edlId}/...`)
  /// afin qu'elle soit lisible par les deux parties via can_access_edl.
  /// Retourne une référence `doc:<path>`.
  ///
  /// **Sur `pg`** [path] n'est qu'une indication de dossier : le serveur nomme
  /// le fichier. Le chemin **réellement stocké** est celui de la référence
  /// rendue (`pathOfRef(ref)`) — c'est lui qui va en base (`storage_path`,
  /// `bail_*_signature_url`…). [folder] force le dossier ; sinon il est déduit
  /// de [path] (`coffre/…` → `coffre`, `etat_de_lieux/12/signatures/…` → ce
  /// dossier). Sur Supabase le chemin donné est celui écrit (`upsert`).
  static Future<String> uploadDocument({
    required Uint8List bytes,
    required String path,
    String contentType = 'image/png',
    String? folder,
  }) async {
    if (EnvConfig.usesOwnBackend) {
      final r = await PgStorageApi.fromEnv.upload(
        folder: folder ?? PgStorageRules.folderOfPath(path),
        bytes: bytes,
        contentType: contentType,
      );
      return '$docPrefix${r.path}';
    }
    await _client.storage.from(privateBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
            cacheControl: _privateCacheFor(path),
          ),
        );
    return '$docPrefix$path';
  }

  // ── Lecture ─────────────────────────────────────────────────────────────--

  // Cache mémoire des URLs signées (path → (url, expiration)).
  static final Map<String, ({String url, DateTime expiry})> _signedCache = {};
  static const int _signedTtlSeconds = 3600; // 1 h

  /// Oublie les URLs signées gardées en mémoire. À appeler à la **déconnexion** :
  /// ces URLs sont celles d'un compte précis, un autre compte du même navigateur
  /// ne doit pas les réutiliser (la clé du cache est le chemin, pas l'utilisateur).
  static void clearSessionCaches() => _signedCache.clear();

  /// Transforme une référence stockée en URL affichable.
  /// - URL publique / héritée → renvoyée telle quelle.
  /// - Référence privée `doc:` → URL signée temporaire (mise en cache).
  ///
  /// Une **signature** n'est normalement jamais résolue en URL ([PrivateImage]
  /// passe par [downloadBytes]). Par précaution, si un appelant le fait
  /// quand même : URL valable 60 s et **jamais** gardée en cache mémoire.
  static Future<String> resolveUrl(String ref) async {
    if (!isPrivateRef(ref)) return ref;
    final path = pathOfRef(ref);
    if (EnvConfig.usesOwnBackend) return _resolveUrlPg(ref, path);
    if (isSignatureRef(ref) || isCoffreRef(ref)) {
      return _client.storage.from(privateBucket).createSignedUrl(path, 60);
    }
    final cached = _signedCache[path];
    if (cached != null && cached.expiry.isAfter(DateTime.now())) {
      return cached.url;
    }
    final signed =
        await _client.storage.from(privateBucket).createSignedUrl(path, _signedTtlSeconds);
    _signedCache[path] = (
      url: signed,
      // On renouvelle un peu avant l'expiration réelle.
      expiry: DateTime.now().add(const Duration(seconds: _signedTtlSeconds - 120)),
    );
    return signed;
  }

  /// Télécharge les octets d'un fichier, qu'il soit privé (`doc:`) ou public.
  /// Pour un fichier privé, passe par `download` (RLS) ; sinon par HTTP.
  static Future<Uint8List?> downloadBytes(String ref) async {
    try {
      if (EnvConfig.usesOwnBackend) {
        // 403/404 (fichier disparu, accès perdu) → null : l'écran montre
        // « indisponible », jamais une exception ni un spinner sans fin.
        final api = PgStorageApi.fromEnv;
        return isPrivateRef(ref)
            ? await api.downloadPrivate(pathOfRef(ref))
            : await api.fetchPublic(Uri.parse(ref));
      }
      if (isPrivateRef(ref)) {
        return await _client.storage.from(privateBucket).download(pathOfRef(ref));
      }
      final resp = await http.get(Uri.parse(ref));
      return resp.statusCode == 200 ? resp.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  // ── Suppression ─────────────────────────────────────────────────────────--

  static Future<void> delete(String ref) async {
    if (EnvConfig.usesOwnBackend) {
      if (isPrivateRef(ref)) {
        await PgStorageApi.fromEnv.remove(privateBucket, [pathOfRef(ref)]);
        _signedCache.remove(pathOfRef(ref));
        return;
      }
      final p = _pathFromPublicUrl(ref);
      if (p != null) await PgStorageApi.fromEnv.remove(publicBucket, [p]);
      return;
    }
    if (isPrivateRef(ref)) {
      await _client.storage.from(privateBucket).remove([pathOfRef(ref)]);
      _signedCache.remove(pathOfRef(ref));
      return;
    }
    final path = _pathFromPublicUrl(ref);
    if (path == null) return;
    await _client.storage.from(publicBucket).remove([path]);
  }

  // ── Nouveau backend (pg) ─────────────────────────────────────────────────

  /// Envoi d'une photo/d'un fichier par `upload-url` → PUT → `commit`. Rend une
  /// URL publique (photos) ou une référence `doc:<chemin du serveur>`.
  static Future<String> _uploadPg(Uint8List bytes, String folder) async {
    final r = await PgStorageApi.fromEnv.upload(folder: folder, bytes: bytes);
    if (r.bucket == publicBucket) {
      return '${_pgBase()}${r.publicPath ?? '/storage/v1/object/public/$publicBucket/${r.path}'}';
    }
    return '$docPrefix${r.path}';
  }

  static String _pgBase() => EnvConfig.supabaseUrl.replaceAll(RegExp(r'/+$'), '');

  /// URL signée d'une **photo d'EDL** (jamais signature ni coffre : le serveur
  /// les refuse, et une URL réutilisable survivrait à la fin de l'accès).
  /// Le serveur plafonne à 600 s : on garde l'URL en mémoire jusqu'à ~30 s
  /// avant son expiration RÉELLE, pas davantage.
  static Future<String> _resolveUrlPg(String ref, String path) async {
    if (isSignatureRef(ref) || isCoffreRef(ref)) {
      throw PgStorageException.fromCode('presign_not_allowed');
    }
    final cached = _signedCache[path];
    if (cached != null && cached.expiry.isAfter(DateTime.now())) {
      return cached.url;
    }
    final s = await PgStorageApi.fromEnv.signedUrl(path, seconds: 600);
    if (s.expiresIn > 30) {
      _signedCache[path] = (
        url: s.url,
        expiry: DateTime.now().add(Duration(seconds: s.expiresIn - 30)),
      );
    }
    return s.url;
  }

  // ── Helpers ─────────────────────────────────────────────────────────────--

  static String _mimeType(String ext) => switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };

  /// URL d'une **miniature** de la photo publique [url] pour [targetPx]
  /// pixels physiques (imgproxy), ou [url] inchangée si la cible courante ne
  /// sait pas redimensionner (cloud Free) ou si l'URL n'est pas une photo
  /// publique de cette base. Voir `lib/data/thumbnail_url.dart`.
  static String thumbnailUrl(String url, double targetPx) {
    // Tests de widgets / démarrage : sans `.env` chargé, pas de miniature.
    if (!dotenv.isInitialized) return url;
    try {
      return thumbnailUrlFor(
        url,
        targetPx: targetPx,
        supabaseUrl: EnvConfig.supabaseUrl,
        enabled: EnvConfig.imageTransformEnabled,
      );
    } catch (_) {
      return url; // clé .env manquante → l'original, jamais une image cassée
    }
  }

  /// `Cache-Control` d'un fichier privé : signatures → [signatureCacheSeconds],
  /// le reste (photos d'EDL) → défaut du SDK (1 h).
  static String _privateCacheFor(String path) =>
      (isSignatureRef('$docPrefix$path') || isCoffreRef('$docPrefix$path'))
          ? signatureCacheSeconds
          : '3600';

  static String? _pathFromPublicUrl(String url) {
    const marker = '/object/public/$publicBucket/';
    final idx = url.indexOf(marker);
    if (idx == -1) return null;
    return Uri.decodeComponent(url.substring(idx + marker.length));
  }
}

/// Paramètres de [_compressPhoto] — doit être top-level/sérialisable pour
/// passer la frontière de l'isolate ouvert par `compute()`.
@immutable
class _PhotoCompressRequest {
  final Uint8List bytes;
  final int maxDimension;
  final int targetBytes;

  const _PhotoCompressRequest(this.bytes, this.maxDimension, this.targetBytes);
}

/// Redimensionne et recompresse une photo en JPEG jusqu'à tenir sous
/// [_PhotoCompressRequest.targetBytes]. Tourne dans un isolate séparé (via
/// `compute()`) pour ne pas bloquer l'UI sur une image de 48 MP.
///
/// Fonction pure top-level (requis par `compute()`) : aucun accès réseau ni
/// état partagé. Si le format n'est pas reconnu par `package:image` (ex.
/// HEIC), l'image d'origine est renvoyée telle quelle — l'envoi retentera
/// sans compression et échouera proprement si elle dépasse la limite du bucket.
Uint8List _compressPhoto(_PhotoCompressRequest request) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(request.bytes);
  } catch (_) {
    // Buffer malformé/tronqué : certains décodeurs (ex. PSD) lèvent au lieu
    // de renvoyer null sur des octets trop courts pour leur en-tête.
    return request.bytes;
  }
  if (decoded == null) return request.bytes;

  var image = decoded;
  final longestSide = image.width > image.height ? image.width : image.height;
  if (longestSide > request.maxDimension) {
    image = image.width >= image.height
        ? img.copyResize(image, width: request.maxDimension)
        : img.copyResize(image, height: request.maxDimension);
  }

  var quality = 85;
  var encoded = img.encodeJpg(image, quality: quality);

  // 1er levier : baisser la qualité JPEG jusqu'à un plancher raisonnable.
  while (encoded.length > request.targetBytes && quality > 40) {
    quality -= 15;
    encoded = img.encodeJpg(image, quality: quality);
  }

  // 2e levier (rare : photo très détaillée même compressée) : réduire encore
  // les dimensions, à qualité modérée, jusqu'à 3 passes.
  var attempts = 0;
  while (encoded.length > request.targetBytes && attempts < 3) {
    image = img.copyResize(image, width: (image.width * 0.8).round());
    encoded = img.encodeJpg(image, quality: 70);
    attempts++;
  }

  return Uint8List.fromList(encoded);
}

/// Point d'entrée public uniquement pour les tests — [_compressPhoto] reste
/// privé et n'est normalement appelé qu'à travers `compute()`.
@visibleForTesting
Uint8List compressPhotoForTest(
  Uint8List bytes, {
  int maxDimension = StorageService._compressMaxDimension,
  int targetBytes = StorageService._compressTargetBytes,
}) =>
    _compressPhoto(_PhotoCompressRequest(bytes, maxDimension, targetBytes));
