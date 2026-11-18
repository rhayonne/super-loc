import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/pieces_communes_seed.dart';

PieceCommuneSeed _seed(String nom) =>
    kPiecesCommunesSeed.firstWhere((s) => s.nom == nom);

void main() {
  group('pièces communes cochées par défaut (W4-10 / P-12)', () {
    test('le jeu par défaut = Séjour, Cuisine, Salle de bain, WC', () {
      expect(kPiecesCommunesParDefaut, [
        'Séjour',
        'Cuisine',
        'Salle de bain',
        'WC',
      ]);
    });

    test('chaque pièce par défaut existe dans le modèle', () {
      for (final nom in kPiecesCommunesParDefaut) {
        expect(kPiecesCommunesNoms, contains(nom));
      }
    });

    test('brouillon de création : 4 pièces cochées, quantité 1', () {
      final d = ImmeubleDraft.avecPiecesParDefaut();
      expect(d.pieces.map((p) => p.nom), kPiecesCommunesParDefaut);
      expect(d.pieces.every((p) => p.quantite == 1), isTrue);
      expect(d.inventaireAllege, isFalse);
      expect(d.inventaireGenere, isFalse);
    });

    test('brouillon nu : rien de coché (édition / autres usages)', () {
      expect(ImmeubleDraft().pieces, isEmpty);
    });

    test('deux brouillons ne partagent pas leur liste', () {
      final a = ImmeubleDraft.avecPiecesParDefaut();
      final b = ImmeubleDraft.avecPiecesParDefaut();
      a.pieces.clear();
      expect(b.pieces.length, 4);
    });
  });

  group('inventaire allégé — jeu minimal (W4-10 / P-12)', () {
    test('tout article retiré existe vraiment dans le modèle', () {
      final tous = {for (final s in kPiecesCommunesSeed) ...s.equipements};
      for (final nom in kEquipementsHorsJeuMinimal) {
        expect(tous, contains(nom), reason: '« $nom » absent du modèle');
      }
    });

    test('la cuisine allégée garde le bâti et les appareils', () {
      final min = _seed('Cuisine').equipementsMinimaux;
      expect(
        min,
        containsAll(['Sol', 'Évier', 'Four', 'Micro-ondes', 'Hotte']),
      );
      expect(min, isNot(contains('Fourchettes')));
      expect(min, isNot(contains('Wok')));
      expect(min.length, lessThan(_seed('Cuisine').equipements.length ~/ 2));
    });

    test('aucune pièce n\'est vidée par le jeu minimal', () {
      for (final s in kPiecesCommunesSeed) {
        expect(s.equipementsMinimaux, isNotEmpty, reason: s.nom);
        expect(s.equipementsPour(minimal: false), s.equipements);
        expect(s.equipementsPour(minimal: true), s.equipementsMinimaux);
      }
    });

    test('le modèle nomme les appareils comme le catalogue', () {
      // « Frigo » / « Micro-onde » ne se rattachaient à aucune référence.
      expect(_seed('Arrière cuisine').equipements, contains('Réfrigérateur'));
      expect(_seed('Cuisine').equipements, contains('Micro-ondes'));
      expect(_seed('Cuisine').equipements, contains('Plaques de cuisson'));
    });
  });

  group('récapitulatif de ce qui sera créé', () {
    final defaut = [
      for (final n in kPiecesCommunesParDefaut) (nom: n, quantite: 1),
    ];

    test('non meublé : des pièces, aucun article', () {
      final r = recapPiecesCommunes(defaut, meuble: false);
      expect(r.pieces, 4);
      expect(r.articles, 0);
    });

    test('meublé : articles = somme des listes du modèle', () {
      final attendu = kPiecesCommunesParDefaut
          .map((n) => _seed(n).equipements.length)
          .reduce((a, b) => a + b);
      final r = recapPiecesCommunes(defaut, meuble: true);
      expect(r.pieces, 4);
      expect(r.articles, attendu);
    });

    test('allégé : nettement moins d\'articles que le complet', () {
      final complet = recapPiecesCommunes(defaut, meuble: true).articles;
      final allege = recapPiecesCommunes(
        defaut,
        meuble: true,
        minimal: true,
      ).articles;
      expect(allege, lessThan(complet));
      expect(allege, lessThanOrEqualTo(complet * 0.6));
    });

    test('la quantité multiplie pièces et articles', () {
      final r = recapPiecesCommunes(
        [(nom: 'WC', quantite: 2)],
        meuble: true,
      );
      expect(r.pieces, 2);
      expect(r.articles, 2 * _seed('WC').equipements.length);
    });

    test('sélection vide → rien', () {
      final r = recapPiecesCommunes(const [], meuble: true);
      expect(r.pieces, 0);
      expect(r.articles, 0);
    });
  });
}
