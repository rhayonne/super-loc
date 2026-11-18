import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:habitafrance/utils/pdf_fonts.dart';
import 'package:habitafrance/data/models/garant.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';

import 'bail_pdf_builder.dart' show formatBailDate;
import 'bail_pdf_data.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ACTE DE CAUTIONNEMENT (ticket W2-4) — document SÉPARÉ du bail.
//
// ⚠️ MODÈLE À FAIRE VALIDER PAR UN JURISTE avant tout usage réel. Le texte
// ci-dessous est une proposition rédigée pour combler un manque constaté (le
// bail mentionnait un « cautionnement solidaire » sans montant, durée ni
// signature du garant) ; il n'a pas de valeur de conseil juridique. Points
// précis à faire valider :
//   • art. 22-1 de la loi n° 89-462 du 6 juillet 1989 : montant du loyer et
//     conditions de sa révision reproduits de la main de la caution, mention
//     exprimant la connaissance de la nature et de l'étendue de l'engagement,
//     remise d'un exemplaire du bail à la caution, durée de l'engagement ;
//   • réforme des sûretés (ordonnance n° 2021-1192 du 15 septembre 2021) :
//     art. 2297 et suivants du Code civil — formules manuscrites exactes,
//     montant « en chiffres ET en lettres », en cas de divergence ;
//   • engagement « puis jusqu'à la fin de l'éventuel renouvellement » : licéité
//     et rédaction (durée déterminée vs indéterminée, résiliation par la
//     caution, art. 22-1) ;
//   • caution d'une personne MORALE : la mention manuscrite vise la personne
//     physique ; la zone est adaptée (signature du représentant légal) ;
//   • caution SIMPLE : le texte ne peut pas imposer la solidarité ; la mention
//     et la clause suivent `GarantModel.typeCaution`.
//
// SUITE POSSIBLE (hors périmètre du ticket) : aucun workflow de signature
// numérique par le garant n'existe. Le garant signe sur papier (ou scanne) ;
// il faudrait un lien de signature, une preuve (audit) et le stockage de
// l'acte signé — non traité ici, donc le bail ne prétend jamais que l'acte
// est déjà signé.
// ─────────────────────────────────────────────────────────────────────────────

// ── Montant en lettres ───────────────────────────────────────────────────────

const _unites = [
  'zéro',
  'un',
  'deux',
  'trois',
  'quatre',
  'cinq',
  'six',
  'sept',
  'huit',
  'neuf',
  'dix',
  'onze',
  'douze',
  'treize',
  'quatorze',
  'quinze',
  'seize',
];
const _dizaines = [
  '',
  '',
  'vingt',
  'trente',
  'quarante',
  'cinquante',
  'soixante',
];

/// 0–19.
String _below20(int n) => n < 17 ? _unites[n] : 'dix-${_unites[n - 10]}';

/// 0–99. [terminal] : rien ne suit → « quatre-vingts » prend son « s ».
String _below100(int n, {required bool terminal}) {
  if (n < 20) return _below20(n);
  if (n < 70) {
    final t = n ~/ 10, u = n % 10;
    if (u == 0) return _dizaines[t];
    if (u == 1) return '${_dizaines[t]} et un';
    return '${_dizaines[t]}-${_unites[u]}';
  }
  if (n < 80) {
    // 70–79 : soixante-dix… ; 71 = « soixante et onze » (seul cas avec « et »).
    if (n == 71) return 'soixante et onze';
    return 'soixante-${_below20(n - 60)}';
  }
  // 80–99 : quatre-vingt(s)… ; pas de « et » (quatre-vingt-un, -onze).
  if (n == 80) return terminal ? 'quatre-vingts' : 'quatre-vingt';
  return 'quatre-vingt-${_below20(n - 80)}';
}

/// 0–999. [terminal] : « deux cents » prend son « s » seulement s'il ne suit
/// rien (ni autre nombre, ni « mille »).
String _below1000(int n, {required bool terminal}) {
  final h = n ~/ 100, r = n % 100;
  if (h == 0) return _below100(r, terminal: terminal);
  final cent = h == 1
      ? 'cent'
      : '${_unites[h]} cent${r == 0 && terminal ? 's' : ''}';
  return r == 0 ? cent : '$cent ${_below100(r, terminal: terminal)}';
}

