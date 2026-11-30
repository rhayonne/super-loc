import 'package:flutter/foundation.dart' show kIsWeb, PlatformDispatcher;
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localization/flutter_localization.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/retry_after_tracker.dart';
import 'package:habitafrance/presentation/my_app.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // RGPD (W4-12) : sans réseau vers fonts.gstatic.com. À activer avec
  // `--dart-define=FONTS_BUNDLED=true` UNE FOIS tous les .ttf présents dans
  // assets/google_fonts/ (voir son README.md) — sinon une police manquante
  // lèverait une erreur au lieu d'être téléchargée.
  if (const bool.fromEnvironment('FONTS_BUNDLED')) {
    GoogleFonts.config.allowRuntimeFetching = false;
  }

  // URLs sans « # » sur le web : libère le fragment pour les tokens Supabase
  // (lien d'invitation/confirmation) et active les routes par chemin.
  if (kIsWeb) usePathUrlStrategy();

  // Charge .env.dev ou .env.prod selon --dart-define=ENV (défaut: dev).
  await EnvConfig.load();

  // Base locale (Docker) ou en ligne selon DB_TARGET — voir EnvConfig.
  debugPrint('[Env] ENV=${EnvConfig.env} · DB_TARGET=${EnvConfig.dbTarget.name}');
  await Supabase.initialize(
    url: EnvConfig.supabaseUrl,
    publishableKey: EnvConfig.supabaseAnonKey,
    // Nouveau backend : relève le `Retry-After` des 429 (gotrue-dart le perd)
    // pour afficher « réessayez dans N s ». Rien de changé sur Supabase.
    httpClient: EnvConfig.usesOwnBackend ? RetryAfterClient() : null,
  );
  await FlutterLocalization.instance.ensureInitialized();

  // Empêche le freeze sur des erreurs async non gérées en Flutter web.
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[PlatformError] $error');
    return true; // marque comme géré → pas de crash
  };

  runApp(const MyApp());
}
