import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/document_locataire.dart';

const _types = [
  DocumentTypeRef(code: 'piece_identite', label: 'Pièce d\'identité', categorie: 'locataire', ordre: 10),
  DocumentTypeRef(code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 20),
  DocumentTypeRef(code: 'garant_piece', label: 'Pièce du garant', categorie: 'garant', ordre: 110),
];

DocumentLocataire _doc(int id, String type, {int? garant, bool actif = true}) =>
    DocumentLocataire(
      id: id, ownerId: 'u', typeCode: type, garantId: garant,
      nomFichier: 'f$id.png', storagePath: 'coffre/u/$id.png',
      mime: 'image/png', taille: 1, actif: actif,
    );

const _dfType = DocumentTypeRef(
  code: 'dossierfacile_pdf',
  label: 'Dossier complet DossierFacile (PDF)',
  categorie: 'locataire',
  ordre: 80,
);

void main() {
  test('DossierFacile : facultatif, ne compte pas dans le résumé N/M', () {
    final types = [..._types, _dfType];
    expect(_dfType.isDossierFacile, isTrue);
    expect(_types.first.isDossierFacile, isFalse);
    // Type absent du dossier : le total ne change pas (pas de « manque »).
    expect(DossierSummary.from(types: types, docs: const []).total, 2);
    // Document fourni : pas compté non plus dans « fournis ».
    final s = DossierSummary.from(types: types, docs: [_doc(9, 'dossierfacile_pdf')]);
    expect(s.fournis, 0);
    expect(s.vide, isTrue);
  });

  test('DossierFacile : proposé au partage comme tout document, jamais coché d\'office', () {
    final c = buildDossierChoices(
      types: [..._types, _dfType],
      docs: [_doc(1, 'rib'), _doc(9, 'dossierfacile_pdf')],
    );
    expect(c.map((e) => e.doc.id), [1, 9]);
    expect(c.last.typeLabel, 'Dossier complet DossierFacile (PDF)');
  });

  test('résumé N/M : seuls les types locataire comptent, docs actifs', () {
    final s = DossierSummary.from(types: _types, docs: [
      _doc(1, 'rib'),
      _doc(2, 'garant_piece', garant: 3),
      _doc(3, 'piece_identite', actif: false),
    ]);
    expect(s.fournis, 1);
    expect(s.total, 2);
    expect(s.label, '1/2 documents fournis');
    expect(s.vide, isFalse);
    expect(DossierSummary.from(types: _types, docs: const []).vide, isTrue);
  });

  test('choix : actifs seulement, ordre des types, libellé du type', () {
    final c = buildDossierChoices(types: _types, docs: [
      _doc(1, 'rib'),
      _doc(2, 'piece_identite'),
      _doc(3, 'rib', actif: false),
      _doc(4, 'inconnu'),
    ]);
    expect(c.map((e) => e.doc.id), [2, 1, 4]);
    expect(c.first.typeLabel, 'Pièce d\'identité');
    expect(c.last.typeLabel, 'f4.png');
  });

  test('CandidatureDocument.fromMap : actif / révoqué / document embarqué', () {
    final a = CandidatureDocument.fromMap({
      'id': 1, 'demande_id': 2, 'document_id': 3,
      'shared_at': '2026-11-17T10:00:00Z', 'revoked_at': null,
      'document': {
        'id': 3, 'owner_id': 'u', 'type_code': 'rib', 'nom_fichier': 'x.png',
        'storage_path': 'coffre/u/3.png', 'mime': 'image/png', 'taille': 1,
      },
    });
    expect(a.actif, isTrue);
    expect(a.document?.id, 3);
    final r = CandidatureDocument.fromMap({
      'id': 1, 'demande_id': 2, 'document_id': 3,
      'revoked_at': '2026-11-17T11:00:00Z',
    });
    expect(r.actif, isFalse);
    expect(r.document, isNull);
  });

  group('candidatureMessage', () {
    test('avec documents : mentionne le bien et les pièces jointes', () {
      final m = candidatureMessage(
          chambreName: 'Chambre Rue', immeubleName: 'Les Tilleuls', selectedCount: 2);
      expect(m, contains('Chambre Rue (Les Tilleuls)'));
      expect(m, contains('pièces de mon dossier jointes'));
    });

    test('sans document : aucune mention de pièces jointes', () {
      final m = candidatureMessage(
          chambreName: 'Chambre Rue', immeubleName: 'Les Tilleuls', selectedCount: 0);
      expect(m, 'Bonjour, je souhaite candidater pour Chambre Rue (Les Tilleuls). '
          "N'hésitez pas à me contacter pour la suite.");
      expect(m, isNot(contains('jointes')));
      expect(m, isNot(contains('dossier')));
    });

    test('annonce d\'immeuble (sans chambre) : nom de l\'immeuble seul', () {
      final m = candidatureMessage(immeubleName: 'Les Tilleuls', selectedCount: 1);
      expect(m, contains('pour Les Tilleuls.'));
    });
  });
}
