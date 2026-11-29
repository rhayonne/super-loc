import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/utils/address_number.dart';
import 'package:habitafrance/utils/address_street.dart';
import 'package:habitafrance/utils/address_tokens.dart';

class AddressSearchService {
  static const _host = 'data.geopf.fr';
  static const _path = '/geocodage/search/';

  /// URL de recherche BAN. L'ancien domaine api-adresse.data.gouv.fr est
  /// déprécié/sunset depuis le 31/01/2026 et redirige vers data.geopf.fr — même
  /// format de réponse GeoJSON.
  ///
  /// [housenumber] ajoute `type=housenumber` : la BAN ne rend alors que des
  /// points **à l'adresse** (avec numéro), jamais une rue entière. Sans ce
  /// filtre, « 24 rue Saint-Pierre Caen » ne ramenait que « Rue Saint-Pierre
  /// 14000 Caen » (centre de la rue).
  static Uri buildUri(String query, {bool housenumber = false}) {
    final cp = postcodeIn(query);
    return Uri.https(_host, _path, {
      'q': query.trim(),
      'limit': '6',
      'autocomplete': '1',
      // Code postal tapé → filtre exact côté BAN : évite la rue homonyme d'une
      // autre commune (« rue Saint-Pierre » existe partout).
      'postcode': ?cp,
      if (housenumber) 'type': 'housenumber',
    });
  }

  /// Code postal (5 chiffres isolés) présent dans la saisie, sinon `null`.
  /// Un nombre en tête (numéro de voie) de moins de 5 chiffres n'en est pas un.
  static String? postcodeIn(String query) =>
      RegExp(r'(?<![\d])(\d{5})(?![\d])').firstMatch(query)?.group(1);

  /// La saisie commence-t-elle par un numéro de voie ? (même grammaire que
  /// `keepTypedHouseNumber` ; un code postal n'en est pas un.)
  static bool startsWithHouseNumber(String query) =>
      typedHouseNumber(query.trim()) != null;

  /// Ne garde que les suggestions dont le libellé porte **le même numéro**
  /// que celui tapé : avec `type=housenumber` la BAN peut répondre « 22 rue X »
  /// à « 24 rue X » — proposer 22 comme si c'était 24 serait faux.
  static List<AddressSuggestion> keepMatchingNumber(
    String number,
    List<AddressSuggestion> suggestions,
  ) => [
    for (final s in suggestions)
      if (typedHouseNumber(s.label) == number) s,
  ];

  static const _wayAliases = {
    'av': 'avenue',
    'bd': 'boulevard',
    'bld': 'boulevard',
    'r': 'rue',
    'pl': 'place',
    'imp': 'impasse',
    'all': 'allee',
    'rte': 'route',
    'ch': 'chemin',
  };

  /// Mots de liaison : un « de la » omis ou ajouté ne change pas la rue.
  static const _fillers = {'de', 'du', 'des', 'la', 'le', 'les', 'l', 'd'};

  /// Mots de la **voie** : sans numéro de voie (+ `bis`/`ter`), sans code
  /// postal, sans la ville de la suggestion.
  static List<String> _streetTokens(String text, {String? city}) {
    final cityTokens = {...addressTokens(city ?? '')};
    var tokens = addressTokens(text);
    if (tokens.isNotEmpty && typedHouseNumber('${tokens.first} x') != null) {
      tokens = tokens.sublist(1);
      if (tokens.isNotEmpty && const {'bis', 'ter', 'quater'}.contains(tokens.first)) {
        tokens = tokens.sublist(1);
      }
    }
    return [
      for (final t in tokens)
        if (!RegExp(r'^\d{5}$').hasMatch(t) && !cityTokens.contains(t))
          _wayAliases[t] ?? t,
    ];
  }

