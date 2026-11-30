import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:habitafrance/config/env_config.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Erreur des fichiers du **nouveau backend** (cible `pg`), déjà traduite en
/// français : [message] est prêt à afficher (`userMessage` le reprend tel quel)
/// et [toString] ne rend que la phrase — jamais un nom de classe ni un détail
/// technique du serveur.
class PgStorageException implements Exception {
  /// `code` du backend (`file_too_large`, `forbidden`…) ou local : `network`,
  /// `bad_jwt`, `invalid_file`.
  final String code;
  final int? statusCode;

  /// `max_bytes` d'un 413.
  final int? maxBytes;

  /// `Retry-After` d'un 429, en secondes.
  final int? retryAfterSeconds;
  final String message;

  const PgStorageException(
    this.code,
    this.message, {
    this.statusCode,
    this.maxBytes,
    this.retryAfterSeconds,
  });

  /// Message français d'un [code] du backend (`BACKEND_SPRING.md` § 12.3).
  factory PgStorageException.fromCode(
    String code, {
    int? statusCode,
    int? maxBytes,
    int? retryAfterSeconds,
  }) {
    final message = switch (code) {
      'bad_jwt' => 'Votre session a expiré. Reconnectez-vous.',
      // Une seule phrase pour « n'existe pas », « pas à vous » et « sans
      // lien » : le serveur ne révèle pas lequel (aucun oracle d'existence).
      'forbidden' => "Vous n'avez pas le droit d'accéder à ce fichier.",
      'not_found' => 'Fichier introuvable.',
      'file_too_large' => maxBytes == null
          ? 'Le fichier est trop volumineux.'
          : 'Le fichier est trop volumineux (${PgStorageRules.mo(maxBytes)} Mo maximum).',
      'file_type_not_allowed' =>
        "Format non accepté. Utilisez un JPG, un PNG ou un WebP.",
      'invalid_upload' =>
        "Le fichier n'a pas pu être vérifié : son contenu ne correspond pas au "
            "format annoncé. Essayez avec une autre image.",
      'upload_not_found' => "L'envoi n'a pas abouti. Réessayez.",
      'presign_not_allowed' => 'Ce fichier ne peut pas être ouvert par lien.',
      'over_request_rate_limit' => retryAfterSeconds == null
          ? 'Trop de requêtes, réessayez dans un instant.'
          : 'Trop de requêtes, réessayez dans $retryAfterSeconds s.',
      'storage_unavailable' =>
        'Le stockage des fichiers est momentanément indisponible. '
            'Réessayez dans quelques minutes.',
      'network' =>
        'Connexion impossible. Vérifiez votre connexion internet et réessayez.',
      'validation_failed' || 'bad_request' || 'invalid_file' =>
        'Fichier invalide.',
      _ => "Le fichier n'a pas pu être traité. Réessayez.",
    };
    return PgStorageException(
      code,
      message,
      statusCode: statusCode,
      maxBytes: maxBytes,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  @override
  String toString() => message;
}

/// Résultat d'un envoi (`commit`).
class PgUploadResult {
  /// `photos` (public) ou `documents` (privé).
  final String bucket;

  /// Chemin **choisi par le serveur** (`<dossier>/<uid>/<hex>.<ext>`).
  final String path;

  /// `/storage/v1/object/public/photos/<path>` — seulement pour les photos.
  final String? publicPath;

  const PgUploadResult({
    required this.bucket,
    required this.path,
    this.publicPath,
  });
}

/// Règles de fichier — **miroir** de celles du backend (la base et le serveur
/// restent l'autorité ; ici on refuse tôt, sans réseau, avec une phrase claire).
class PgStorageRules {
  PgStorageRules._();

  static const int _mib = 1024 * 1024;

  /// Photos publiques (bucket `photos`).
  static const int photoMaxBytes = 20 * _mib;

  /// Fichiers d'EDL (bucket `documents`).
  static const int edlMaxBytes = 10 * _mib;

  /// Signatures.
  static const int signatureMaxBytes = 2 * _mib;

  /// Coffre : = `DocumentRules.maxBytes` = CHECK de `Documents_Locataire.taille`.
  static const int coffreMaxBytes = 10485760;

  static bool isSignatureFolder(String folder) =>
      folder == 'signatures' ||
      (folder.startsWith('etat_de_lieux/') && folder.endsWith('/signatures'));

  static bool isCoffreFolder(String folder) => folder == 'coffre';

  /// `photos` (public) ou `documents` (privé : signatures, coffre, EDL).
  static String bucketForFolder(String folder) =>
      (folder == 'signatures' ||
              folder == 'coffre' ||
              folder.startsWith('etat_de_lieux/'))
          ? 'documents'
          : 'photos';

  static int maxBytesFor(String folder) {
    if (isSignatureFolder(folder)) return signatureMaxBytes;
    if (isCoffreFolder(folder)) return coffreMaxBytes;
    if (folder.startsWith('etat_de_lieux/')) return edlMaxBytes;
    return photoMaxBytes;
  }

  /// Formats acceptés pour [folder].
  static Set<String> allowedMimes(String folder) {
    if (isSignatureFolder(folder)) return const {'image/png'};
    if (isCoffreFolder(folder)) {
      return const {'application/pdf', 'image/jpeg', 'image/png'};
    }
    return const {'image/jpeg', 'image/png', 'image/webp'};
  }

  /// Phrase de refus de format propre au [folder].
  static String formatMessage(String folder) {
    if (isSignatureFolder(folder)) {
      return 'Format non accepté. Une signature doit être un PNG.';
    }
    if (isCoffreFolder(folder)) {
      return 'Format non accepté. Utilisez un PDF, un JPG ou un PNG.';
    }
    return 'Format non accepté. Utilisez un JPG, un PNG ou un WebP.';
  }

  /// Dossier d'envoi d'un chemin de stockage (pour [PgStorageApi.upload]) :
  /// `coffre/…` → `coffre`, `signatures/…` → `signatures`,
  /// `etat_de_lieux/<id>/<type>/…` → ces 3 segments, sinon le 1er segment.
  static String folderOfPath(String path) {
    final parts = path.split('/');
    if (parts.first == 'etat_de_lieux' && parts.length >= 4) {
      return parts.take(3).join('/');
    }
    return parts.first;
  }

  /// Type MIME **réel** d'après les premiers octets : JPEG, PNG, WebP, PDF.
  /// `null` pour tout le reste (GIF, HEIC, HTML déguisé…). Le serveur refait la
  /// même vérification au `commit` ; la faire ici évite un aller-retour inutile.
  static String? sniffMime(List<int> b) {
    bool starts(List<int> sig, [int at = 0]) =>
        b.length >= at + sig.length &&
        List.generate(sig.length, (i) => b[at + i] == sig[i]).every((x) => x);
    if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
    if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'image/png';
    }
    // RIFF....WEBP
    if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
        starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
      return 'image/webp';
    }
    return null;
  }

