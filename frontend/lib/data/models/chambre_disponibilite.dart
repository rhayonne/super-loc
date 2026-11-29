/// Disponibilité d'une chambre (RPC `chambre_disponibilite`).
///
/// `dateDisponible` : date de libération connue (`today` si déjà libre,
/// `null` si occupée sans date de fin de bail connue — ex. marquée « louée »
/// manuellement, sans EDL lié).
class ChambreDisponibiliteModel {
  final int chambreId;
  final bool disponible;
  final DateTime? dateDisponible;

  const ChambreDisponibiliteModel({
    required this.chambreId,
    required this.disponible,
    this.dateDisponible,
  });

  /// Premier jour où la chambre est réellement **libre**.
  ///
  /// Pour une chambre louée, la RPC renvoie la **fin du bail** (dernier jour
  /// occupé) : la chambre n'est libre que le lendemain. « Libre le 30/11 »
  /// laissait croire qu'on pouvait emménager le dernier jour du bail en
  /// cours — d'où « Libre à partir du 01/12 » (fin + 1 jour). Pour une
  /// chambre déjà libre, c'est la date renvoyée telle quelle (aujourd'hui).
  /// `null` = louée sans fin de bail connue.
  DateTime? get dateLibre {
    final d = dateDisponible;
    if (d == null) return null;
    if (disponible) return d;
    // Arithmétique calendaire (pas `+ 24 h`) : insensible au changement
    // d'heure.
    return DateTime(d.year, d.month, d.day + 1);
  }

  /// Sera libre au plus tard le [date] donné (déjà libre ou premier jour libre
  /// connu ≤ date) — même date que celle affichée (« Libre à partir du … »).
  bool disponibleAvant(DateTime date) {
    final d = dateLibre;
    if (d == null) return false;
    return !d.isAfter(date);
  }

  factory ChambreDisponibiliteModel.fromMap(Map<String, dynamic> map) {
    final raw = map['date_disponible'] as String?;
    return ChambreDisponibiliteModel(
      chambreId: (map['chambre_id'] as num).toInt(),
      disponible: map['disponible'] as bool? ?? false,
      dateDisponible: raw != null ? DateTime.parse(raw) : null,
    );
  }
}
