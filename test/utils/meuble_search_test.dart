import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/inventaire.dart';
import 'package:habitafrance/utils/meuble_search.dart';

const _refs = [
  MeubleReferenceModel(id: 7, nom: 'Frigidaire', categorie: 'Électroménager'),
  MeubleReferenceModel(id: 8, nom: 'Micro-ondes', categorie: 'Électroménager'),
  MeubleReferenceModel(id: 13, nom: 'Canapé', categorie: 'Mobilier'),
  MeubleReferenceModel(id: 16, nom: 'Lave-linge', categorie: 'Électroménager'),
  MeubleReferenceModel(
    id: 31,
    nom: 'Réfrigérateur',
    categorie: 'Électroménager',
  ),
  MeubleReferenceModel(
    id: 32,
    nom: 'Plaques de cuisson',
    categorie: 'Électroménager',
  ),
];

List<String> _noms(String q) =>
    filterMeubleRefs(_refs, q).map((r) => r.nom).toList();

void main() {
  group('recherche dans le catalogue des meubles (W4-10 / P-11)', () {
    test('« Réfri » trouve le réfrigérateur', () {
      expect(_noms('Réfri'), contains('Réfrigérateur'));
    });

    test('sans accent : « refri » trouve aussi le réfrigérateur', () {
      expect(_noms('refri'), contains('Réfrigérateur'));
      expect(_noms('canape'), ['Canapé']);
    });

    test('« frigo » propose Réfrigérateur (et l\'ancien « Frigidaire »)', () {
      final noms = _noms('frigo');
      expect(noms, containsAll(['Réfrigérateur', 'Frigidaire']));
      expect(noms, isNot(contains('Lave-linge')));
    });

    test('synonymes courants', () {
      expect(_noms('machine à laver'), ['Lave-linge']);
      expect(_noms('table de cuisson'), ['Plaques de cuisson']);
      expect(_noms('micro onde'), ['Micro-ondes']);
    });

    test('la catégorie est cherchée aussi', () {
      expect(_noms('electromenager').length, 5);
    });

    test('saisie vide = tout le catalogue ; limite respectée', () {
      expect(_noms('').length, _refs.length);
      expect(filterMeubleRefs(_refs, '', limit: 2).length, 2);
    });

    test('le nom qui commence par la saisie passe devant', () {
      expect(_noms('fri').first, 'Frigidaire');
    });

    test('aucune correspondance → liste vide', () {
      expect(_noms('piano'), isEmpty);
    });

    test('exactMeubleRef : accents et casse ignorés, sinon nom libre', () {
      expect(exactMeubleRef(_refs, 'refrigerateur')?.id, 31);
      expect(exactMeubleRef(_refs, '  CANAPÉ ')?.id, 13);
      expect(exactMeubleRef(_refs, 'frigo'), isNull);
      expect(exactMeubleRef(_refs, ''), isNull);
    });
  });
}