  /// La voie de [s] est-elle celle que la personne a tapée ?
  ///
  /// Cause racine du « 24 rue Saint-Pierre introuvable » : avec
  /// `type=housenumber`, la BAN, ne trouvant aucun 24 rue Saint-Pierre à Caen,
  /// répond « 24 Rue Pierre Girard », « 24 Rue Isidore Pierre »… — des rues
  /// **qui portent le bon numéro** mais pas la bonne rue. Filtrer sur le seul
  /// numéro les faisait passer pour des résultats précis, et la rue (sans
  /// numéro) n'était jamais proposée.
  ///
  /// Chaque mot tapé (hors numéro, code postal, ville de la suggestion et mots
  /// de liaison) doit figurer dans la voie proposée ; le dernier peut n'en être
  /// qu'un début (saisie en cours).
  static bool streetMatches(String typed, AddressSuggestion s) {
    final candidate = streetOnly(s.label, postcode: s.postcode, city: s.city);
    final have = _streetTokens(candidate, city: s.city).toSet();
    final want = [
      for (final t in _streetTokens(typed, city: s.city))
        if (!_fillers.contains(t)) t,
    ];
    for (var i = 0; i < want.length; i++) {
      final isLast = i == want.length - 1;
      final t = want[i];
      final ok = have.contains(t) || (isLast && have.any((h) => h.startsWith(t)));
      if (!ok) return false;
    }
    return true;
  }

  /// Suggestions **numérotées** (« 24 Rue … ») qui ne sont ni le bon numéro ni
  /// la bonne voie sont du bruit : on les retire. Les rues sans numéro restent.
  static List<AddressSuggestion> _dropWrongNumbered(
    String typed,
    String number,
    List<AddressSuggestion> suggestions,
  ) => [
    for (final s in suggestions)
      if (typedHouseNumber(s.label) == null ||
          (typedHouseNumber(s.label) == number && streetMatches(typed, s)))
        s,
  ];

  /// Stratégie de recherche, indépendante du réseau (testable) : [fetch]
  /// exécute une URL et rend les suggestions (liste vide en cas d'échec).
  ///
  /// 1. saisie commençant par un numéro → `type=housenumber` d'abord ; si au
  ///    moins une adresse **avec ce numéro ET cette voie** existe, on la
  ///    propose ;
  /// 2. sinon (pas de numéro, ou numéro inconnu de la BAN) → recherche large
  ///    (rues, communes, lieux-dits) ; avec un numéro tapé, les adresses
  ///    numérotées d'une autre voie en sont retirées (le numéro tapé est
  ///    rendu à la rue choisie par `keepTypedHouseNumber`) ;
  /// 3. rien de pertinent → même recherche **sans** le numéro (la rue seule).
  static Future<List<AddressSuggestion>> searchWith(
    String query,
    Future<List<AddressSuggestion>> Function(Uri uri) fetch,
  ) async {
    final q = query.trim();
    if (q.length < 3) return const [];
    final number = typedHouseNumber(q);
    if (number != null) {
      List<AddressSuggestion> precise = const [];
      try {
        precise = [
          for (final s in keepMatchingNumber(
            number,
            await fetch(buildUri(q, housenumber: true)),
          ))
            if (streetMatches(q, s)) s,
        ];
      } catch (_) {
        // On retombe sur la recherche large.
      }
      if (precise.isNotEmpty) return precise;
    }
    try {
      final wide = await fetch(buildUri(q));
      if (number == null) return wide;
      final kept = _dropWrongNumbered(q, number, wide);
      if (kept.isNotEmpty) return kept;
      // Que du bruit numéroté : on cherche la rue seule.
      final streetOnlyQuery = q.replaceFirst(
        RegExp(r'^\s*\d{1,4}(?:\s?(?:bis|ter|quater)|[a-d])?[\s,]+', caseSensitive: false),
        '',
      );
      if (streetOnlyQuery.length >= 3 && streetOnlyQuery != q) {
        return _dropWrongNumbered(
          q,
          number,
          await fetch(buildUri(streetOnlyQuery)),
        );
      }
      return kept;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<AddressSuggestion>> search(String query) =>
      searchWith(query, _fetch);

  static Future<List<AddressSuggestion>> _fetch(Uri uri) async {
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return const [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = (data['features'] as List?) ?? [];
      return features.map((f) {
        final feature = f as Map<String, dynamic>;
        final geom = feature['geometry'] as Map<String, dynamic>?;
        return AddressSuggestion.fromProperties(
          feature['properties'] as Map<String, dynamic>,
          geometry: geom?['coordinates'] as List<dynamic>?,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}
