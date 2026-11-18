import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:habitafrance/data/models/users_client.dart' show UserType;

/// Ce qu'un visiteur voulait faire quand il a dû créer un compte : **contacter
/// le propriétaire** de telle annonce. Sans cette mémoire, choisir « S'inscrire »
/// dans le pop-up de connexion faisait perdre l'intention (audit B1) : après
/// l'inscription et la confirmation par e-mail, on retombait sur un tableau de
/// bord vide, sans retrouver l'annonce.
///
/// Données minimales et non sensibles (un identifiant d'annonce) ; jamais de
/// message saisi.
class ContactIntent {
  /// Chambre visée (null si l'annonce est un immeuble entier).
  final int? chambreId;

  /// Immeuble visé quand [chambreId] est null.
  final int? immeubleId;

  /// Nom lisible pour l'avertissement (« Chambre 2 »), s'il est connu.
  final String? label;

  const ContactIntent({this.chambreId, this.immeubleId, this.label})
      : assert(chambreId != null || immeubleId != null);

  @override
  bool operator ==(Object other) =>
      other is ContactIntent &&
      other.chambreId == chambreId &&
      other.immeubleId == immeubleId &&
      other.label == label;

  @override
  int get hashCode => Object.hash(chambreId, immeubleId, label);
}

/// Arguments de la route `/chambre` quand il faut plus que l'identifiant : la
/// reprise d'une intention de contact ouvre la fiche **et** le pop-up
/// « Entrer en contact » ([resumeContact]). Les autres appelants continuent de
/// passer un simple `int` (voir `my_app.dart`).
class ChambreRouteArgs {
  final int chambreId;
  final bool resumeContact;
  const ChambreRouteArgs(this.chambreId, {this.resumeContact = false});

  /// Accepte l'ancien format (`int`) comme le nouveau ; null si incompris.
  static ChambreRouteArgs? from(Object? arguments) {
    if (arguments is ChambreRouteArgs) return arguments;
    if (arguments is int) return ChambreRouteArgs(arguments);
    return null;
  }
}

/// Faut-il ouvrir **automatiquement** le pop-up de contact à l'ouverture de la
/// fiche ? Décision pure (testée sans widget) : le widget ne fait que l'exécuter.
///
/// Oui seulement si la reprise a été demandée ([resumeRequested]), qu'elle n'a
/// pas déjà eu lieu ([alreadyHandled]), que la personne connectée est un
/// **locataire** et qu'il n'existe **pas déjà** de discussion ([demandeId] null)
/// — dans ce cas le bouton « Discuter avec le propriétaire » prend le relais.
bool shouldResumeContact({
  required bool resumeRequested,
  required bool alreadyHandled,
  required UserType? userType,
  required int? demandeId,
}) =>
    resumeRequested &&
    !alreadyHandled &&
    userType == UserType.locataire &&
    demandeId == null;

/// Mémoire **locale à l'appareil** de l'intention de contact (SharedPreferences,
/// pas un état statique : sur le web le lien de confirmation s'ouvre souvent
/// dans un **nouvel onglet**, qui ne partagerait rien en mémoire).
///
/// - **Consommation unique** : [take] lit puis efface — on ne rejoue jamais une
///   intention deux fois.
/// - **TTL** ([ttl]) : une intention ancienne n'est plus la volonté de la
///   personne ; passé ce délai elle est ignorée (et effacée).
/// - Best-effort : une erreur de stockage ne casse jamais l'inscription.
class ContactIntentStore {
  ContactIntentStore._();

  static const _key = 'contact_intent_v1';

  /// Durée de validité. Courte : couvre inscription + confirmation d'e-mail +
  /// première connexion dans la foulée, pas « un retour la semaine suivante ».
  static const ttl = Duration(hours: 6);

  /// Annonce **actuellement affichée** dans le cadre de l'accueil, publiée par
  /// `HomePage` : le pop-up de connexion (qui ne connaît pas l'annonce) s'en
  /// sert pour mémoriser l'intention quand le visiteur choisit « S'inscrire ».
  static ContactIntent? viewing;

  /// Mémorise [intent] (écrase une intention précédente).
  static Future<void> save(ContactIntent intent, {DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'chambreId': intent.chambreId,
          'immeubleId': intent.immeubleId,
          'label': intent.label,
          'at': (now ?? DateTime.now()).toIso8601String(),
        }),
      );
    } catch (_) {/* best-effort */}
  }

  /// Lit **sans** consommer (utile pour adapter un message, ex. « vous
  /// reviendrez à l'annonce »). Null si absente, expirée ou illisible.
  static Future<ContactIntent?> peek({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return null;
      final intent = _decode(raw, now ?? DateTime.now());
      if (intent == null) await prefs.remove(_key); // expirée / corrompue
      return intent;
    } catch (_) {
      return null;
    }
  }

  /// Lit **et efface** : consommation unique. Null si rien de valide.
  static Future<ContactIntent?> take({DateTime? now}) async {
    final intent = await peek(now: now);
    await clear();
    return intent;
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {/* best-effort */}
  }

  static ContactIntent? _decode(String raw, DateTime now) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final at = DateTime.tryParse('${m['at']}');
      if (at == null) return null;
      final age = now.difference(at);
      // age < 0 : horloge reculée → on ne fait pas confiance à l'horodatage.
      if (age.isNegative || age > ttl) return null;
      final chambreId = m['chambreId'];
      final immeubleId = m['immeubleId'];
      if (chambreId is! int && immeubleId is! int) return null;
      return ContactIntent(
        chambreId: chambreId is int ? chambreId : null,
        immeubleId: immeubleId is int ? immeubleId : null,
        label: m['label'] is String ? m['label'] as String : null,
      );
    } catch (_) {
      return null;
    }
  }
}