/// Entier ≥ 0 en toutes lettres (jusqu'aux milliards), orthographe
/// traditionnelle avec traits d'union (« quatre-vingt-onze », « mille cinq
/// cents »). « vingt » et « cent » prennent un « s » devant « million(s) » /
/// « milliard(s) » mais pas devant « mille ».
String _entierEnLettres(int n) {
  if (n == 0) return 'zéro';
  final parts = <String>[];
  final milliards = n ~/ 1000000000;
  final millions = (n ~/ 1000000) % 1000;
  final milliers = (n ~/ 1000) % 1000;
  final reste = n % 1000;
  if (milliards > 0) {
    parts.add(
      '${_below1000(milliards, terminal: true)} '
      'milliard${milliards > 1 ? 's' : ''}',
    );
  }
  if (millions > 0) {
    parts.add(
      '${_below1000(millions, terminal: true)} '
      'million${millions > 1 ? 's' : ''}',
    );
  }
  if (milliers > 0) {
    // « mille » : jamais de « un » devant, jamais de « s ».
    parts.add(
      milliers == 1
          ? 'mille'
          : '${_below1000(milliers, terminal: false)} mille',
    );
  }
  if (reste > 0) parts.add(_below1000(reste, terminal: true));
  return parts.join(' ');
}

/// Montant en euros écrit en toutes lettres, **unité comprise** :
/// `1500` → « mille cinq cents euros », `420.5` → « quatre cent vingt euros et
/// cinquante centimes », `0` → « zéro euro », `1000000` → « un million
/// d'euros ». Calcul en centimes entiers (pas d'erreur de flottant).
/// Lève [ArgumentError] pour un montant négatif ou non fini (l'appelant ne
/// l'invoque que pour un montant connu et positif).
String montantEnLettres(num montant) {
  if (!montant.isFinite || montant < 0) {
    throw ArgumentError.value(montant, 'montant', 'montant invalide');
  }
  final cents = (montant * 100).round();
  final euros = cents ~/ 100;
  final centimes = cents % 100;

  String euroLabel() {
    // « d'euros » quand le nombre se termine par million(s)/milliard(s).
    final deElision = euros >= 1000000 && euros % 1000000 == 0;
    final unite = euros > 1 ? 'euros' : 'euro';
    return deElision ? "d'$unite" : unite;
  }

  final centimesTxt = centimes == 0
      ? null
      : '${_below100(centimes, terminal: true)} '
            'centime${centimes > 1 ? 's' : ''}';
  if (euros == 0 && centimesTxt != null) return centimesTxt;
  final eurosTxt = '${_entierEnLettres(euros)} ${euroLabel()}';
  return centimesTxt == null ? eurosTxt : '$eurosTxt et $centimesTxt';
}

/// Montant en chiffres : « 6 120,00 € » (espaces insécables, 2 décimales).
String montantEnChiffres(num montant) {
  final cents = (montant * 100).round();
  final euros = (cents ~/ 100).toString();
  final dec = (cents % 100).toString().padLeft(2, '0');
  final grouped = StringBuffer();
  for (var i = 0; i < euros.length; i++) {
    if (i > 0 && (euros.length - i) % 3 == 0) grouped.write(' ');
    grouped.write(euros[i]);
  }
  return '$grouped,$dec €';
}

// ── Engagement de la caution ─────────────────────────────────────────────────

/// Montant maximal **proposé par défaut** : (loyer + charges fixes) × durée du
/// bail en mois. `null` si le loyer est inconnu ou la durée nulle — on ne
/// devine pas un montant, le texte demande alors de le compléter.
double? montantCautionDefaut({
  required double? loyer,
  required double charges,
  required int dureeMois,
}) {
  if (loyer == null || loyer <= 0 || dureeMois <= 0) return null;
  final total = (loyer + charges) * dureeMois;
  return (total * 100).round() / 100;
}

/// Durée de l'engagement, telle que reprise au bail et dans l'acte.
String dureeEngagementLabel(int dureeMois) => '$dureeMois mois';

/// Ligne de l'article 4.5 du bail pour un garant : montant maximal (chiffres
/// + lettres) et durée. Le montant calculé par défaut est étiqueté « à valider
/// par les parties » ; sans montant, la ligne demande de le compléter.
String garantEngagementLine({
  required double? montant,
  required int dureeMois,
}) {
  final duree =
      'durée : ${dureeEngagementLabel(dureeMois)} à compter de la '
      'prise d\'effet du bail (puis jusqu\'à la fin de l\'éventuel '
      'renouvellement)';
  if (montant == null) {
    return 'Montant maximal de l\'engagement : à compléter par les parties '
        '(loyer non renseigné) — $duree.';
  }
  return 'Montant maximal de l\'engagement : ${montantEnChiffres(montant)} '
      '(en lettres : ${montantEnLettres(montant)}) — $duree. '
      'Montant proposé = (loyer + charges fixes) × durée du bail, '
      'à valider par les parties.';
}