  /// Mébioctets pour l'affichage : « 10 », « 20 », « 1,5 ».
  static String mo(int bytes) {
    final v = bytes / _mib;
    return v == v.roundToDouble()
        ? v.round().toString()
        : v.toStringAsFixed(1).replaceFirst('.', ',');
  }
}

/// Client HTTP des **fichiers du nouveau backend** (`/storage/v1`, E8a —
/// `docs/infra/BACKEND_SPRING.md` § 12.3). Aucune dépendance à
/// `Supabase.instance` hors de [fromEnv] : testable avec un `MockClient`.
///
/// Envoi en 2 étapes : `upload-url` (le serveur choisit le nom et signe un PUT)
/// → PUT **direct** au stockage S3 avec EXACTEMENT les en-têtes rendus (ni
/// `Authorization` ni `apikey`, sinon la signature SigV4 ou le preflight CORS
/// casse) → `commit` (le serveur relit l'objet et valide taille, type et
/// signature binaire avant de le publier).
class PgStorageApi {
  final String baseUrl;
  final String anonKey;

  /// Jeton d'accès de la session NORMALE, ou `null` sans session.
  final Future<String?> Function() tokenProvider;

  /// Rafraîchit la session après un 401 ; `null` = pas de nouvelle tentative.
  final Future<String?> Function()? refreshToken;
  final http.Client? _client;

  /// Délai des appels JSON, des lectures et des suppressions.
  final Duration timeout;

  /// Délai du PUT du fichier (l'URL signée vit 300 s).
  final Duration uploadTimeout;

  PgStorageApi({
    required String baseUrl,
    required this.anonKey,
    required this.tokenProvider,
    this.refreshToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
    this.uploadTimeout = const Duration(minutes: 4),
  }) : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
       // ignore: prefer_initializing_formals — un paramètre nommé ne peut pas être privé
       _client = client;

  static PgStorageApi? _override;

  @visibleForTesting
  static set debugOverride(PgStorageApi? api) => _override = api;

