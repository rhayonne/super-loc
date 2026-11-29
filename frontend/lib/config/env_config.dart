import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Base de données ciblée par l'app.
///
/// - [local]  : stack Supabase en Docker sur la machine (`supabase start`),
///   **cible par défaut en développement**.
/// - [online] : Supabase self-hosted sur **Coolify** (projet « Super Loc »,
///   environnement `prod`) — même structure que le cloud, sans données.
/// - [cloud]  : projet Supabase cloud historique (`la_coloc`). Reste la cible
///   par défaut du build **prod** tant que l'instance Coolify n'est servie
///   qu'en HTTP (une page HTTPS ne peut pas appeler une API HTTP).
enum DbTarget {
  local,
  online,
  cloud;

  static DbTarget? tryParse(String? raw) => switch (raw?.trim().toLowerCase()) {
    'local' => DbTarget.local,
    'online' || 'coolify' => DbTarget.online,
    'cloud' => DbTarget.cloud,
    _ => null,
  };
}

/// Sélection de l'environnement et chargement du fichier `.env` correspondant.
///
/// Deux axes indépendants :
///
/// 1. **ENV** (`dev` | `prod`, défaut `dev`) — choisit le fichier `.env.dev` /
///    `.env.prod` (URL de confirmation d'e-mail, override d'adresse de test…).
/// 2. **DB_TARGET** (`local` | `online` | `cloud`) — choisit la base Supabase.
///    Ordre de priorité :
///    `--dart-define=DB_TARGET=…` › clé `DB_TARGET` du fichier `.env` ›
///    défaut (`local` en dev, `cloud` en prod).
///
/// Chaque cible a son couple URL/clé dans le `.env` :
/// `SUPA_URL_LOCAL`/`SUP_ANNON_KEY_LOCAL`,
/// `SUPA_URL_ONLINE`/`SUP_ANNON_KEY_ONLINE` (Coolify) et
/// `SUPA_URL_CLOUD`/`SUP_ANNON_KEY_CLOUD`. Les anciennes clés
/// `SUPA_URL`/`SUP_ANNON_KEY` restent lues en repli (cible cloud).
///
/// Exemples :
/// ```
/// fvm flutter run                                   # dev + base locale (défaut)
/// fvm flutter run --dart-define=DB_TARGET=online    # dev + Supabase Coolify
/// fvm flutter build web --dart-define=ENV=prod      # prod (DB_TARGET du .env.prod)
/// ```
///
/// ⚠️ Le `.env` est un asset embarqué : changer une valeur exige un rebuild
/// (un hot-reload ne suffit pas). Le `--dart-define` aussi.
class EnvConfig {
  EnvConfig._();

  /// Nom de l'environnement courant : `dev` ou `prod`.
  static const String env = String.fromEnvironment('ENV', defaultValue: 'dev');

  /// Cible de base forcée au build (vide = non forcée).
  static const String _dbTargetDefine = String.fromEnvironment('DB_TARGET');

  static bool get isProd => env == 'prod';
  static bool get isDev => !isProd;

  /// Fichier `.env` correspondant à l'environnement sélectionné.
  static String get fileName => '.env.$env';

  /// Charge le fichier `.env` de l'environnement courant dans `dotenv`.
  static Future<void> load() => dotenv.load(fileName: fileName);

  /// Base de données ciblée (voir l'ordre de priorité dans la doc de classe).
  static DbTarget get dbTarget =>
      DbTarget.tryParse(_dbTargetDefine) ??
      DbTarget.tryParse(dotenv.maybeGet('DB_TARGET')) ??
      (isProd ? DbTarget.cloud : DbTarget.local);

  static bool get isLocalDb => dbTarget == DbTarget.local;

  /// URL de l'API Supabase de la cible courante.
  static String get supabaseUrl => switch (dbTarget) {
    DbTarget.local => dotenv.get('SUPA_URL_LOCAL'),
    DbTarget.online => dotenv.get('SUPA_URL_ONLINE'),
    // `maybeGet ?? get` : un `fallback:` serait évalué même quand la clé
    // principale existe (et lèverait si l'ancienne clé est absente).
    DbTarget.cloud =>
      dotenv.maybeGet('SUPA_URL_CLOUD') ?? dotenv.get('SUPA_URL'),
  };

  /// Miniatures d'images (imgproxy, route `/storage/v1/render/image/…`)
  /// disponibles sur la cible courante ?
  ///
  /// Clé facultative `IMAGE_TRANSFORM_<CIBLE>` (`true`/`false`) dans le `.env`
  /// (ex. `IMAGE_TRANSFORM_CLOUD=true` le jour où le projet cloud passe en
  /// Pro). Défaut : **activé en local et sur Coolify** (imgproxy tourne),
  /// **désactivé sur le cloud** (plan Free → `403 FeatureNotEnabled`).
  static bool get imageTransformEnabled {
    final raw = dotenv.maybeGet(
      'IMAGE_TRANSFORM_${dbTarget.name.toUpperCase()}',
    );
    return bool.tryParse(raw?.trim() ?? '', caseSensitive: false) ??
        dbTarget != DbTarget.cloud;
  }

  /// Clé publique (anon / publishable) de la cible courante.
  static String get supabaseAnonKey => switch (dbTarget) {
    DbTarget.local => dotenv.get('SUP_ANNON_KEY_LOCAL'),
    DbTarget.online => dotenv.get('SUP_ANNON_KEY_ONLINE'),
    DbTarget.cloud =>
      dotenv.maybeGet('SUP_ANNON_KEY_CLOUD') ?? dotenv.get('SUP_ANNON_KEY'),
  };
}