/// Phrase d'introduction de l'article 4.5 : l'acte est séparé et signé de la
/// main du garant ; elle ne prétend pas qu'il est déjà signé.
const kCautionnementIntro =
    'Le paiement des sommes dues au titre du présent bail est garanti par le(s) '
    'cautionnement(s) suivant(s). Un acte de cautionnement séparé, signé de la '
    'main du garant, est annexé au présent bail.';

// ── Données de l'acte ────────────────────────────────────────────────────────

/// Tout ce que l'acte imprime, en types simples (testable sans réseau).
class ActeCautionData {
  final GarantModel garant;
  final String locataireNom;
  final String bailleurNom;
  final String? bailleurAdresse;
  final String adresseBien;
  final String? chambreNom;
  final double? loyer;
  final double charges;
  final int dureeMois;
  final DateTime? priseEffet;
  final String? irlReference;
  final double? montant;
  final int edlId;

  const ActeCautionData({
    required this.garant,
    required this.locataireNom,
    required this.bailleurNom,
    this.bailleurAdresse,
    required this.adresseBien,
    this.chambreNom,
    required this.loyer,
    required this.charges,
    required this.dureeMois,
    this.priseEffet,
    this.irlReference,
    required this.montant,
    required this.edlId,
  });

  /// Construit l'acte d'un garant à partir des données du bail (mêmes sources
  /// que l'article 3 / 4.5 : durée = `edl.dureeBailMois ?? d.dureeMois`).
  factory ActeCautionData.fromBail(BailPdfData d, GarantModel g) {
    String? locNom;
    for (final p in d.preneurs) {
      if (p.id.isNotEmpty && p.id == g.locataireId) locNom = p.displayName;
    }
    if (locNom == null) {
      for (final p in d.preneurDetails) {
        if (p.locataireId == g.locataireId) locNom = p.nom;
      }
    }
    locNom ??= d.preneurs.isNotEmpty
        ? d.preneurs.first.displayName
        : (d.edl.locataireNom ?? '—');
    final duree = d.edl.dureeBailMois ?? d.dureeMois;
    final loyer = d.loyerHorsCharges;
    final charges = d.chargesFixesMensuelles;
    return ActeCautionData(
      garant: g,
      locataireNom: locNom,
      bailleurNom: d.bailleur.displayName,
      bailleurAdresse: d.bailleur.adresseAffichee,
      adresseBien: d.adresseBien,
      chambreNom: d.chambre?.roomName,
      loyer: loyer,
      charges: charges,
      dureeMois: duree,
      priseEffet: d.edl.dateDebutBail ?? d.edl.dateEtatLieux,
      irlReference: d.immeuble.irlReference,
      montant: montantCautionDefaut(
        loyer: loyer,
        charges: charges,
        dureeMois: duree,
      ),
      edlId: d.edl.id,
    );
  }

  bool get isMorale => garant.typeGarant == 'morale';
  bool get isSolidaire => garant.typeCaution == 'solidaire';

  String get _montantTexte => montant == null
      ? '…………… euros'
      : '${montantEnLettres(montant!)} (${montantEnChiffres(montant!)})';

  String get _dureeTexte =>
      '${dureeEngagementLabel(dureeMois)} à compter de la '
      'prise d\'effet du bail'
      '${priseEffet != null ? ' (${formatBailDate(priseEffet!)})' : ''}'
      ', puis jusqu\'à la fin de l\'éventuel renouvellement';

