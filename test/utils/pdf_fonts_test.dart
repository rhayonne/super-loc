import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/finances/quittance_pdf_builder.dart';
import 'package:habitafrance/utils/pdf_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

// RGPD : les PDF n'utilisent plus `PdfGoogleFonts` (téléchargement chez
// Google). Noto Sans est embarquée ; ce test garantit que le chargement
// passe par les assets (aucun réseau en test) et que « é », « — », « € »
// sont réellement dessinés (extraction de texte via pdftotext).

Future<String?> _pdfToText(List<int> bytes) async {
  final r = await Process.run('which', ['pdftotext']);
  if (r.exitCode != 0) return null;
  final dir = Directory.systemTemp.createTempSync('pdf_fonts_test');
  try {
    final f = File('${dir.path}/t.pdf')..writeAsBytesSync(bytes);
    final out = await Process.run('pdftotext', ['-layout', f.path, '-']);
    return out.stdout as String;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loadPdfFonts : 4 variantes depuis les assets, mises en cache', () async {
    final a = await loadPdfFonts();
    final b = await loadPdfFonts();
    expect(identical(a, b), isTrue);
    expect(a.regular, isNotNull);
    expect(a.boldItalic, isNotNull);
  });

  test('accents, « — » et « € » sont dessinés avec la police embarquée',
      () async {
    final fonts = await loadPdfFonts();
    final doc = pw.Document(theme: fonts.theme)
      ..addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(children: [
          pw.Text('Résiliation — dépôt de garantie 450 € à rembourser'),
          pw.Text('Gras', style: pw.TextStyle(font: fonts.bold)),
          pw.Text('Italique', style: pw.TextStyle(font: fonts.italic)),
        ]),
      ));
    final text = await _pdfToText(await doc.save());
    if (text == null) return; // pdftotext absent : on s'arrête là
    expect(text, contains('Résiliation — dépôt de garantie 450 €'));
  });

  test('quittance : PDF réel généré sans réseau, accents extraits', () async {
    final r = RecetteModel(
      id: 7,
      ownerId: 'o',
      locataireId: 'l',
      locataireNom: 'Lucas Martin',
      immeubleNom: 'Colocation',
      chambreNom: 'Jardin',
      montant: 450,
      dateEcheance: DateTime(2026, 12, 1),
      statut: 'recu',
      sens: 'recevoir',
      createdAt: DateTime(2026, 11, 1),
    );
    final d = QuittanceData.from(
      r,
      bailleur: const QuittancePartie(nom: 'Camille Dubois'),
      locataires: const [
        QuittancePartie(nom: 'Lucas Martin', adresse: '3 rue X 14000 Caen')
      ],
      bienAdresse: '12 rue des Tilleuls, 14000 Caen',
      lieuEmission: 'Caen',
      emisLe: DateTime(2026, 12, 3),
    )!;
    final bytes = await buildQuittancePdf(d);
    expect(bytes.length, greaterThan(1000));
    final text = await _pdfToText(bytes);
    if (text == null) return;
    expect(text, contains('Camille Dubois'));
    expect(text, contains('€'));
    expect(text, matches(RegExp('[éèà]')));
  });
}
