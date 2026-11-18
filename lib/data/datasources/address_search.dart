import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/utils/address_number.dart';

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

  /// Stratégie de recherche, indépendante du réseau (testable) : [fetch]
  /// exécute une URL et rend les suggestions (liste vide en cas d'échec).
  ///
  /// 1. saisie commençant par un numéro → `type=housenumber` d'abord ; si au
  ///    moins une adresse **avec ce numéro** existe, on la propose ;
  /// 2. sinon (pas de numéro, ou numéro inconnu de la BAN) → recherche large
  ///    (rues, communes, lieux-dits), comme avant.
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
        precise = keepMatchingNumber(
          number,
          await fetch(buildUri(q, housenumber: true)),
        );
      } catch (_) {
        // On retombe sur la recherche large.
      }
      if (precise.isNotEmpty) return precise;
    }
    try {
      return await fetch(buildUri(q));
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
