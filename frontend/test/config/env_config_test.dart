import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/config/env_config.dart';

/// Sélection de la base (`DB_TARGET`) — sans réseau ni fichier : `testLoad`.
void main() {
  group('DbTarget.tryParse', () {
    test('valeurs connues, insensible à la casse et aux espaces', () {
      expect(DbTarget.tryParse('local'), DbTarget.local);
      expect(DbTarget.tryParse(' Online '), DbTarget.online);
      expect(DbTarget.tryParse('coolify'), DbTarget.online);
      expect(DbTarget.tryParse('CLOUD'), DbTarget.cloud);
      expect(DbTarget.tryParse('pg'), DbTarget.pg);
      expect(DbTarget.tryParse(' Postgres '), DbTarget.pg);
    });
    test('valeur absente ou inconnue → null', () {
      expect(DbTarget.tryParse(null), isNull);
      expect(DbTarget.tryParse(''), isNull);
      expect(DbTarget.tryParse('prod'), isNull);
    });
  });

  group('EnvConfig (build dev, sans --dart-define=DB_TARGET)', () {
    test('DB_TARGET=local → clés locales', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=local
SUPA_URL_LOCAL=http://127.0.0.1:54321
SUP_ANNON_KEY_LOCAL=anon-local
''');
      expect(EnvConfig.dbTarget, DbTarget.local);
      expect(EnvConfig.supabaseUrl, 'http://127.0.0.1:54321');
      expect(EnvConfig.supabaseAnonKey, 'anon-local');
    });

    test('DB_TARGET=online → Coolify', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=online
SUPA_URL_ONLINE=http://coolify.example
SUP_ANNON_KEY_ONLINE=anon-coolify
''');
      expect(EnvConfig.supabaseUrl, 'http://coolify.example');
      expect(EnvConfig.supabaseAnonKey, 'anon-coolify');
    });

    test('cloud : clés *_CLOUD sans les anciennes clés (pas de fallback évalué)', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=cloud
SUPA_URL_CLOUD=https://x.supabase.co
SUP_ANNON_KEY_CLOUD=anon-cloud
''');
      expect(EnvConfig.supabaseUrl, 'https://x.supabase.co');
      expect(EnvConfig.supabaseAnonKey, 'anon-cloud');
    });

    test('cloud : repli sur SUPA_URL/SUP_ANNON_KEY (format écrit par la CI)', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=cloud
SUPA_URL=https://legacy.supabase.co
SUP_ANNON_KEY=anon-legacy
''');
      expect(EnvConfig.supabaseUrl, 'https://legacy.supabase.co');
      expect(EnvConfig.supabaseAnonKey, 'anon-legacy');
    });

    test('miniatures : actives en local/online, coupées sur le cloud', () {
      dotenv.loadFromString(envString: 'DB_TARGET=local');
      expect(EnvConfig.imageTransformEnabled, isTrue);
      dotenv.loadFromString(envString: 'DB_TARGET=online');
      expect(EnvConfig.imageTransformEnabled, isTrue);
      dotenv.loadFromString(envString: 'DB_TARGET=cloud');
      expect(EnvConfig.imageTransformEnabled, isFalse);
    });

    test('miniatures : IMAGE_TRANSFORM_<CIBLE> force la valeur', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=cloud
IMAGE_TRANSFORM_CLOUD=TRUE
''');
      expect(EnvConfig.imageTransformEnabled, isTrue);
      dotenv.loadFromString(envString: '''
DB_TARGET=local
IMAGE_TRANSFORM_LOCAL=false
''');
      expect(EnvConfig.imageTransformEnabled, isFalse);
    });

    test('sans DB_TARGET en dev → local par défaut', () {
      dotenv.loadFromString(envString: '''
SUPA_URL_LOCAL=http://127.0.0.1:54321
SUP_ANNON_KEY_LOCAL=anon-local
''');
      expect(EnvConfig.dbTarget, DbTarget.local);
    });
  });

  group('EnvConfig — cible pg (Postgres + PostgREST + backend Java, E6)', () {
    test('DB_TARGET=pg → clés *_PG (URL du gateway)', () {
      dotenv.loadFromString(envString: '''
DB_TARGET=pg
SUPA_URL_PG=http://127.0.0.1:54431
SUP_ANNON_KEY_PG=anon-pg
''');
      expect(EnvConfig.dbTarget, DbTarget.pg);
      expect(EnvConfig.supabaseUrl, 'http://127.0.0.1:54431');
      expect(EnvConfig.supabaseAnonKey, 'anon-pg');
    });

    test('usesOwnBackend : vrai seulement pour pg', () {
      dotenv.loadFromString(envString: 'DB_TARGET=pg');
      expect(EnvConfig.usesOwnBackend, isTrue);
      for (final t in ['local', 'online', 'cloud']) {
        dotenv.loadFromString(envString: 'DB_TARGET=$t');
        expect(EnvConfig.usesOwnBackend, isFalse, reason: t);
      }
    });

    test('usesOwnBackend sans dotenv chargé → faux (pas d\'exception)', () {
      dotenv.clean(); // non initialisé : `dotenv.env` lèverait NotInitializedError
      expect(EnvConfig.usesOwnBackend, isFalse);
    });

    test('Realtime disponible sur pg depuis la E9b (SSE) ; miniatures non '
        '(Garage sans imgproxy)', () {
      dotenv.loadFromString(envString: 'DB_TARGET=pg');
      expect(EnvConfig.realtimeAvailable, isTrue);
      expect(EnvConfig.imageTransformEnabled, isFalse);
      dotenv.loadFromString(envString: 'DB_TARGET=local');
      expect(EnvConfig.realtimeAvailable, isTrue);
    });

    test('IMAGE_TRANSFORM_PG=true dans le .env ne réactive PAS les miniatures '
        '(la route /render/image n\'existe pas sur pg)', () {
      dotenv.loadFromString(envString: 'DB_TARGET=pg\nIMAGE_TRANSFORM_PG=true');
      expect(EnvConfig.imageTransformEnabled, isFalse);
    });
  });
}
