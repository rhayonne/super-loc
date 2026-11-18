import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

/// Polices Noto Sans des PDF (RGPD).
///
/// Avant, `PdfGoogleFonts.notoSans*` (package `printing`) téléchargeait la
/// police chez Google à CHAQUE génération de PDF (adresse IP du visiteur
/// transmise à un tiers + PDF impossible hors-ligne). Les .ttf sont
/// désormais embarqués dans `assets/fonts/` (licence SIL OFL 1.1, voir
/// `assets/fonts/OFL-NotoSans.txt`) : AUCUNE requête réseau.
///
/// Noto Sans (et non la police par défaut Helvetica) parce que seule une
/// police Unicode sait dessiner « é », « — » (U+2014), « € », etc.
class PdfFonts {
  const PdfFonts({
    required this.regular,
    required this.bold,
    required this.italic,
    required this.boldItalic,
  });

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font italic;
  final pw.Font boldItalic;

  /// Thème `pdf` prêt à l'emploi pour `pw.Document(theme: …)` / `pw.Page`.
  pw.ThemeData get theme => pw.ThemeData.withFont(
    base: regular,
    bold: bold,
    italic: italic,
    boldItalic: boldItalic,
  );
}

PdfFonts? _cache;
Future<PdfFonts>? _loading;

Future<pw.Font> _load(String file) async =>
    pw.Font.ttf(await rootBundle.load('assets/fonts/$file'));

/// Charge (une seule fois) les 4 variantes de Noto Sans depuis les assets.
/// Les appels concurrents partagent la même charge ; en cas d'échec le cache
/// reste vide pour qu'un appel ultérieur réessaie.
Future<PdfFonts> loadPdfFonts() {
  final cached = _cache;
  if (cached != null) return Future.value(cached);
  return _loading ??= () async {
    try {
      final fonts = PdfFonts(
        regular: await _load('NotoSans-Regular.ttf'),
        bold: await _load('NotoSans-Bold.ttf'),
        italic: await _load('NotoSans-Italic.ttf'),
        boldItalic: await _load('NotoSans-BoldItalic.ttf'),
      );
      _cache = fonts;
      return fonts;
    } finally {
      _loading = null;
    }
  }();
}
