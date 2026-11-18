import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:pdf/widgets.dart' as pw;

// Ticket S2-20 / W2-7 : le bail ne doit pas contenir de page vide avant
// « X. SIGNATURES » (un saut de page forcé laissait ~2 écrans blancs).
// Génère le vrai PDF avec des polices système (pas de réseau en test).

const _fontDir = '/usr/share/fonts/google-noto';

BailPdfData _bail() {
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
  );
}

Future<(pw.Font, pw.Font, pw.Font)> _fonts() async {
  pw.Font load(String n) =>
      pw.Font.ttf(File('$_fontDir/$n').readAsBytesSync().buffer.asByteData());
  return (
    load('NotoSans-Regular.ttf'),
    load('NotoSans-Bold.ttf'),
    load('NotoSans-Italic.ttf'),
  );
}

void main() {
  final hasFonts = File('$_fontDir/NotoSans-Regular.ttf').existsSync() &&
      File('$_fontDir/NotoSans-Bold.ttf').existsSync() &&
      File('$_fontDir/NotoSans-Italic.ttf').existsSync();

  test('bail : pas de page vide, signatures sur la dernière page', () async {
    final doc = await BailPdfBuilder(_bail()).build(testFonts: await _fonts());
    final bytes = await doc.save();
    // Aide au diagnostic visuel : BAIL_PDF_OUT=/chemin/bail.pdf
    final out = Platform.environment['BAIL_PDF_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);

    // Compte les pages et vérifie que chacune porte du contenu texte (hors
    // pied de page) via pdftotext si disponible.
    final tmp = Directory.systemTemp.createTempSync('bail_pdf_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File('${tmp.path}/b.pdf')..writeAsBytesSync(bytes);
    final r = await Process.run('pdftotext', ['-layout', f.path, '-']);
    if (r.exitCode != 0) {
      markTestSkipped('pdftotext indisponible');
      return;
    }
    final pages = (r.stdout as String).split('\f');
    if (pages.last.trim().isEmpty) pages.removeLast();
    expect(pages.length, greaterThan(1));
    for (var i = 0; i < pages.length; i++) {
      final body = pages[i]
          .split('\n')
          .where((l) => l.trim().isNotEmpty && !l.contains(RegExp(r'Page \d+ / \d+')))
          .join('\n')
          .trim();
      // Une page « vide » = quasi rien hors pied de page.
      expect(body.length, greaterThan(150),
          reason: 'page ${i + 1} quasi vide :\n$body');
    }
    final iSig = pages.indexWhere((p) => p.toUpperCase().contains('X. SIGNATURES'));
    expect(iSig, isNot(-1));
    // Bloc de signatures non coupé : titre et mention « Signature » ensemble.
    expect(pages[iSig], contains('Signature'));
    expect(pages[iSig], contains('Le bailleur'));
    // Plus de saut forcé : la dernière page de clauses a de la place, les
    // signatures la suivent au lieu de partir sur une page dédiée.
    final iDernierArticle = pages.indexWhere((p) => p.contains('Article 9.2'));
    expect(iDernierArticle, isNot(-1));
    expect(iSig, iDernierArticle,
        reason: 'signatures sur une page séparée malgré la place disponible');
  }, skip: hasFonts ? false : 'polices Noto système absentes');
}
