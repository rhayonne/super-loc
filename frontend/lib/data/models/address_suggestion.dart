class AddressSuggestion {
  final String label;
  final String city;
  final String postcode;
  final String department;
  final String region;

  /// Coordonnées WGS84 du point trouvé (null si la réponse n'en portait pas).
  /// Elles arrivaient déjà dans le GeoJSON de la BAN — on les jetait. C'est
  /// ce qui permet de placer l'immeuble sur la carte sans second appel.
  final double? latitude;
  final double? longitude;

  const AddressSuggestion({
    required this.label,
    required this.city,
    required this.postcode,
    required this.department,
    required this.region,
    this.latitude,
    this.longitude,
  });

  bool get hasCoordinates => latitude != null && longitude != null;

  factory AddressSuggestion.fromProperties(
    Map<String, dynamic> props, {
    /// `geometry.coordinates` du GeoJSON, dans l'ordre **[lon, lat]** — c'est
    /// la convention GeoJSON, l'inverse de l'ordre parlé « latitude, longitude ».
    /// L'inversion est l'erreur classique : elle place les biens français au
    /// large de la Somalie. La base refuse d'ailleurs les valeurs hors bornes
    /// (contrainte `immeubles_coordonnees_valides`).
    List<dynamic>? geometry,
  }) {
    final ctx = (props['context'] as String? ?? '').split(', ');
    final lon = geometry != null && geometry.length >= 2
        ? (geometry[0] as num?)?.toDouble()
        : null;
    final lat = geometry != null && geometry.length >= 2
        ? (geometry[1] as num?)?.toDouble()
        : null;
    return AddressSuggestion(
      label: props['label'] as String? ?? '',
      city: props['city'] as String? ?? '',
      postcode: props['postcode'] as String? ?? '',
      department: ctx.length > 1 ? ctx[1] : '',
      region: ctx.length > 2 ? ctx[2] : '',
      latitude: lat,
      longitude: lon,
    );
  }
}
