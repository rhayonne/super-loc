/// Archive IMMUABLE d'un contrat finalisé (table `Contrat_Archives`, F11).
///
/// Créée côté base, atomiquement, quand l'EDL de sortie passe à `finalise`.
/// Le [snapshot] est la source de vérité (aucune clé étrangère) ; les [documents]
/// pointent vers les EDL gelés, dont les PDF sont régénérés à la demande.
class ContratArchive {
  final int id;
  final int? edlEntreeId;
  final int edlSortieId;
  final String proprietaireId;
  final String? locataireId;
  final int? immeubleId;
  final int? chambreId;
  final Map<String, dynamic> snapshot;
  final Map<String, dynamic> documents;
  final DateTime archivedAt;

  const ContratArchive({
    required this.id,
    required this.edlEntreeId,
    required this.edlSortieId,
    required this.proprietaireId,
    required this.locataireId,
    required this.immeubleId,
    required this.chambreId,
    required this.snapshot,
    required this.documents,
    required this.archivedAt,
  });

  static Map<String, dynamic> _map(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v');

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.tryParse('$v');

  factory ContratArchive.fromMap(Map<String, dynamic> m) => ContratArchive(
        id: _int(m['id'])!,
        edlEntreeId: _int(m['edl_entree_id']),
        edlSortieId: _int(m['edl_sortie_id'])!,
        proprietaireId: m['proprietaire_id'] as String,
        locataireId: m['locataire_id'] as String?,
        immeubleId: _int(m['immeuble_id']),
        chambreId: _int(m['chambre_id']),
        snapshot: _map(m['snapshot']),
        documents: _map(m['documents']),
        archivedAt: _date(m['archived_at']) ?? DateTime.now(),
      );

  Map<String, dynamic> get _immeuble => _map(snapshot['immeuble']);
  Map<String, dynamic> get _chambre => _map(snapshot['chambre']);
  Map<String, dynamic> get _dates => _map(snapshot['dates']);

  String? get immeubleNom => _immeuble['nom'] as String?;
  String? get adresse {
    final parts = [
      _immeuble['adresse'],
      [_immeuble['code_postal'], _immeuble['ville']]
          .where((e) => e != null && '$e'.isNotEmpty)
          .join(' '),
    ].where((e) => e != null && '$e'.isNotEmpty).join(', ');
    return parts.isEmpty ? null : parts;
  }

  String? get chambreNom => _chambre['nom'] as String?;

  /// « Immeuble · Chambre » (ou l'immeuble seul).
  String get lieuLabel {
    final i = immeubleNom ?? 'Bien';
    final c = chambreNom;
    return c == null || c.isEmpty ? i : '$i · $c';
  }

  String? get proprietaireNom => _map(snapshot['proprietaire'])['nom'] as String?;

  List<String> get preneursNoms => (snapshot['preneurs'] is List)
      ? (snapshot['preneurs'] as List)
          .map((p) => _map(p)['nom'])
          .where((n) => n != null && '$n'.trim().isNotEmpty)
          .map((n) => '$n')
          .toList()
      : const [];

  int get garantsCount =>
      snapshot['garants'] is List ? (snapshot['garants'] as List).length : 0;

  double? get loyer => (snapshot['loyer'] as num?)?.toDouble();
  num? get depotGarantieMois => snapshot['depot_garantie_mois'] as num?;
  bool get isIndividuel => snapshot['type_bail'] == 'individuel';

  DateTime? get debutBail => _date(_dates['debut_bail']);
  DateTime? get finBail => _date(_dates['fin_bail']);
  DateTime? get dateEntree => _date(_dates['entree_edl']);
  DateTime? get dateSortie => _date(_dates['sortie_edl']);

  /// Le bail avait été signé des deux parties au moment de l'archivage.
  bool get bailSigne => _map(documents['bail'])['signe'] == true;

  /// Id de l'EDL collectif (parties communes) lié à l'entrée / la sortie.
  int? get collectifEntreeId => _int(documents['edl_collectif_entree_id']);
  int? get collectifSortieId => _int(documents['edl_collectif_sortie_id']);

  /// Vrai si l'archive est un contrat de **bail individuel** (privatif + commun).
  bool get hasCollectif => isIndividuel;
}