  /// Instance câblée sur la cible courante et sur la session Supabase client.
  static PgStorageApi get fromEnv =>
      _override ??
      PgStorageApi(
        baseUrl: EnvConfig.supabaseUrl,
        anonKey: EnvConfig.supabaseAnonKey,
        tokenProvider: _sessionToken,
        refreshToken: _refreshedToken,
      );

  static Future<String?> _sessionToken() async {
    final auth = Supabase.instance.client.auth;
    final s = auth.currentSession;
    if (s == null) return null;
    if (s.isExpired) return _refreshedToken();
    return s.accessToken;
  }

  static Future<String?> _refreshedToken() async {
    try {
      final r = await Supabase.instance.client.auth.refreshSession();
      return r.session?.accessToken;
    } catch (_) {
      return null;
    }
  }

  // ── Envoi ────────────────────────────────────────────────────────────────

  /// Envoie [bytes] dans [folder] (voir `docs/infra/BACKEND_SPRING.md` § 12.3
  /// pour les dossiers valides). Le type envoyé est celui que les **octets**
  /// annoncent (JPEG/PNG/WebP/PDF) ; [contentType] n'est qu'une indication.
  /// Lève [PgStorageException] (déjà en français) pour tout refus.
  Future<PgUploadResult> upload({
    required String folder,
    required Uint8List bytes,
    String? contentType,
  }) async {
    // Contrôles sans réseau : vide → trop gros → format.
    if (bytes.isEmpty) {
      throw const PgStorageException('invalid_file', 'Le fichier est vide.');
    }
    final max = PgStorageRules.maxBytesFor(folder);
    if (bytes.length > max) {
      throw PgStorageException.fromCode('file_too_large', maxBytes: max);
    }
    final mime = PgStorageRules.sniffMime(bytes);
    if (mime == null || !PgStorageRules.allowedMimes(folder).contains(mime)) {
      throw PgStorageException(
        'file_type_not_allowed',
        PgStorageRules.formatMessage(folder),
      );
    }

    final slot = await _json('/storage/v1/object/upload-url', {
      'folder': folder,
      'content_type': mime,
      'size': bytes.length,
    });
    final url = slot['url'];
    final ticket = slot['ticket'];
    if (url is! String || ticket is! String) {
      throw PgStorageException.fromCode('server_error');
    }
    final headers = <String, String>{
      for (final e in ((slot['headers'] as Map?) ?? const {}).entries)
        e.key.toString(): e.value.toString(),
    };
    await _put(Uri.parse(url), headers, bytes);

    final done = await _json('/storage/v1/object/commit', {'ticket': ticket});
    final bucket = done['bucket'] ?? slot['bucket'];
    final path = done['path'] ?? slot['path'];
    if (bucket is! String || path is! String) {
      throw PgStorageException.fromCode('server_error');
    }
    return PgUploadResult(
      bucket: bucket,
      path: path,
      publicPath: done['public_path'] as String?,
    );
  }

  Future<void> _put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async {
    // Corps en OCTETS : une chaîne ferait ajouter « ; charset=utf-8 » au
    // Content-Type, donc casserait la signature.
    final req = http.Request('PUT', url)
      ..headers.addAll(headers)
      ..bodyBytes = bytes;
    final res = await _send(req, uploadTimeout);
    if (res.statusCode >= 400) {
      // Corps XML du stockage S3 : on ne l'expose pas.
      throw PgStorageException.fromCode(
        res.statusCode == 403 ? 'invalid_upload' : 'server_error',
        statusCode: res.statusCode,
      );
    }
  }

  // ── URL signée (photos d'EDL seulement) ─────────────────────────────────

  /// `POST /object/sign/documents/<path>` — `expires_in` borné à 60…600 s. Les
  /// signatures et le coffre répondent `presign_not_allowed` (400) : leur
  /// lecture passe toujours par [downloadPrivate].
  Future<({String url, int expiresIn})> signedUrl(
    String path, {
    int seconds = 600,
  }) async {
    final s = seconds.clamp(60, 600);
    final body = await _json(
      '/storage/v1/object/sign/documents/${_encodePath(path)}',
      {'expires_in': s},
    );
    final url = body['signed_url'];
    if (url is! String) throw PgStorageException.fromCode('server_error');
    return (url: url, expiresIn: (body['expires_in'] as num?)?.toInt() ?? s);
  }

  // ── Lecture ──────────────────────────────────────────────────────────────

