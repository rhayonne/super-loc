// Lógica PURA (sem Supabase) do « dernier état connu » por pièce/chambre (F4).
//
// Ao criar um EDL de entrada, cada pièce/chambre do imóvel recarrega o último
// estado conhecido a partir do EDL finalisé mais recente que a cobre — de forma
// INDEPENDENTE por pièce. Este arquivo decide (1) qual EDL serve de fonte para
// cada alvo e (2) o que se copia (sem identidade do locatário anterior).
// O executor (Supabase) fica em `datasources/edl_historique.dart`.
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:habitafrance/data/models/observation_edl.dart';

enum HistoriqueKind { piece, chambre }

enum HistoriqueStatut {
  repris,
  inchange,
  vierge;

  static HistoriqueStatut parse(String? raw) => switch (raw) {
    'inchange' => HistoriqueStatut.inchange,
    'vierge' => HistoriqueStatut.vierge,
    _ => HistoriqueStatut.repris,
  };
}

/// Alvo do carregamento : uma pièce ou uma chambre do imóvel.
class HistoriqueTarget {
  final HistoriqueKind kind;
  final int id;

  /// Nome da pièce / `room_name` da chambre.
  final String nom;

  /// true → a section da chambre no EDL alvo leva só o nome (EDL location, onde
  /// as chambres vivem no collectif) ; false → `CHAMBRE — nome` (privatif).
  final bool plainChambreSection;

  const HistoriqueTarget(
    this.kind,
    this.id,
    this.nom, {
    this.plainChambreSection = false,
  });

  /// Alvo a partir de um `tileId` de UI (`piece-12` / `chambre-3`).
  static HistoriqueTarget? fromTileId(
    String tileId,
    String nom, {
    bool plainChambreSection = false,
  }) {
    final parts = tileId.split('-');
    final id = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (id == null) return null;
    return switch (parts[0]) {
      'piece' => HistoriqueTarget(HistoriqueKind.piece, id, nom),
      'chambre' => HistoriqueTarget(
        HistoriqueKind.chambre,
        id,
        nom,
        plainChambreSection: plainChambreSection,
      ),
      _ => null,
    };
  }

  String get key => '${kind == HistoriqueKind.piece ? 'p' : 'c'}:$id';

  /// Nome da section no EDL ALVO (convenção do auto-seed).
  String get sectionNom =>
      kind == HistoriqueKind.piece || plainChambreSection
      ? nom.toUpperCase()
      : 'CHAMBRE — $nom'.toUpperCase();
}

/// Metadados de um EDL candidato (retorno da RPC `edl_candidats_historique`).
class HistoriqueCandidate {
  final int edlId;
  final String typeEdl; // 'entree' | 'sortie'
  final String partie; // 'commune' | 'privative'
  final int? chambreId;
  final DateTime dateEtatLieux;
  final DateTime? dateFinalisation;
  final List<String> sectionNoms;
  final Set<int> obsPieceIds;
  final Set<int> obsChambreIds;

  const HistoriqueCandidate({
    required this.edlId,
    required this.typeEdl,
    this.partie = 'commune',
    this.chambreId,
    required this.dateEtatLieux,
    this.dateFinalisation,
    this.sectionNoms = const [],
    this.obsPieceIds = const {},
    this.obsChambreIds = const {},
  });

