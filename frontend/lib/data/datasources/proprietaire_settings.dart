import 'package:habitafrance/data/models/proprietaire_settings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Accès à `Proprietaire_Settings` — les réglages du propriétaire **connecté**,
/// et de lui seul (RLS `proprietaire_settings_owner` : `owner_id = auth.uid()`).
///
/// **Pas de [DataCache]** : une seule ligne, lue puis modifiée sur le même
/// écran. Un cache ferait réapparaître l'ancien état de l'interrupteur juste
/// après un changement.
class ProprietaireSettingsDatasource {
  ProprietaireSettingsDatasource._();

  static final SupabaseClient _db = Supabase.instance.client;
  static const String _table = 'Proprietaire_Settings';

  /// Réglages de l'utilisateur connecté. Pas de ligne en base → valeurs par
  /// défaut (relances automatiques **activées**).
  static Future<ProprietaireSettings> getMine() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return ProprietaireSettings.defaults;

    final row = await _db
        .from(_table)
        .select('relances_auto')
        .eq('owner_id', uid)
        .maybeSingle();
    return ProprietaireSettings.fromMap(row);
  }

  /// Active / désactive les relances automatiques de l'utilisateur connecté.
  ///
  /// `owner_id` vient **de la session**, jamais de l'appelant (et la RLS
  /// refuserait toute autre ligne).
  static Future<ProprietaireSettings> setRelancesAuto(bool value) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      throw StateError('Aucun utilisateur connecté.');
    }

    final saved = await _db
        .from(_table)
        .upsert(
          ProprietaireSettings(relancesAuto: value).toUpsert(uid),
          onConflict: 'owner_id',
        )
        .select('relances_auto')
        .single();
    return ProprietaireSettings.fromMap(saved);
  }
}