  /// `GET /object/documents/<path>` avec la session : le serveur revérifie
  /// l'accès à CHAQUE lecture (`Cache-Control: no-store` pour signatures et
  /// coffre). `null` si le fichier n'existe pas ou n'est pas accessible
  /// (403/404) ; les autres échecs lèvent [PgStorageException].
  Future<Uint8List?> downloadPrivate(String path) async {
    final res = await _authed(
      (token) => http.Request(
        'GET',
        Uri.parse('$baseUrl/storage/v1/object/documents/${_encodePath(path)}'),
      )..headers.addAll(_headers(token)),
    );
    if (res.statusCode == 403 || res.statusCode == 404) return null;
    if (res.statusCode >= 400) throw _errorOf(res);
    return res.bodyBytes;
  }

  /// Lecture d'une URL **publique** (photo) : sans jeton. `null` au moindre
  /// échec (fichier absent, réseau) — une photo manquante n'est pas une panne.
  Future<Uint8List?> fetchPublic(Uri url) async {
    try {
      final res = await _send(http.Request('GET', url), timeout);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  // ── Suppression ──────────────────────────────────────────────────────────

  /// `DELETE /object/<bucket>` — « tout ou rien », 100 chemins max par appel.
  /// Supprimer ce qui n'existe pas n'est pas une erreur ; supprimer le fichier
  /// d'un autre est refusé (403).
  Future<void> remove(String bucket, List<String> paths) async {
    for (var i = 0; i < paths.length; i += 100) {
      final chunk = paths.sublist(i, i + 100 > paths.length ? paths.length : i + 100);
      await _json(
        '/storage/v1/object/$bucket',
        {'prefixes': chunk},
        method: 'DELETE',
      );
    }
  }

  // ── Plomberie ────────────────────────────────────────────────────────────

  Map<String, String> _headers(String token) => {
        'apikey': anonKey,
        'Authorization': 'Bearer $token',
      };

  static String _encodePath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  /// Appel JSON authentifié : renvoie le corps décodé d'un 2xx, sinon lève.
  Future<Map<String, dynamic>> _json(
    String path,
    Map<String, dynamic> body, {
    String method = 'POST',
  }) async {
    final res = await _authed(
      (token) => http.Request(method, Uri.parse('$baseUrl$path'))
        ..headers.addAll({
          ..._headers(token),
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode(body),
    );
    if (res.statusCode >= 400) throw _errorOf(res);
    final d = _decode(res.body);
    return d is Map<String, dynamic> ? d : const {};
  }

  /// Envoie la requête construite avec le jeton courant ; sur un **401**, tente
  /// UNE seule fois avec un jeton rafraîchi (jamais de boucle).
  Future<http.Response> _authed(
    http.Request Function(String token) build,
  ) async {
    var token = await tokenProvider();
    if (token == null || token.isEmpty) {
      throw PgStorageException.fromCode('bad_jwt', statusCode: 401);
    }
    var res = await _send(build(token), timeout);
    if (res.statusCode == 401 && refreshToken != null) {
      final fresh = await refreshToken!();
      if (fresh != null && fresh.isNotEmpty) {
        token = fresh;
        res = await _send(build(token), timeout);
      }
    }
    return res;
  }

  Future<http.Response> _send(http.Request req, Duration limit) async {
    final c = _client ?? http.Client();
    try {
      final streamed = await c.send(req).timeout(limit);
      return await http.Response.fromStream(streamed).timeout(limit);
    } catch (_) {
      // Hors-ligne, CORS, DNS, délai… avant toute réponse. Pas de détail : il
      // peut contenir l'URL (donc une signature).
      throw PgStorageException.fromCode('network');
    } finally {
      if (_client == null) c.close();
    }
  }

  static Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// Erreur typée d'une réponse ≥ 400. Le message vient de NOS phrases, jamais
  /// du corps (qui peut être du HTML d'un proxy ou du XML du stockage).
  PgStorageException _errorOf(http.Response res) {
    final d = _decode(res.body);
    String? code;
    int? maxBytes;
    if (d is Map<String, dynamic>) {
      for (final k in ['code', 'error_code', 'error']) {
        final v = d[k];
        if (v is String && RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(v)) {
          code = v;
          break;
        }
      }
      maxBytes = (d['max_bytes'] as num?)?.toInt();
    }
    code ??= switch (res.statusCode) {
      401 => 'bad_jwt',
      403 => 'forbidden',
      404 => 'not_found',
      413 => 'file_too_large',
      415 => 'file_type_not_allowed',
      429 => 'over_request_rate_limit',
      503 => 'storage_unavailable',
      _ => 'server_error',
    };
    return PgStorageException.fromCode(
      code,
      statusCode: res.statusCode,
      maxBytes: maxBytes,
      retryAfterSeconds: int.tryParse(res.headers['retry-after'] ?? ''),
    );
  }
}
