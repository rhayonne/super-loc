import 'package:habitafrance/data/post_signature_guide.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mémoire **locale à l'appareil** des items du guide « Prochaines étapes »
/// cochés à la main (assurance, aide au logement…). Ces items ne sont pas
/// déductibles des données, et aucune table ne les porte : un choix par appareil
/// suffit au rappel, et évite une migration pour une simple liste de courses.
///
/// Clé : une par (rôle, EDL), pour que le propriétaire et le locataire qui
/// partagent un navigateur ne se cochent pas mutuellement.
class GuideProgressStore {
  static String _key(String role, int edlId) => 'guide_done_${role}_$edlId';

  static Future<Set<GuideKind>> load(String role, int edlId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final names = prefs.getStringList(_key(role, edlId)) ?? const [];
      return {
        for (final k in GuideKind.values)
          if (names.contains(k.name)) k,
      };
    } catch (_) {
      return <GuideKind>{};
    }
  }

  static Future<void> save(String role, int edlId, Set<GuideKind> done) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _key(role, edlId),
        done.map((k) => k.name).toList(),
      );
    } catch (_) {
      // Best-effort : un échec d'écriture ne doit jamais casser l'écran.
    }
  }
}
