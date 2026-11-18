import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/vetuste.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/vetuste.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:pdf/widgets.dart' as pw;

// Ticket W3-10 (finding B3-22) : le locataire qui ouvre son bail lisait le
// barème de vétusté du bailleur ET déclenchait le semis des lignes par défaut
// → erreur RLS. Le semis n'appartient qu'au propriétaire du barème ; et un
// bail sans grille le dit en français au lieu d'annoncer un tableau absent.
// Aucun réseau, aucun Supabase (la RLS est couverte par
// supabase/tests/vetuste_bareme_rls.sql).

const _fontDir = '/usr/share/fonts/google-noto';

BailPdfData _bail(List<VetusteBaremeModel> bareme) {
  final edl = EtatDesLieuxModel(
    id: 42,
    proprietaireId: 'uid-prop',
    immeubleId: 10,
    typeBail: 'location',
    typeEdl: 'entree',
    dateEtatLieux: DateTime(2026, 9, 1),
    situation: SituationEdl.finalise,
    createdAt: DateTime(2026, 8, 1),
    locataireId: 'uid-lucas',
    dureeBailMois: 12,
    dateDebutBail: DateTime(2026, 9, 1),
  );
  return BailPdfData(
    edl: edl,
    immeuble: ImmeublesModel(
      id: 10,
      name: 'Résidence Test',
      address: '1 rue A 14000 Caen',
      codePostal: '14000',
      city: 'Caen',
      prixLoyer: 450,
    ),
    chambre: null,
    bailleur: const BailUserInfo(id: 'uid-prop', fullName: 'Camille Dubois'),
    preneurs: const [BailUserInfo(id: 'uid-lucas', fullName: 'Lucas Petit')],
    preneurDetails: const [],
    immeubleCharges: const [],
    chambreCharges: const [],
    garants: const [],
    bailType: BailType.locationNonMeuble,
    baremeVetuste: bareme,
  );
}

(pw.Font, pw.Font, pw.Font) _fonts() {
  pw.Font load(String n) =>
      pw.Font.ttf(File('$_fontDir/$n').readAsBytesSync().buffer.asByteData());
  return (
    load('NotoSans-Regular.ttf'),
    load('NotoSans-Bold.ttf'),
    load('NotoSans-Italic.ttf'),
  );
}

/// Texte du PDF, espaces normalisés ; null si `pdftotext` est indisponible.
Future<String?> _pdfText(BailPdfData data) async {
  final doc = await BailPdfBuilder(data).build(testFonts: _fonts());
  final tmp = Directory.systemTemp.createTempSync('bail_bareme_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  final f = File('${tmp.path}/b.pdf')..writeAsBytesSync(await doc.save());
  final r = await Process.run('pdftotext', [f.path, '-']);
  if (r.exitCode != 0) return null;
  return (r.stdout as String).replaceAll(RegExp(r'\s+'), ' ');
}

void main() {
  group('shouldSeedBareme — le semis est réservé au propriétaire du barème', () {
    test('propriétaire qui lit SON barème → semis', () {
      expect(
        VetusteDatasource.shouldSeedBareme(
            ownerId: 'uid-prop', currentUserId: 'uid-prop'),
        isTrue,
      );
    });

    test('locataire qui lit le barème de son bailleur → jamais de semis', () {
      expect(
        VetusteDatasource.shouldSeedBareme(
            ownerId: 'uid-prop', currentUserId: 'uid-lucas'),
        isFalse,
      );
    });

    test('visiteur non connecté → jamais de semis', () {
      expect(
        VetusteDatasource.shouldSeedBareme(
            ownerId: 'uid-prop', currentUserId: null),
        isFalse,
      );
    });

    test('identifiant de bailleur vide → jamais de semis', () {
      expect(
        VetusteDatasource.shouldSeedBareme(ownerId: '', currentUserId: ''),
        isFalse,
      );
    });
  });

  group('bail, article 8.4', () {
    final hasFonts = File('$_fontDir/NotoSans-Regular.ttf').existsSync() &&
        File('$_fontDir/NotoSans-Bold.ttf').existsSync() &&
        File('$_fontDir/NotoSans-Italic.ttf').existsSync();
    final skip = hasFonts ? false : 'polices Noto système absentes';

    test('sans barème : mention française, pas de tableau', () async {
      final txt = await _pdfText(_bail(const []));
      if (txt == null) {
        markTestSkipped('pdftotext indisponible');
        return;
      }
      expect(txt, contains("Aucune grille de vétusté n'est renseignée"));
      expect(txt, isNot(contains('Grille de vétusté appliquée')));
    }, skip: skip);

    test('avec barème : la grille est imprimée, sans la mention', () async {
      final txt = await _pdfText(_bail([
        VetusteBaremeModel.fromMap(const {
          'id': 1,
          'owner_id': 'uid-prop',
          'categorie': 'Mobilier',
          'duree_vie_annees': 10,
          'franchise_annees': 1,
          'coefficient_annuel': 8,
          'residuel_min_pct': 15,
        }),
      ]));
      if (txt == null) {
        markTestSkipped('pdftotext indisponible');
        return;
      }
      expect(txt, contains('Grille de vétusté appliquée'));
      expect(txt, contains('Mobilier'));
      expect(txt, isNot(contains("Aucune grille de vétusté n'est renseignée")));
    }, skip: skip);

    test('la mention est une phrase française complète', () {
      expect(kBailBaremeAbsentMention, endsWith('.'));
      expect(kBailBaremeAbsentMention, contains('bailleur'));
    });
  });
}
