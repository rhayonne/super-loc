import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/edl_historique_logic.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:habitafrance/data/models/observation_edl.dart';

HistoriqueCandidate cand(
  int id,
  String date, {
  String type = 'entree',
  String? fin,
  List<String> sections = const [],
  Set<int> obsP = const {},
  Set<int> obsC = const {},
  int? chambre,
}) => HistoriqueCandidate(
  edlId: id,
  typeEdl: type,
  chambreId: chambre,
  dateEtatLieux: DateTime.parse(date),
  dateFinalisation: fin == null ? null : DateTime.parse(fin),
  sectionNoms: sections,
  obsPieceIds: obsP,
  obsChambreIds: obsC,
);

const cuisine = HistoriqueTarget(HistoriqueKind.piece, 1, 'Cuisine');
const sejour = HistoriqueTarget(HistoriqueKind.piece, 2, 'Séjour');
const wc1 = HistoriqueTarget(HistoriqueKind.piece, 3, 'WC 1');
const ch1 = HistoriqueTarget(HistoriqueKind.chambre, 10, 'Chambre 1');

void main() {
  group('pickSources — indépendant par pièce', () {
    test('cuisine d\'un EDL, séjour d\'un autre', () {
      final a = cand(1, '2026-03-01', sections: ['CUISINE', 'SÉJOUR']);
      final b = cand(2, '2026-06-01', sections: ['CUISINE']);
      final c = cand(3, '2026-01-01', sections: ['SÉJOUR']);
      final r = pickSources([cuisine, sejour], [a, b, c]);
      expect(r[cuisine.key]!.edlId, 2); // plus récent couvrant la cuisine
      expect(r[sejour.key]!.edlId, 1); // b ne couvre pas le séjour
    });

    test('cible sans source absente du résultat ; EDL exclu ignoré', () {
      final a = cand(1, '2026-03-01', sections: ['CUISINE']);
      final r = pickSources([cuisine, sejour], [a], excludeEdlId: 1);
      expect(r, isEmpty);
    });

    test('couverture par observations seules (non meublé)', () {
      final a = cand(1, '2026-03-01', obsP: {2});
      expect(pickSources([sejour], [a])[sejour.key]!.edlId, 1);
    });
  });

  group('départage', () {
    test('date la plus récente gagne quel que soit l\'ordre de la liste', () {
      final old = cand(9, '2026-01-01', sections: ['CUISINE']);
      final recent = cand(1, '2026-05-01', sections: ['CUISINE']);
      expect(pickSources([cuisine], [old, recent])[cuisine.key]!.edlId, 1);
      expect(pickSources([cuisine], [recent, old])[cuisine.key]!.edlId, 1);
    });

    test('même jour : la sortie l\'emporte sur l\'entrée', () {
      final e = cand(8, '2026-05-01', sections: ['CUISINE']);
      final s = cand(2, '2026-05-01', type: 'sortie', sections: ['CUISINE']);
      expect(pickSources([cuisine], [e, s])[cuisine.key]!.edlId, 2);
    });

    test('même jour/type : date de finalisation, null en dernier, puis id', () {
      final a = cand(1, '2026-05-01', sections: ['CUISINE']);
      final b = cand(2, '2026-05-01', fin: '2026-05-02', sections: ['CUISINE']);
      final c = cand(3, '2026-05-01', fin: '2026-05-03', sections: ['CUISINE']);
      expect(pickSources([cuisine], [a, b, c])[cuisine.key]!.edlId, 3);
      expect(pickSources([cuisine], [a, b])[cuisine.key]!.edlId, 2);
      final d = cand(5, '2026-05-01', sections: ['CUISINE']);
      expect(pickSources([cuisine], [a, d])[cuisine.key]!.edlId, 5);
    });
  });

  group('correspondance des noms', () {
    test('« WC 1 » ne correspond pas à « TOILETTES WC 1 »', () {
      expect(HistoriqueCandidate.sectionMatches(wc1, 'TOILETTES WC 1'), isFalse);
      expect(HistoriqueCandidate.sectionMatches(wc1, 'wc  1'), isTrue);
    });

    test('chambre : exact ou « CHAMBRE — nom » ; pièce : exact seulement', () {
      expect(
        HistoriqueCandidate.sectionMatches(ch1, 'CHAMBRE — CHAMBRE 1'),
        isTrue,
      );
      expect(HistoriqueCandidate.sectionMatches(ch1, 'CHAMBRE 1'), isTrue);
      expect(HistoriqueCandidate.sectionMatches(ch1, 'CHAMBRE 11'), isFalse);
      const piece = HistoriqueTarget(HistoriqueKind.piece, 4, 'Chambre 1');
      expect(
        HistoriqueCandidate.sectionMatches(piece, 'CHAMBRE — CHAMBRE 1'),
        isFalse,
      );
    });

    test('noms de section côté EDL cible', () {
      expect(cuisine.sectionNom, 'CUISINE');
      expect(ch1.sectionNom, 'CHAMBRE — CHAMBRE 1');
      const plain = HistoriqueTarget(
        HistoriqueKind.chambre, 10, 'Chambre 1',
        plainChambreSection: true,
      );
      expect(plain.sectionNom, 'CHAMBRE 1');
    });

    test('fromTileId', () {
      expect(HistoriqueTarget.fromTileId('piece-12', 'X')!.key, 'p:12');
      expect(HistoriqueTarget.fromTileId('chambre-3', 'X')!.key, 'c:3');
      expect(HistoriqueTarget.fromTileId('autre-3', 'X'), isNull);
    });
  });

  group('copie sans identité', () {
    const loc = ObservationEdl(
      id: 7,
      etatDesLieuxId: 99,
      wallKey: 'fond',
      pieceId: 1,
      description: 'tache',
      photos: ['doc:etat_de_lieux/99/x.jpg'],
      authorRole: 'locataire',
    );

    test('re-étiquetée proprietaire, photos remplacées, jamais addition', () {
      final o = buildCopiedObservation(
        loc,
        targetEdlId: 5,
        photos: ['doc:etat_de_lieux/5/y.jpg'],
      );
      expect(o.authorRole, 'proprietaire');
      expect(o.isAddition, isFalse);
      expect(o.etatDesLieuxId, 5);
      expect(o.id, isNull);
      expect(o.createdAt, isNull);
      expect(o.photos, ['doc:etat_de_lieux/5/y.jpg']);
      expect(o.description, 'tache');
    });

    test('observationsFor : sans additions, privatif legacy → chambre de l\'EDL',
        () {
      const add = ObservationEdl(
        etatDesLieuxId: 99, pieceId: 1, description: 'a', isAddition: true);
      const legacy = ObservationEdl(
        etatDesLieuxId: 99, description: 'legacy'); // chambre_id null
      const autre = ObservationEdl(
        etatDesLieuxId: 99, chambreId: 11, description: 'autre');
      expect(observationsFor(cuisine, [loc, add]).length, 1);
      expect(
        observationsFor(ch1, [legacy, autre], sourceEdlChambreId: 10),
        [legacy],
      );
      expect(observationsFor(ch1, [legacy], sourceEdlChambreId: 11), isEmpty);
    });

    test('section copiée garde l\'état, perd les ids', () {
      const src = EdlSection(
        id: 4, etatDesLieuxId: 99, nom: 'CUISINE', commentaireGlobal: 'ok',
        lignes: [
          EdlLigne(id: 8, sectionId: 4, equipement: 'Évier',
              etatUsure: 'U', fonctionnement: 'ok', commentaires: 'rayé'),
        ],
      );
      final c = buildCopiedSection(src, targetEdlId: 5, nom: 'CUISINE', ordre: 2);
      expect(c.id, isNull);
      expect(c.etatDesLieuxId, 5);
      expect(c.lignes.single.etatUsure, 'U');
      expect(c.lignes.single.id, isNull);
    });
  });

  test('selo', () {
    expect(historiqueBadgeLabel(DateTime(2026, 3, 5)),
        'Dernier état connu — EDL du 05/03/2026');
  });

  test('fromMap tolère les tableaux vides', () {
    final c = HistoriqueCandidate.fromMap({
      'edl_id': 4, 'type_edl': 'sortie', 'partie': 'privative',
      'chambre_id': 2, 'date_etat_lieux': '2026-01-02',
      'date_finalisation': null, 'section_noms': ['A'],
      'obs_piece_ids': [], 'obs_chambre_ids': [2],
    });
    expect(c.obsChambreIds, {2});
    expect(c.dateFinalisation, isNull);
  });
}
