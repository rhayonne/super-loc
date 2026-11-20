import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/immeuble_delete_policy.dart';

void main() {
  group('evaluateImmeubleDelete', () {
    test('immeuble vide (ou seulement pièces/inventaire/chambres libres) : autorisé',
        () {
      final v = evaluateImmeubleDelete(const ImmeubleDeleteCounts(
        chambres: 3,
        pieces: 4,
        inventaire: 20,
        lots: 1,
      ));
      expect(v.allowed, isTrue);
      expect(v.reasons, isEmpty);
    });

    test('chaque historique bloque', () {
      const cas = {
        'edl': ImmeubleDeleteCounts(edl: 1),
        'recettes': ImmeubleDeleteCounts(recettes: 2),
        'factures': ImmeubleDeleteCounts(factures: 1),
        'demandes': ImmeubleDeleteCounts(demandes: 5),
        'decomptes': ImmeubleDeleteCounts(decomptes: 1),
        'louee': ImmeubleDeleteCounts(chambresLouees: 1, chambres: 1),
      };
      for (final e in cas.entries) {
        final v = evaluateImmeubleDelete(e.value);
        expect(v.allowed, isFalse, reason: e.key);
        expect(v.reasons, hasLength(1), reason: e.key);
      }
    });

    test('accord singulier/pluriel et message complet', () {
      final v = evaluateImmeubleDelete(const ImmeubleDeleteCounts(
        edl: 1,
        chambresLouees: 2,
        factures: 3,
      ));
      expect(v.reasons, [
        'un état des lieux ou bail y est lié',
        '2 chambres sont louées',
        '3 factures y sont rattachées',
      ]);
      expect(v.message, startsWith('Impossible de supprimer cet immeuble : '));
      expect(v.message, contains('désactiver'));
      expect(v.message, isNot(contains('1 un')));
    });
  });

  group('immeubleDeleteConfirmMessage', () {
    test('dit ce qui sera supprimé et que les lots restent', () {
      final m = immeubleDeleteConfirmMessage(
        'Villa Rose',
        const ImmeubleDeleteCounts(chambres: 1, pieces: 7, inventaire: 30, lots: 2),
      );
      expect(m, contains('« Villa Rose »'));
      expect(m, contains('1 chambre'));
      expect(m, contains('7 pièces'));
      expect(m, contains("30 articles d'inventaire"));
      expect(m, contains('2 lots de copropriété restent'));
      expect(m, contains('irréversible'));
    });

    test('immeuble sans contenu : pas de liste vide', () {
      final m = immeubleDeleteConfirmMessage('X', const ImmeubleDeleteCounts());
      expect(m, isNot(contains('Seront aussi')));
    });
  });

  group('countEdlRows (collectif interne invisible)', () {
    test('ne compte comme « visibles » que ce que la liste affiche', () {
      // Bail individuel : 3 privatifs + 1 collectif interne = 3 visibles.
      final r = countEdlRows([
        for (var i = 0; i < 3; i++)
          {'partie': 'privative', 'type_bail': 'individuel'},
        {'partie': 'commune', 'type_bail': 'individuel'},
      ]);
      expect(r.visibles, 3);
      expect(r.internes, 1);
    });

    test('le commune d\'un bail location reste visible', () {
      final r = countEdlRows([
        {'partie': 'commune', 'type_bail': 'location'},
      ]);
      expect(r.visibles, 1);
      expect(r.internes, 0);
    });

    test('le message annonce 3 et non 4', () {
      final r = countEdlRows([
        for (var i = 0; i < 3; i++)
          {'partie': 'privative', 'type_bail': 'individuel'},
        {'partie': 'commune', 'type_bail': 'individuel'},
      ]);
      final v = evaluateImmeubleDelete(
        ImmeubleDeleteCounts(edl: r.visibles, edlInternes: r.internes),
      );
      expect(v.allowed, isFalse);
      expect(v.reasons.single, startsWith('3 états des lieux'));
    });

    test('seul le collectif interne : bloque encore, sans compter', () {
      final v = evaluateImmeubleDelete(const ImmeubleDeleteCounts(edlInternes: 1));
      expect(v.allowed, isFalse);
      expect(v.reasons.single, isNot(contains('1 ')));
      expect(v.reasons.single, contains('contrat'));
    });
  });
}
