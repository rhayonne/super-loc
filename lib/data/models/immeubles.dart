import 'package:habitafrance/utils/date_time_utils.dart';
import 'package:habitafrance/data/models/immeuble_type.dart';

class ImmeublesModel {
  final int id;
  final String? ownerId;
  final int? typeId;
  final ImmeubleTypeModel? type;
  final String name;
  final String? address;
  final double? totalM2;
  final String? description;
  final List<String> commonPhotos;
  final bool isActive;
  final String? mainPhoto;
  final String? city;
  final String? region;
  final String? department;
  final String? codePostal;

  /// Coordonnées WGS84 géocodées depuis l'adresse (BAN). Null tant que
  /// l'adresse n'a pas pu être géocodée — l'immeuble est alors absent de la
  /// carte, mais reste présent dans la liste. Voir [hasCoordinates].
  final double? latitude;
  final double? longitude;

  final DateTime? createdAt;
  final bool bailLocation;
  final bool bailIndividuel;
  final double? prixLoyer;
  final bool? locationMeuble;
  final int? entrepriseId;

  // Champs contrat / bail
  final double? depotGarantieMois; // nb de mois (1 ou 2 selon meublé)
  final String? dpeClasse;         // A–G
  final String? irlReference;      // ex. "T3 2025 — 145.56"
  final int? dureeBailMois;        // durée en mois (12 ou 36 selon type)

  ImmeublesModel({
    required this.id,
    required this.name,
    this.ownerId,
    this.entrepriseId,
    this.typeId,
    this.type,
    this.address,
    this.totalM2,
    this.description,
    this.commonPhotos = const [],
    this.isActive = true,
    this.mainPhoto,
    this.city,
    this.region,
    this.department,
    this.codePostal,
    this.latitude,
    this.longitude,
    this.createdAt,
    this.bailLocation = false,
    this.bailIndividuel = false,
    this.prixLoyer,
    this.locationMeuble,
    this.depotGarantieMois,
    this.dpeClasse,
    this.irlReference,
    this.dureeBailMois,
  });

  String? get bailLabel {
    if (bailLocation) return 'Location';
    if (bailIndividuel) return 'Bail individuel (Colocation)';
    return null;
  }

  String get nome => name;

  /// Durée légale minimale en mois selon le type de bail.
  int get dureeLegaleDefaut => (locationMeuble == true) ? 12 : 36;

  /// Dépôt de garantie légal maximum en mois.
  int get depotGarantieLegalMax => (locationMeuble == true) ? 2 : 1;

  factory ImmeublesModel.fromMap(Map<String, dynamic> map) {
    final rawType = map['Immeuble_Types_Reference'];
    return ImmeublesModel(
      id: map['id'] as int,
      name: (map['name'] ?? map['nome'] ?? '') as String,
      ownerId: map['owner_id'] as String?,
      entrepriseId: (map['entreprise_id'] as num?)?.toInt(),
      typeId: map['type_id'] as int?,
      type: rawType is Map
          ? ImmeubleTypeModel.fromMap(Map<String, dynamic>.from(rawType))
          : null,
      address: map['address'] as String?,
      totalM2: (map['total_m2'] as num?)?.toDouble(),
      description: map['description'] as String?,
      commonPhotos: _photosFromAny(map['common_photos']),
      isActive: (map['is_active'] as bool?) ?? true,
      mainPhoto: map['main_photo'] as String?,
      city: map['city'] as String?,
      region: map['region'] as String?,
      department: map['department'] as String?,
      codePostal: map['code_postal'] as String?,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      createdAt: map['created_at'] != null
          ? parseTimestamptz(map['created_at'] as String)
          : null,
      bailLocation: (map['bail_location'] as bool?) ?? false,
      bailIndividuel: (map['bail_individuel'] as bool?) ?? false,
      prixLoyer: (map['prix_loyer'] as num?)?.toDouble(),
      locationMeuble: map['location_meuble'] as bool?,
      depotGarantieMois: (map['depot_garantie_mois'] as num?)?.toDouble(),
      dpeClasse: map['dpe_classe'] as String?,
      irlReference: map['irl_reference'] as String?,
      dureeBailMois: (map['duree_bail_mois'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toInsert() => {
        if (ownerId != null) 'owner_id': ownerId,
        if (entrepriseId != null) 'entreprise_id': entrepriseId,
        if (typeId != null) 'type_id': typeId,
        'name': name,
        if (address != null) 'address': address,
        if (totalM2 != null) 'total_m2': totalM2,
        if (description != null) 'description': description,
        'common_photos': commonPhotos,
        'is_active': isActive,
        'main_photo': mainPhoto,
        if (city != null) 'city': city,
        if (region != null) 'region': region,
        if (department != null) 'department': department,
        if (codePostal != null) 'code_postal': codePostal,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'bail_location': bailLocation,
        'bail_individuel': bailIndividuel,
        if (prixLoyer != null) 'prix_loyer': prixLoyer,
        if (locationMeuble != null) 'location_meuble': locationMeuble,
        'depot_garantie_mois': depotGarantieMois,
        if (dpeClasse != null) 'dpe_classe': dpeClasse,
        if (irlReference != null) 'irl_reference': irlReference,
        if (dureeBailMois != null) 'duree_bail_mois': dureeBailMois,
      };

  /// L'immeuble est-il plaçable sur la carte ?
  bool get hasCoordinates => latitude != null && longitude != null;

  static List<String> _photosFromAny(dynamic raw) {
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return const [];
  }
}
