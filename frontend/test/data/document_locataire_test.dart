import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/document_locataire.dart';

const _types = [
  DocumentTypeRef(code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 20),
  DocumentTypeRef(code: 'piece_identite', label: 'Pièce', categorie: 'locataire', ordre: 10),
  DocumentTypeRef(code: 'revenus', label: 'Revenus', categorie: 'locataire', multiple: true, ordre: 30),
  DocumentTypeRef(code: 'garant_piece', label: 'Pièce garant', categorie: 'garant', ordre: 110),
];

DocumentLocataire _doc(int id, String type, {int? garant, bool actif = true}) =>
    DocumentLocataire(
      id: id,
      ownerId: 'u1',
      typeCode: type,
      garantId: garant,
      nomFichier: 'f$id.pdf',
      storagePath: 'coffre/u1/$id.pdf',
      mime: 'application/pdf',
      taille: 10,
      actif: actif,
    );

void main() {
  group('DocumentRules', () {
    test('mime par extension', () {
      expect(DocumentRules.mimeFromFilename('a.PDF'), 'application/pdf');
      expect(DocumentRules.mimeFromFilename('a.jpeg'), 'image/jpeg');
      expect(DocumentRules.mimeFromFilename('a.png'), 'image/png');
      expect(DocumentRules.mimeFromFilename('a.exe'), isNull);
      expect(DocumentRules.mimeFromFilename('sans_extension'), isNull);
    });

    test('validation : format, vide, taille', () {
      expect(DocumentRules.validate(filename: 'a.pdf', size: 100), isNull);
      expect(DocumentRules.validate(filename: 'a.html', size: 100), contains('Format'));
      expect(DocumentRules.validate(filename: 'a.pdf', size: 0), contains('vide'));
      expect(DocumentRules.validate(filename: 'a.pdf', size: DocumentRules.maxBytes + 1),
          contains('volumineux'));
      expect(DocumentRules.validate(filename: 'a.pdf', size: DocumentRules.maxBytes), isNull);
    });

    test('signature réelle du contenu (magic bytes)', () {
      expect(DocumentRules.sniffMime([0x25, 0x50, 0x44, 0x46, 0x2D]), 'application/pdf');
      expect(DocumentRules.sniffMime([0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
      expect(DocumentRules.sniffMime([0x89, 0x50, 0x4E, 0x47, 0x0D]), 'image/png');
      expect(DocumentRules.sniffMime('<html>'.codeUnits), isNull);
      expect(DocumentRules.sniffMime(const []), isNull);
    });

    test('le chemin reste dans le dossier du propriétaire', () {
      final p = DocumentRules.pathFor('uid-1', 'image/png',
          now: DateTime.fromMicrosecondsSinceEpoch(5));
      expect(p, 'coffre/uid-1/5.png');
      expect(DocumentRules.pathFor('uid-1', 'application/pdf').endsWith('.pdf'), isTrue);
    });

    test('nom affiché sans chemin, plafonné', () {
      expect(DocumentRules.displayName(r'C:\x\y\id.png'), 'id.png');
      expect(DocumentRules.displayName('../../etc/passwd'), 'passwd');
      expect(DocumentRules.displayName(''), 'document');
      expect(DocumentRules.displayName('a' * 400).length, 255);
    });
  });

  group('buildDossierSlots', () {
    test('DossierFacile : slot « locataire » (ordre 80), jamais pour un garant', () {
      const df = DocumentTypeRef(
          code: DocumentTypeRef.dossierFacileCode,
          label: 'Dossier complet DossierFacile (PDF)',
          categorie: 'locataire',
          ordre: 80);
      final slots = buildDossierSlots(
        types: [..._types, df],
        docs: [_doc(1, 'dossierfacile_pdf')],
        garants: {7: 'Alice'},
      );
      expect(slots.map((s) => s.type.code).take(4),
          ['piece_identite', 'rib', 'revenus', 'dossierfacile_pdf']);
      expect(slots.where((s) => s.type.isDossierFacile && s.fourni).length, 1);
      expect(
          slots.where((s) => s.type.isDossierFacile && s.garantId != null), isEmpty);
      expect(df.multiple, isFalse);
    });

    test('un slot par type locataire, trié, statut Fourni / À fournir', () {
      final slots = buildDossierSlots(types: _types, docs: [_doc(1, 'rib')]);
      expect(slots.map((s) => s.type.code), ['piece_identite', 'rib', 'revenus']);
      expect(slots.map((s) => s.fourni), [false, true, false]);
      expect(slots[1].statutLabel, 'Fourni');
      expect(slots[0].statutLabel, 'À fournir');
    });

    test('documents inactifs (remplacés) ne comptent pas', () {
      final slots = buildDossierSlots(
          types: _types, docs: [_doc(1, 'rib', actif: false)]);
      expect(slots.firstWhere((s) => s.type.code == 'rib').fourni, isFalse);
    });

    test('types garant : un slot par garant, documents rattachés au bon garant', () {
      final slots = buildDossierSlots(
        types: _types,
        docs: [_doc(1, 'garant_piece', garant: 7), _doc(2, 'rib')],
        garants: {7: 'Alice', 8: 'Bob'},
      );
      final g = slots.where((s) => s.garantId != null).toList();
      expect(g.length, 2);
      expect(g.firstWhere((s) => s.garantId == 7).fourni, isTrue);
      expect(g.firstWhere((s) => s.garantId == 8).fourni, isFalse);
      // un document de garant ne remplit jamais un slot du locataire
      expect(slots.where((s) => s.garantId == null && s.type.isGarant), isEmpty);
    });

    test('sans garant, aucun slot garant', () {
      final slots = buildDossierSlots(types: _types, docs: const []);
      expect(slots.any((s) => s.garantId != null), isFalse);
    });
  });

  test('fromMap + ref privée', () {
    final d = DocumentLocataire.fromMap({
      'id': 3,
      'owner_id': 'u1',
      'type_code': 'rib',
      'garant_id': null,
      'nom_fichier': 'rib.png',
      'storage_path': 'coffre/u1/1.png',
      'mime': 'image/png',
      'taille': 12,
      'actif': true,
      'created_at': '2026-11-17T10:00:00Z',
    });
    expect(d.ref, 'doc:coffre/u1/1.png');
    expect(d.isImage, isTrue);
    expect(d.isPdf, isFalse);
    expect(d.createdAt, isNotNull);
  });

  group('préfixe « scaled_ » (compression du sélecteur)', () {
    test('cleanFileName retire le préfixe, répété, insensible à la casse', () {
      expect(DocumentRules.cleanFileName('scaled_IMG_1.jpg'), 'IMG_1.jpg');
      expect(DocumentRules.cleanFileName('Scaled_scaled_a.png'), 'a.png');
      expect(DocumentRules.cleanFileName('mon_scaled_doc.pdf'), 'mon_scaled_doc.pdf');
      // Jamais vide : un nom qui n'est que le préfixe est conservé.
      expect(DocumentRules.cleanFileName('scaled_'), 'scaled_');
      expect(DocumentRules.cleanFileName(''), '');
    });

    test('displayName (nouveaux envois) et fromMap (lignes déjà en base)', () {
      expect(DocumentRules.displayName('/tmp/x/scaled_cni.jpg'), 'cni.jpg');
      final d = DocumentLocataire.fromMap({
        'id': 1,
        'owner_id': 'u1',
        'type_code': 'rib',
        'nom_fichier': 'scaled_rib.png',
        'storage_path': 'coffre/u1/1.png',
      });
      expect(d.nomFichier, 'rib.png');
    });
  });

  test('StorageService.isCoffreRef : seuls les chemins coffre/ en privé', () {
    expect(StorageService.isCoffreRef('doc:coffre/u1/1.png'), isTrue);
    expect(StorageService.isCoffreRef('doc:etat_de_lieux/4/x.png'), isFalse);
    expect(StorageService.isCoffreRef('https://x/coffre/u1/1.png'), isFalse);
  });
}