  factory HistoriqueCandidate.fromMap(Map<String, dynamic> m) {
    Set<int> ids(dynamic v) =>
        (v as List?)?.map((e) => (e as num).toInt()).toSet() ?? <int>{};
    return HistoriqueCandidate(
      edlId: (m['edl_id'] as num).toInt(),
      typeEdl: m['type_edl'] as String? ?? 'entree',
      partie: m['partie'] as String? ?? 'commune',
      chambreId: (m['chambre_id'] as num?)?.toInt(),
      dateEtatLieux: DateTime.parse(m['date_etat_lieux'] as String),
      dateFinalisation: m['date_finalisation'] != null
          ? DateTime.parse(m['date_finalisation'] as String)
          : null,
      sectionNoms: ((m['section_noms'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      obsPieceIds: ids(m['obs_piece_ids']),
      obsChambreIds: ids(m['obs_chambre_ids']),
    );
  }

  /// A section [sectionNom] (do EDL fonte) corresponde ao alvo ?
  /// Pièce : nome exato. Chambre : exato ou `CHAMBRE — nome`. Nunca um
  /// `endsWith` solto (« TOILETTES WC 1 » não é « WC 1 »).
  static bool sectionMatches(HistoriqueTarget t, String sectionNom) {
    final s = _norm(sectionNom);
    final n = _norm(t.nom);
    if (s == n) return true;
    return t.kind == HistoriqueKind.chambre && s == _norm('CHAMBRE — ${t.nom}');
  }

  static String _norm(String v) =>
      v.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Nome da section deste candidato que cobre [t] (ou null).
  String? sectionFor(HistoriqueTarget t) {
    for (final s in sectionNoms) {
      if (sectionMatches(t, s)) return s;
    }
    return null;
  }

  bool hasObsFor(HistoriqueTarget t) => t.kind == HistoriqueKind.piece
      ? obsPieceIds.contains(t.id)
      : obsChambreIds.contains(t.id);

  bool covers(HistoriqueTarget t) => sectionFor(t) != null || hasObsFor(t);
}

/// Ordem de « mais recente primeiro » : data do EDL ↓, sortie antes de entrée no
/// mesmo dia (o estado de saída é o último conhecido), data de finalização ↓
/// (null por último), id ↓.
int compareCandidates(HistoriqueCandidate a, HistoriqueCandidate b) {
  final d = b.dateEtatLieux.compareTo(a.dateEtatLieux);
  if (d != 0) return d;
  final ta = a.typeEdl == 'sortie' ? 1 : 0;
  final tb = b.typeEdl == 'sortie' ? 1 : 0;
  if (ta != tb) return tb.compareTo(ta);
  final fa = a.dateFinalisation, fb = b.dateFinalisation;
  if (fa != fb) {
    if (fa == null) return 1;
    if (fb == null) return -1;
    final f = fb.compareTo(fa);
    if (f != 0) return f;
  }
  return b.edlId.compareTo(a.edlId);
}

/// Escolhe, para CADA alvo, o EDL fonte mais recente que o cobre (independente
/// por alvo). Candidatos [excludeEdlId] são ignorados. Alvos sem fonte ficam
/// fora do mapa (chave = [HistoriqueTarget.key]).
Map<String, HistoriqueCandidate> pickSources(
  List<HistoriqueTarget> targets,
  List<HistoriqueCandidate> candidates, {
  int? excludeEdlId,
}) {
  final sorted =
      candidates.where((c) => c.edlId != excludeEdlId).toList()
        ..sort(compareCandidates);
  final out = <String, HistoriqueCandidate>{};
  for (final t in targets) {
    for (final c in sorted) {
      if (c.covers(t)) {
        out[t.key] = c;
        break;
      }
    }
  }
  return out;
}

/// Observações do EDL fonte que dizem respeito ao alvo (sem adições).
/// Privativo legado (chambre_id nulo) é atribuído à chambre do próprio EDL.
List<ObservationEdl> observationsFor(
  HistoriqueTarget t,
  List<ObservationEdl> src, {
  int? sourceEdlChambreId,
}) {
  return src.where((o) {
    if (o.isAddition) return false;
    if (t.kind == HistoriqueKind.piece) return o.pieceId == t.id;
    return o.pieceId == null &&
        (o.chambreId ?? sourceEdlChambreId) == t.id;
  }).toList();
}

/// Observação a inserir no EDL alvo : conteúdo do estado do bem, SEM identidade
/// — autor re-etiquetado `proprietaire` (nunca « Ajouté par le locataire »),
/// sem data/id da fonte, nunca addition. [photos] = fotos já COPIADAS para o
/// espaço do EDL alvo.
ObservationEdl buildCopiedObservation(
  ObservationEdl src, {
  required int targetEdlId,
  required List<String> photos,
}) => ObservationEdl(
  etatDesLieuxId: targetEdlId,
  wallKey: src.wallKey,
  pieceId: src.pieceId,
  chambreId: src.chambreId,
  description: src.description,
  photos: photos,
  authorRole: 'proprietaire',
  isAddition: false,
);

/// Section + lignes a criar no EDL alvo (estado preservado; ids descartados).
EdlSection buildCopiedSection(
  EdlSection src, {
  required int targetEdlId,
  required String nom,
  required int ordre,
}) => EdlSection(
  etatDesLieuxId: targetEdlId,
  nom: nom,
  ordre: ordre,
  commentaireGlobal: src.commentaireGlobal,
  lignes: [
    for (final l in src.lignes)
      EdlLigne(
        sectionId: 0,
        equipement: l.equipement,
        natureNombre: l.natureNombre,
        etatUsure: l.etatUsure,
        fonctionnement: l.fonctionnement,
        commentaires: l.commentaires,
        ordre: l.ordre,
      ),
  ],
);

/// Selo textual « Dernier état connu — EDL du JJ/MM/AAAA ».
String historiqueBadgeLabel(DateTime d) {
  String p(int v) => v.toString().padLeft(2, '0');
  return 'Dernier état connu — EDL du ${p(d.day)}/${p(d.month)}/${d.year}';
}
