import 'package:shared_preferences/shared_preferences.dart';

/// Mot libre (« note ») saisi à l'inscription d'un **propriétaire**, gardé sur
/// l'appareil le temps de la confirmation d'e-mail.
///
/// Sur le nouveau backend le propriétaire n'est annoncé à l'administrateur
/// qu'**après** `POST /password/set` (le profil n'existe qu'à la confirmation —
/// `docs/infra/BACKEND_SPRING.md` § 11) ; la note ne peut pas voyager dans les
/// métadonnées du `/signup` (liste blanche) et le formulaire n'est plus là.
/// Elle attend donc ici, **best-effort** : si la personne confirme depuis un
/// autre navigateur, l'administrateur reçoit l'avis sans la note.
///
/// Ce n'est pas un secret, mais c'est du texte libre de la personne : lu une
/// seule fois puis effacé, borné à 2000 caractères (limite de `notify-proprietaire`).
class PendingSignupNote {
  PendingSignupNote._();

  static const int maxLength = 2000;

  static String _key(String email) =>
      'pending_signup_note:${email.trim().toLowerCase()}';

  static Future<void> save(String email, String? note) async {
    final n = note?.trim() ?? '';
    if (n.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(email),
      n.length > maxLength ? n.substring(0, maxLength) : n,
    );
  }

  /// Renvoie la note et l'**efface** ; `null` s'il n'y en a pas.
  static Future<String?> take(String email) async {
    final prefs = await SharedPreferences.getInstance();
    final k = _key(email);
    final v = prefs.getString(k);
    if (v != null) await prefs.remove(k);
    return v;
  }
}