  /// Majuscule initiale : la phrase du loyer vient après un point dans la mention.
  static String _capitalise(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  /// Loyer et conditions de révision tels qu'au bail (art. 22-1 : à reproduire
  /// de la main de la caution).
  String get loyerEtRevision {
    final l = loyer == null
        ? 'loyer à compléter'
        : 'loyer mensuel de ${montantEnChiffres(loyer!)} hors charges'
              '${charges > 0 ? ' + ${montantEnChiffres(charges)} de charges' : ''}';
    final rev = (irlReference != null && irlReference!.trim().isNotEmpty)
        ? 'révisable annuellement selon l\'IRL (référence : '
              '${irlReference!.trim()})'
        : 'sans clause de révision';
    return '$l, $rev';
  }

  /// Formule de la mention manuscrite proposée (personne physique).
  String get mentionManuscrite {
    final nature = isSolidaire ? 'caution solidaire' : 'caution simple';
    return 'Je me porte $nature de $locataireNom dans la limite de la somme de '
        '$_montantTexte, couvrant le paiement du principal, des intérêts et, '
        'le cas échéant, des pénalités ou intérêts de retard, pour la durée de '
        '$_dureeTexte. ${_capitalise(loyerEtRevision)}. Je reconnais avoir connaissance de la '
        'nature et de l\'étendue de l\'engagement que je contracte.';
  }

  /// Clause de solidarité (ou rappel du caractère simple).
  String get clauseSolidarite => isSolidaire
      ? 'Solidarité : le garant s\'engage solidairement avec le locataire. Il '
            'renonce aux bénéfices de discussion et de division : le bailleur '
            'peut lui réclamer le paiement sans avoir à poursuivre d\'abord le '
            'locataire.'
      : 'Cautionnement simple : le garant conserve les bénéfices de discussion '
            'et de division prévus par la loi.';

  String get rappelRemiseBail =>
      'Remise du bail : un exemplaire du contrat de location doit être remis '
      'au garant (article 22-1 de la loi du 6 juillet 1989).';

  /// Zone manuscrite : consigne selon la nature du garant.
  String get consigneManuscrite => isMorale
      ? 'Garant personne morale : la mention manuscrite de l\'article 22-1 '
            'vise les personnes physiques. Le représentant légal'
            '${(garant.representantLegal ?? '').trim().isEmpty ? '' : ' (${garant.representantLegal!.trim()})'}'
            ' date et signe en précisant sa qualité, et reprend à la main la '
            'formule ci-dessous.'
      : 'Mention à écrire de la main du garant :';
}

// ── Génération du PDF ────────────────────────────────────────────────────────

Future<pw.Document> buildActeCautionPdf(ActeCautionData a) async {
  final fonts = await loadPdfFonts();
  final font = fonts.regular;
  final fontBold = fonts.bold;
  final fontItalic = fonts.italic;
  final base = pw.TextStyle(font: font, fontSize: 9.5);
  final bold = pw.TextStyle(font: fontBold, fontSize: 9.5);
  final italic = pw.TextStyle(
    font: fontItalic,
    fontSize: 8.5,
    color: PdfColors.grey700,
  );
  final h1 = pw.TextStyle(font: fontBold, fontSize: 15);
  final h2 = pw.TextStyle(font: fontBold, fontSize: 10.5);

  final g = a.garant;

  pw.Widget title(String t) => pw.Container(
    width: double.infinity,
    margin: const pw.EdgeInsets.only(top: 12, bottom: 5),
    color: PdfColors.grey200,
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    child: pw.Text(t.toUpperCase(), style: h2),
  );
  pw.Widget row(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: 130, child: pw.Text('$label :', style: bold)),
        pw.Expanded(child: pw.Text(value, style: base)),
      ],
    ),
  );
  pw.Widget para(String t, {pw.TextStyle? style}) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Text(t, style: style ?? base),
  );
  pw.Widget checkbox() => pw.Container(
    width: 9,
    height: 9,
    decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
  );
  pw.Widget ruledLines(int n) => pw.Column(
    children: [
      for (var i = 0; i < n; i++)
        pw.Container(
          height: 20,
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey500, width: 0.5),
            ),
          ),
        ),
    ],
  );

  final garantAdresse = joinAddress(g.adresse, g.codePostal, g.ville);
  final doc = pw.Document(
    title: 'Acte de cautionnement',
    author: 'HabitaFrance',
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(30, 28, 30, 28),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Acte de cautionnement — bail n° ${a.edlId}', style: italic),
          pw.Text('Page ${ctx.pageNumber} / ${ctx.pagesCount}', style: italic),
        ],
      ),
      build: (ctx) => [
        pw.Center(child: pw.Text('ACTE DE CAUTIONNEMENT', style: h1)),
        pw.SizedBox(height: 3),
        pw.Center(
          child: pw.Text(
            'Bail d\'habitation — article 22-1 de la loi n° 89-462 du 6 juillet 1989',
            style: italic,
          ),
        ),

        title('Le garant (la caution)'),
        row('Nom', g.displayName),
        if (a.isMorale) ...[
          row('Nature', g.typeGarantLabel),
          if ((g.siret ?? '').isNotEmpty) row('SIRET', g.siret!),
          if ((g.representantLegal ?? '').isNotEmpty)
            row('Représentant légal', g.representantLegal!),
        ] else ...[
          if (g.dateNaissanceFormatted != null)
            row(
              'Né(e) le',
              '${g.dateNaissanceFormatted}'
                  '${(g.lieuNaissance ?? '').isNotEmpty ? ' à ${g.lieuNaissance}' : ''}',
            ),
          if ((g.profession ?? '').isNotEmpty) row('Profession', g.profession!),
        ],
        row(
          'Adresse',
          garantAdresse.isEmpty ? kAdresseNonRenseignee : garantAdresse,
        ),
        if ((g.email ?? '').isNotEmpty) row('Email', g.email!),
        if ((g.telephone ?? '').isNotEmpty) row('Téléphone', g.telephone!),

        title('Le bénéficiaire (le bailleur)'),
        row('Nom', a.bailleurNom),
        if (a.bailleurAdresse != null) row('Adresse', a.bailleurAdresse!),

        title('Le locataire cautionné'),
        row('Nom', a.locataireNom),

        title('Le bien loué'),
        row('Adresse', a.adresseBien.isEmpty ? '—' : a.adresseBien),
        if (a.chambreNom != null) row('Chambre', a.chambreNom!),
        row('Durée du bail', dureeEngagementLabel(a.dureeMois)),
        if (a.priseEffet != null)
          row('Prise d\'effet', formatBailDate(a.priseEffet!)),
        row('Loyer et révision', a.loyerEtRevision),

        title('Engagement de la caution'),
        para(
          'Le garant se porte caution du locataire désigné ci-dessus, au '
          'profit du bailleur, pour le paiement des loyers, charges, '
          'réparations locatives et indemnités d\'occupation dus au titre du '
          'bail du bien désigné ci-dessus.',
        ),
        row(
          'Montant maximal',
          a.montant == null
              ? 'à compléter par les parties (loyer non renseigné)'
              : '${montantEnChiffres(a.montant!)} — en lettres : '
                    '${montantEnLettres(a.montant!)}',
        ),
        row('Durée', a._dureeTexte),
        if (a.montant != null)
          para(
            'Montant proposé par défaut = (loyer + charges fixes) × durée du '
            'bail ; à valider par les parties avant signature.',
            style: italic,
          ),
        pw.SizedBox(height: 3),
        para(a.clauseSolidarite),
        para(a.rappelRemiseBail),

        // Titre + cadre + lignes d'écriture dans UN seul conteneur (non
        // sécable en MultiPage) : le cadre ne se coupe plus entre deux pages
        // (cadre quasi vide en p.1, lignes d'écriture en p.2).
        pw.Inseparable(
          child: pw.Container(
            width: double.infinity,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                title('Mention manuscrite'),
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey700, width: 0.8),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(a.consigneManuscrite, style: bold),
                      pw.SizedBox(height: 3),
                      pw.Text('« ${a.mentionManuscrite} »', style: italic),
                      pw.SizedBox(height: 6),
                      ruledLines(6),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        pw.SizedBox(height: 14),
        // Colonne = widget non sécable : le bloc de signature reste d'un seul tenant.
        pw.Container(
          width: double.infinity,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Fait à ______________________, le ____ / ____ / ________',
                style: base,
              ),
              pw.SizedBox(height: 10),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        a.isMorale
                            ? 'Signature du représentant légal'
                            : 'Signature du garant',
                        style: bold,
                      ),
                      pw.Text(
                        '(précédée de la mention manuscrite)',
                        style: italic,
                      ),
                      pw.SizedBox(height: 40),
                      pw.Container(
                        width: 190,
                        height: 1,
                        color: PdfColors.black,
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Remise d\'un exemplaire du bail', style: bold),
                      pw.SizedBox(height: 4),
                      pw.Row(
                        children: [
                          checkbox(),
                          pw.SizedBox(width: 5),
                          pw.Text(
                            'remis au garant le ____ / ____ / ________',
                            style: base,
                          ),
                        ],
                      ),
                      pw.SizedBox(height: 18),
                      pw.Text(
                        'Signature du bailleur ou de son représentant :',
                        style: base,
                      ),
                      pw.SizedBox(height: 22),
                      pw.Container(
                        width: 190,
                        height: 1,
                        color: PdfColors.black,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc;
}

/// Page d'aperçu (impression / téléchargement) de l'acte de cautionnement d'un
/// garant. Calquée sur [VetustePdfPreviewPage].
class ActeCautionPdfPreviewPage extends StatelessWidget {
  final ActeCautionData data;
  const ActeCautionPdfPreviewPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Acte de cautionnement')),
      // printing (PdfPreview) lit `flutter/material` : cf. LegacyMaterialScope.
      body: LegacyMaterialScope(
        child: PdfPreview(
          build: (_) async => (await buildActeCautionPdf(data)).save(),
          pdfFileName: 'acte_caution_${data.edlId}_${data.garant.id}.pdf',
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
        ),
      ),
    );
  }
}
