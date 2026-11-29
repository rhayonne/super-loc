import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:habitafrance/utils/pdf_fonts.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/bail_paiement.dart';
import 'package:habitafrance/data/models/edl_readiness.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/vetuste.dart';
import 'acte_caution_pdf_builder.dart'
    show garantEngagementLine, kCautionnementIntro, montantCautionDefaut;
import 'bail_pdf_data.dart';
import 'signature_proof.dart';

/// Formate une date en `JJ/MM/AAAA` (partagé avec l'acte de cautionnement).
String formatBailDate(DateTime dt) =>
    '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

/// « 1 an » / « 5 ans » — en français, 0 et 1 sont au singulier.
@visibleForTesting
String anLabel(int n) => '$n ${n <= 1 ? 'an' : 'ans'}';

/// Normalise les espaces d'un libellé issu de la base (espaces de tête/fin,
/// doublons) — évite « Électricité  : incluse ».
@visibleForTesting
String cleanSpaces(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Phrase de l'article 3.1 : durée + dates de prise d'effet et de fin.
/// [debut] = prise d'effet du bail (`date_debut_bail`, ou à défaut la date de
/// l'EDL d'entrée — ancien comportement) ; [fin] = `date_fin_bail` (peut être
/// absente : on n'invente pas de date).
@visibleForTesting
String bailDureeSentence({
  required int months,
  DateTime? debut,
  DateTime? fin,
}) {
  final base = 'Le présent bail est conclu pour une durée de $months mois';
  if (debut != null && fin != null) {
    return '$base, du ${formatBailDate(debut)} (prise d\'effet) '
        'au ${formatBailDate(fin)} (fin).';
  }
  if (debut != null) {
    return '$base, à compter du ${formatBailDate(debut)} (prise d\'effet).';
  }
  if (fin != null) {
    return "$base, jusqu'au ${formatBailDate(fin)} (fin).";
  }
  return '$base.';
}

/// Numérote les sous-articles d'une section : [present] indique, dans l'ordre,
/// quels articles sont imprimés ; chacun reçoit le numéro suivant sans trou
/// (`4.1`, `4.2`…), les absents reçoivent `null`. Évite qu'un article
/// conditionnel laisse un « trou » dans la numérotation (ex. 4.1 → 4.3).
@visibleForTesting
List<String?> numberArticles(int section, List<bool> present) {
  var n = 0;
  return [for (final p in present) p ? '$section.${++n}' : null];
}

/// Ligne « Fait à … , le … » : la date est celle de la DERNIÈRE signature
/// apposée (null → ligne à compléter).
@visibleForTesting
String bailFaitLine({String? city, String? date}) {
  final c = city?.trim();
  return 'Fait à ${c == null || c.isEmpty ? '___________' : c}, '
      'le ${date ?? '_______________'}';
}

/// Mention des exemplaires : sur un document signé électroniquement, on ne
/// parle plus d'« originaux » papier.
@visibleForTesting
String bailExemplairesLine({required bool anySigned}) => anySigned
    ? 'Document établi et signé sous forme électronique ; un exemplaire est '
        'mis à la disposition de chaque partie.'
    : 'En deux exemplaires originaux.';

/// Valeur imprimée pour la classe DPE (article 2) : la classe, ou
/// « Non renseigné » — jamais de ligne silencieusement absente.
@visibleForTesting
String dpeLabel(String? classe) {
  final c = classe?.trim();
  return (c == null || c.isEmpty) ? 'Non renseigné' : c;
}

/// Phrase de l'article 4.4 sur la restitution du dépôt de garantie (art. 22 de
/// la loi du 6 juillet 1989) : 1 mois si l'état des lieux de sortie est
/// conforme, 2 mois sinon — et non « 2 mois maximum » dans tous les cas.
@visibleForTesting
String depotRestitutionSentence() =>
    'Il sera restitué dans un délai maximal d\'un mois si l\'état des lieux '
    'de sortie est conforme à l\'état des lieux d\'entrée, de deux mois sinon '
    '(article 22 de la loi du 6 juillet 1989), à compter de la remise des clés, '
    'déduction faite des sommes restant dues au bailleur. Le dépôt de garantie '
    'ne porte pas intérêt au bénéfice du locataire ; en cas de restitution '
    'tardive, le dépôt restant dû est majoré d\'une somme égale à 10 % du loyer '
    'mensuel en principal pour chaque période mensuelle commencée en retard.';

/// Article 9.1 : annexes **réellement connues** à remettre au locataire à la
/// signature, puis mention de ce qui n'est pas joint (le bail ne prétend plus
/// que « sont annexés » des documents absents). [dpeClasse] null = DPE non
/// renseigné → il n'est pas listé.
@visibleForTesting
List<String> annexesParagraphs({
  required String? dpeClasse,
  required bool meuble,
  required bool hasGarants,
}) {
  final dpe = dpeClasse?.trim();
  final items = <String>[
    if (dpe != null && dpe.isNotEmpty)
      'le diagnostic de performance énergétique (DPE) — classe $dpe',
    meuble
        ? "l'état des lieux d'entrée et l'inventaire du mobilier"
        : "l'état des lieux d'entrée",
    if (hasGarants) "l'acte de cautionnement de chaque garant",
  ];
  return [
    'Annexes à remettre au locataire à la signature : ${items.join(' ; ')}.',
    "Les autres diagnostics applicables (état des risques, constat de risque "
        "d'exposition au plomb pour les logements construits avant 1949, "
        "installations d'électricité et de gaz, amiante) ainsi que la notice "
        "d'information relative aux droits et obligations des parties sont "
        "remis au locataire par le bailleur à la signature, conformément à "
        "l'article 3-3 de la loi du 6 juillet 1989 ; ils ne sont pas "
        "reproduits dans le présent document.",
  ];
}

/// Mention de l'article 8.4 quand le bailleur n'a AUCUNE grille de vétusté à
/// montrer : le bail le dit, au lieu d'annoncer un tableau absent.
const String kBailBaremeAbsentMention =
    "Aucune grille de vétusté n'est renseignée par le bailleur à la date "
    "d'édition du présent bail ; à défaut, la vétusté est appréciée au cas par "
    "cas, à l'amiable ou par le juge.";

/// Génère un document PDF de bail conforme aux contrats-types obligatoires
/// (Décret n° 2015-587 du 29 mai 2015, loi 89-462 du 6 juillet 1989).
class BailPdfBuilder {
  final BailPdfData data;

  const BailPdfBuilder(this.data);

  /// [testFonts] (regular, bold, italic) : polices injectées par les tests
  /// (facultatif — sans lui, Noto Sans embarquée via `loadPdfFonts`).
  Future<pw.Document> build({
    BailPdfScope scope = BailPdfScope.complet,
    (pw.Font, pw.Font, pw.Font)? testFonts,
  }) async {
    // Portée d'impression (miroir de l'EDL) : la section « Parties communes »
    // n'apparaît pas en portée « chambre » ; en portée « communes » on imprime
    // un extrait centré sur les parties communes.
    final showCommunes =
        scope != BailPdfScope.chambre && data.hasPartiesCommunes;
    final communesOnly = scope == BailPdfScope.communes;
    final fonts = testFonts == null ? await loadPdfFonts() : null;
    final font = testFonts?.$1 ?? fonts!.regular;
    final fontBold = testFonts?.$2 ?? fonts!.bold;
    final fontItalic = testFonts?.$3 ?? fonts!.italic;

    // Images de signature (best-effort : null si indisponible).
    final sigResults = await Future.wait([
      _fetchImageBytes(data.edl.bailProprietaireSignatureUrl),
      _fetchImageBytes(data.edl.bailLocataireSignatureUrl),
    ]);
    final bailleurSig = sigResults[0];
    final preneurSig = sigResults[1];

    final doc = pw.Document();

    final base = pw.TextStyle(font: font, fontSize: 9);
    final bold = pw.TextStyle(font: fontBold, fontSize: 9);
    final italic = pw.TextStyle(font: fontItalic, fontSize: 9, color: PdfColors.grey700);
    final h1 = pw.TextStyle(font: fontBold, fontSize: 14);
    final h2 = pw.TextStyle(font: fontBold, fontSize: 11);
    final h3 = pw.TextStyle(font: fontBold, fontSize: 9.5);

    // ── Helpers ──────────────────────────────────────────────────────────────

    // Le titre de section est groupé (conteneur non sécable) avec ses [keep]
    // premiers enfants : un titre ne reste jamais seul en bas de page.
    pw.Widget section(String title, List<pw.Widget> children, {int keep = 1}) {
      final k = keep.clamp(0, children.length);
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(height: 12),
                pw.Container(
                  width: double.infinity,
                  color: PdfColors.grey200,
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: pw.Text(title.toUpperCase(), style: h2),
                ),
                pw.SizedBox(height: 6),
                ...children.take(k),
              ],
            ),
          ),
          ...children.skip(k),
        ],
      );
    }

    // Même principe que section() : le titre d'article reste avec son premier
    // bloc de contenu.
    pw.Widget article(String num, String title, List<pw.Widget> children) =>
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              width: double.infinity,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(height: 8),
                  pw.Text('Article $num — $title', style: h3),
                  pw.SizedBox(height: 4),
                  ...children.take(1),
                ],
              ),
            ),
            ...children.skip(1),
          ],
        );

    pw.Widget row(String label, String value) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 160,
                child: pw.Text('$label :', style: bold),
              ),
              pw.Expanded(child: pw.Text(value, style: base)),
            ],
          ),
        );

    pw.Widget para(String text) =>
        pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: pw.Text(text, style: base));

    String fmt(double? v) => v != null ? '${v.toStringAsFixed(2)} €' : '—';

    // Mode de règlement de la caution (+ détails éventuels).
    String cautionText(EtatDesLieuxModel e) {
      final m = CautionMode.fromRaw(e.cautionMode);
      if (m == null) return '';
      final det = e.cautionDetails ?? const {};
      final extras = <String>[];
      String? s(String k) {
        final v = det[k];
        return (v is String && v.trim().isNotEmpty) ? v.trim() : null;
      }
      switch (m) {
        case CautionMode.cheque:
          if (s('banque') != null) extras.add('banque : ${s('banque')}');
          if (s('numero') != null) extras.add('n° ${s('numero')}');
          if (s('titulaire') != null) extras.add('titulaire : ${s('titulaire')}');
          break;
        case CautionMode.virement:
          if (s('iban') != null) extras.add('IBAN ${s('iban')}');
          break;
        case CautionMode.weroPaypal:
          if (s('reference') != null) extras.add('réf. ${s('reference')}');
          break;
        case CautionMode.especes:
          break;
      }
      return extras.isEmpty ? m.label : '${m.label} (${extras.join(', ')})';
    }

    // ── Données ───────────────────────────────────────────────────────────────

    final d = data;
    final edl = d.edl;
    final imm = d.immeuble;
    final chambre = d.chambre;

    // Date de l'EDL d'entrée (remise des clés) — distincte de la prise d'effet
    // du bail (`date_debut_bail`) ; reste utilisée pour l'empreinte et l'art. 8.
    final dateEntree = _dateStr(edl.dateEtatLieux);
    // Durée + dates du bail (art. 3.1) : dates du bail, à défaut l'EDL.
    final dureeBailMois = edl.dureeBailMois ?? d.dureeMois;
    final dureeSentence = bailDureeSentence(
      months: dureeBailMois,
      debut: edl.dateDebutBail ?? edl.dateEtatLieux,
      fin: edl.dateFinBail,
    );
    // Numérotation sans trou des articles de la section IV.
    final n4 = numberArticles(4, [true, true, true, true, d.garants.isNotEmpty]);
    final loyer = d.loyerHorsCharges;
    final charges = d.chargesFixesMensuelles;
    final depot = loyer != null ? loyer * d.depotGarantieMois : null;
    // Montant maximal proposé pour chaque cautionnement (art. 4.5).
    final montantCaution = montantCautionDefaut(
        loyer: loyer, charges: charges, dureeMois: dureeBailMois);

    // Paiement (art. 4.1 / 4.4) : coordonnées du bailleur via la RPC. Si elles
    // manquent (null / sans IBAN), les phrases valent null et le texte
    // historique reste tel quel.
    final payeur = d.preneurs.isNotEmpty ? d.preneurs.first.displayName : null;
    final bienRef = bienLabel(imm.name, chambre?.roomName);
    final virementLoyer = virementSentence(
      d.bailleurPaiement,
      reference: referenceLoyer(nom: payeur, bien: bienRef),
      titulaireRepli: d.bailleur.fullName,
    );
    // Le dépôt peut se régler par chèque/espèces/Wero : la phrase « virement
    // SEPA » ne s'imprime que si le mode choisi est le virement (ou non choisi).
    final cautionMode = CautionMode.fromRaw(edl.cautionMode);
    final virementDepot = (cautionMode == null || cautionMode == CautionMode.virement)
        ? virementSentence(
            d.bailleurPaiement,
            reference: referenceDepot(nom: payeur, bien: bienRef),
            titulaireRepli: d.bailleur.fullName,
          )
        : null;

    final prenomsList =
        d.preneurs.isNotEmpty ? d.preneurs.map((p) => p.displayName).join('\n') : '—';

    final chargesDetail = _buildChargesDetail(d);
    final meubleList = d.isMeuble ? _buildMeubleList(d) : '';

    // ── Document ──────────────────────────────────────────────────────────────

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(25, 25, 25, 25),
        footer: (ctx) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(d.titreBail, style: italic),
            pw.Text('Page ${ctx.pageNumber} / ${ctx.pagesCount}', style: italic),
          ],
        ),
        build: (ctx) => [

          // ══ EN-TÊTE ════════════════════════════════════════════════════════
          pw.Center(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text('CONTRAT DE LOCATION', style: h1),
                pw.SizedBox(height: 4),
                pw.Text(d.titreBail.toUpperCase(),
                    style: pw.TextStyle(font: fontBold, fontSize: 11, color: PdfColors.grey700)),
                pw.SizedBox(height: 4),
                pw.Text(d.texteLegal, style: italic, textAlign: pw.TextAlign.center),
              ],
            ),
          ),

          pw.SizedBox(height: 16),
          pw.Divider(),

          // ══ I — PARTIES ════════════════════════════════════════════════════
          section('I. Les parties', [
            pw.Text('LE BAILLEUR', style: h3),
            pw.SizedBox(height: 4),
            row('Nom et prénom', d.bailleur.displayName),
            // Identification obligatoire : adresse imprimée, ou mention explicite
            // « Adresse non renseignée » (jamais de ligne silencieusement absente).
            if (d.bailleur.adresseAffichee != null)
              row('Adresse', d.bailleur.adresseAffichee!),
            if (d.bailleur.email != null) row('Email', d.bailleur.email!),
            if (d.bailleur.phone != null) row('Téléphone', d.bailleur.phone!),

            pw.SizedBox(height: 8),
            pw.Text(d.isColocation ? 'LE(S) PRENEUR(S) — COLOCATAIRE(S)' : 'LE(S) PRENEUR(S) — LOCATAIRE(S)',
                style: h3),
            pw.SizedBox(height: 4),
            for (final p in d.preneurs) ...[
              row('Nom et prénom', p.displayName),
              if (p.adresseAffichee != null)
                row('Adresse actuelle', p.adresseAffichee!),
              if (p.email != null) row('Email', p.email!),
              if (p.phone != null) row('Téléphone', p.phone!),
              pw.SizedBox(height: 4),
            ],
            if (d.preneurs.isEmpty) row('Preneur(s)', prenomsList),
          ], keep: 3),

          // Sections II–IX : omises en portée « parties communes » (extrait).
          if (!communesOnly) ...[
          // ══ II — LE BIEN LOUÉ ═══════════════════════════════════════════════
          section('II. Le bien loué', [
            row('Type de bien', imm.type?.typeName ?? '—'),
            row('Adresse', d.adresseBien.isEmpty ? '—' : d.adresseBien),
            if (chambre != null) ...[
              row('Chambre', chambre.roomName),
              if (chambre.m2 != null) row('Surface privative', '${chambre.m2!.toStringAsFixed(1)} m²'),
            ] else if (imm.totalM2 != null)
              row('Surface totale', '${imm.totalM2!.toStringAsFixed(1)} m²'),
            row('Classe DPE', dpeLabel(imm.dpeClasse)),
            if (d.isColocation) ...[
              pw.SizedBox(height: 4),
              para(
                'Le présent bail porte sur la chambre désignée ci-dessus. '
                'Le locataire a accès aux parties communes de l\'immeuble '
                'dans les conditions définies par le règlement intérieur.',
              ),
            ],
            if (d.isMeuble && meubleList.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text('Liste des équipements / mobilier :', style: bold),
              pw.SizedBox(height: 2),
              para(meubleList),
            ],
          ], keep: 2),

          // ══ III — DURÉE DU BAIL ═════════════════════════════════════════════
          section('III. Durée du bail', [
            article('3.1', 'Durée et prise d\'effet', [
              para(dureeSentence),
            ]),
            article('3.2', 'Reconduction', [
              para(
                d.isMeuble
                    ? 'Le bail meublé est renouvelable par tacite reconduction.'
                    : 'Le bail nu est renouvelable par tacite reconduction.',
              ),
              if (!d.isMeuble)
                para(
                  'Conformément à l\'article 10 de la loi du 6 juillet 1989, '
                  'le bail est renouvelé par tacite reconduction pour une durée de 3 ans.',
                ),
            ]),
          ]),

          // ══ IV — CONDITIONS FINANCIÈRES ════════════════════════════════════
          section('IV. Conditions financières', [
            article(n4[0]!, 'Loyer', [
              for (final (label, value)
                  in loyerRows(loyer: loyer, charges: charges, fmt: fmt))
                row(label, value),
              pw.SizedBox(height: 4),
              para(
                'Le loyer est payable mensuellement et d\'avance, le 1er de chaque mois. '
                'Tout retard de paiement pourra donner lieu à l\'application des pénalités '
                'légales prévues par la loi.',
              ),
              if (virementLoyer != null)
                para(
                  '$virementLoyer Remplacer $kMoisPlaceholder par le mois et '
                  'l\'année de l\'échéance payée.',
                ),
            ]),
            // Toujours présent : la numérotation reste stable et le contrat dit
            // explicitement si le loyer est révisable ou non.
            article(n4[1]!, 'Révision du loyer', [
              if (imm.irlReference != null) ...[
                row('Indice de référence (IRL)', imm.irlReference!),
                para(
                  'Le loyer peut être révisé annuellement à la date anniversaire du bail, '
                  'en fonction de la variation de l\'Indice de Référence des Loyers (IRL) '
                  'publié par l\'INSEE, conformément à l\'article 17-1 de la loi du 6 juillet 1989.',
                ),
              ] else
                para(
                  'Aucune clause de révision du loyer n\'est prévue au présent contrat : '
                  'le loyer ne peut pas être révisé en cours de bail '
                  '(la révision annuelle suppose une clause expresse, '
                  'article 17-1 de la loi du 6 juillet 1989).',
                ),
            ]),
            article(n4[2]!, 'Charges', [
              if (chargesDetail.isNotEmpty)
                para(chargesDetail)
              else
                para('Aucune charge locative spécifique n\'est prévue au présent contrat.'),
            ]),
            article(n4[3]!, 'Dépôt de garantie', [
              row('Montant du dépôt de garantie', fmt(depot)),
              para(
                'Le dépôt de garantie correspond à ${d.depotGarantieMois.toStringAsFixed(0)} mois de loyer hors charges, '
                'conformément à la réglementation en vigueur. '
                '${depotRestitutionSentence()}',
              ),
              if (edl.cautionMode != null)
                row('Mode de règlement de la caution', cautionText(edl)),
              if (virementDepot != null) ...[
                para(virementDepot),
                para(echeanceDepotSentence(
                  edl.dateDebutBail != null ? formatBailDate(edl.dateDebutBail!) : null,
                )),
              ],
            ]),
            if (d.garants.isNotEmpty)
              article(n4[4]!, 'Cautionnement (garant)', [
                para(kCautionnementIntro),
                pw.SizedBox(height: 4),
                for (final g in d.garants) ...[
                  pw.SizedBox(height: 4),
                  row(
                    'Garant',
                    g.typeGarant == 'morale'
                        ? '${g.displayName} — ${g.typeGarantLabel}'
                        : g.displayName,
                  ),
                  // Colocation (plusieurs preneurs) : préciser quel locataire
                  // ce garant cautionne (via Garants.locataire_id).
                  if (d.preneurDetails.length > 1)
                    for (final p in d.preneurDetails)
                      if (p.locataireId == g.locataireId)
                        row('Se porte caution pour', p.nom ?? p.email ?? '—'),
                  row('Type de caution', g.typeCautionLabel),
                  para(garantEngagementLine(
                    montant: montantCaution,
                    dureeMois: dureeBailMois,
                  )),
                  if (g.typeGarant == 'morale') ...[
                    if (g.siret != null && g.siret!.isNotEmpty)
                      row('SIRET', g.siret!),
                    if (g.representantLegal != null &&
                        g.representantLegal!.isNotEmpty)
                      row('Représentant légal', g.representantLegal!),
                  ] else ...[
                    if (g.dateNaissanceFormatted != null)
                      row(
                        'Né(e) le',
                        '${g.dateNaissanceFormatted}'
                            '${g.lieuNaissance != null && g.lieuNaissance!.isNotEmpty ? ' à ${g.lieuNaissance}' : ''}',
                      ),
                    if (g.profession != null && g.profession!.isNotEmpty)
                      row('Profession', g.profession!),
                  ],
                  if (joinAddress(g.adresse, g.codePostal, g.ville).isNotEmpty)
                    row('Adresse', joinAddress(g.adresse, g.codePostal, g.ville)),
                  if (g.email != null && g.email!.isNotEmpty)
                    row('Email', g.email!),
                  if (g.telephone != null && g.telephone!.isNotEmpty)
                    row('Téléphone', g.telephone!),
                ],
              ]),
          ]),

          // ══ V — OBLIGATIONS DES PARTIES ════════════════════════════════════
          section('V. Obligations des parties', [
            article('5.1', 'Obligations du bailleur', [
              para(
                'Le bailleur s\'engage à :\n'
                '— Délivrer au locataire un logement décent et en bon état d\'usage et de réparation ;\n'
                '— Assurer au locataire la jouissance paisible du logement ;\n'
                '— Entretenir les locaux en état de servir à l\'usage prévu ;\n'
                '— Effectuer les réparations autres que locatives.',
              ),
            ]),
            article('5.2', 'Obligations du locataire', [
              para(
                'Le locataire s\'engage à :\n'
                '— Payer le loyer et les charges aux termes convenus ;\n'
                '— User paisiblement des locaux loués ;\n'
                '— Répondre des dégradations et pertes survenant pendant la durée du contrat ;\n'
                '— S\'assurer contre les risques locatifs (assurance habitation) ;\n'
                '— Laisser exécuter les travaux d\'amélioration décidés par le bailleur ;\n'
                '— Ne pas transformer les locaux sans accord écrit du bailleur.',
              ),
              para(
                'Justificatif d\'assurance : le locataire devra remettre au bailleur, '
                'lors de la remise des clés et à chaque renouvellement, '
                'une attestation d\'assurance en cours de validité.',
              ),
            ]),
          ]),

          // ══ VI — RÉSILIATION ════════════════════════════════════════════════
          section('VI. Résiliation du bail', [
            article('6.1', 'Congé donné par le locataire', [
              para(
                'Le locataire peut résilier le bail à tout moment, avec un '
                'préavis de ${edl.preavisMoisEffectif} mois, notifié par lettre '
                'recommandée avec avis de réception ou acte de commissaire de justice.'
                '${d.isMeuble ? '' : ' Le délai peut être réduit à un (1) mois dans les zones tendues ou pour motif légitime.'}',
              ),
            ]),
            if (edl.bailResilie)
              article('6.1.1', 'Résiliation en cours', [
                row('Congé notifié le',
                    edl.bailCongeDate != null ? _dateStr(edl.bailCongeDate!) : '—'),
                row('Fin effective du bail',
                    edl.bailFinEffective != null ? _dateStr(edl.bailFinEffective!) : '—'),
                if (edl.bailResilieMotif != null && edl.bailResilieMotif!.isNotEmpty)
                  row('Motif', edl.bailResilieMotif!),
              ]),
            article('6.2', 'Congé donné par le bailleur', [
              para(
                'Le bailleur peut donner congé au locataire à l\'expiration du bail, '
                'pour reprise personnelle, vente du logement ou motif légitime et sérieux, '
                'avec un préavis de ${d.isMeuble ? 'trois (3)' : 'six (6)'} mois '
                'avant la date d\'échéance du contrat.',
              ),
            ]),
            article('6.3', 'Clause résolutoire', [
              para(
                'Le présent bail sera résilié de plein droit, à défaut de paiement '
                'du loyer ou des charges aux échéances convenues, du dépôt de garantie, '
                "ou en cas de défaut d'assurance des risques locatifs, six (6) semaines "
                'après un commandement de payer ou de justifier d\'une assurance demeuré '
                'infructueux (article 24 de la loi du 6 juillet 1989).',
              ),
            ]),
          ]),

          if (d.isColocation) ...[
            // ══ VII — CLAUSES COLOCATION ══════════════════════════════════════
            section('VII. Dispositions spécifiques à la colocation', [
              article('7.1', 'Solidarité des colocataires', [
                para(
                  'Chaque colocataire est responsable de sa quote-part de loyer et de charges. '
                  'En cas de bail individuel, le présent contrat ne crée pas de solidarité '
                  'entre les colocataires pour le paiement du loyer.',
                ),
              ]),
              article('7.2', 'Règlement intérieur', [
                para(
                  'Les colocataires s\'engagent à respecter les règles de vie commune '
                  'et à entretenir les parties communes dans le bon ordre et la propreté.',
                ),
              ]),
              article('7.3', 'Départ d\'un colocataire', [
                para(
                  'En cas de départ d\'un colocataire, le présent bail individuel prend fin '
                  'conformément aux dispositions de l\'article 6 ci-dessus. '
                  'Le bailleur peut conclure un nouveau bail avec un remplaçant.',
                ),
              ]),
            ]),
          ],

          // ══ VIII — ÉTAT DES LIEUX & VÉTUSTÉ ═════════════════════════════════
          section('VIII. État des lieux et vétusté', [
            para(
              'Un état des lieux contradictoire sera établi, en autant d\'exemplaires qu\'il y a de parties, '
              'lors de la remise et de la restitution des clés, conformément aux articles 3-2 et 3-3 '
              'de la loi du 6 juillet 1989.',
            ),
            row("Date de l'état des lieux d'entrée", _dateStr(edl.dateEtatLieux)),
            pw.SizedBox(height: 6),
            article('8.1', 'Définition de la vétusté', [
              para(
                "La vétusté s'entend de l'état d'usure ou de dégradation résultant "
                "du temps ou de l'usage normal des matériaux, équipements et "
                "meubles du logement, indépendamment de tout défaut d'entretien "
                "du locataire (article 1er du décret n° 2016-382 du 30 mars 2016).",
              ),
            ]),
            article('8.2', 'Répartition des réparations', [
              para(
                "Les réparations rendues nécessaires par la seule vétusté, ainsi "
                "que les réparations relevant de la responsabilité du bailleur, "
                "demeurent à sa charge. À l'inverse, les dégradations, pertes ou "
                "détériorations qui surviennent pendant la durée du bail et qui "
                "sont imputables au locataire — au-delà de l'usage normal — sont à "
                "sa charge (article 7 d) et e) de la loi du 6 juillet 1989), sauf "
                "lorsqu'elles résultent de la vétusté, d'un vice de construction, "
                "d'un cas de force majeure ou de la faute du bailleur.",
              ),
            ]),
            article('8.3', "Inventaire et état d'usure des biens", [
              para(
                "Le mobilier et les équipements faisant l'objet du présent bail sont "
                "décrits dans l'inventaire et l'état des lieux d'entrée, qui "
                "mentionnent pour chaque bien son état d'usure (neuf, bon état, "
                "état d'usage, mauvais état). Cet inventaire, établi et tenu à jour "
                "par le bailleur, fait foi entre les parties pour apprécier "
                "l'évolution de l'état des biens.",
              ),
            ]),
            article('8.4', 'Décompte de fin de bail', [
              para(
                "Au départ du locataire, l'état des lieux de sortie est comparé à "
                "l'état des lieux d'entrée. Seules les dégradations imputables au "
                "locataire peuvent donner lieu à retenue sur le dépôt de garantie. "
                "Le montant éventuellement dû par le locataire est calculé en tenant "
                "compte de la vétusté : la valeur d'un bien dégradé est diminuée en "
                "fonction de son ancienneté et de sa durée de vie théorique, selon la "
                "grille de vétusté ci-dessous. Aucune somme ne peut être réclamée au "
                "titre de l'usure normale.",
              ),
              pw.SizedBox(height: 4),
              para(
                "Mode de calcul : pour chaque bien, un abattement de vétusté est "
                "appliqué à sa valeur d'achat. "
                "Abattement (%) = (ancienneté en années − franchise) × coefficient "
                "annuel, plafonné de sorte qu'il reste toujours une valeur "
                "résiduelle minimale. "
                "Valeur résiduelle = valeur d'achat × (1 − abattement). Seule cette "
                "valeur résiduelle, le cas échéant, peut être mise à la charge du "
                "locataire pour un bien dégradé au-delà de l'usage normal.",
              ),
              if (d.baremeVetuste.isNotEmpty) ...[
                pw.SizedBox(height: 6),
                pw.Text('Grille de vétusté appliquée :', style: bold),
                pw.SizedBox(height: 3),
                _baremeTable(d.baremeVetuste, fontBold, font),
                pw.SizedBox(height: 3),
                pw.Text(
                  "Barème indicatif établi par le bailleur ; il ne fait pas "
                  "obstacle à l'appréciation amiable ou judiciaire de chaque "
                  "situation.",
                  style: pw.TextStyle(font: font, fontSize: 7.5, color: PdfColors.grey700),
                ),
              ] else ...[
                // Rien à montrer (bailleur sans barème) : le dire, plutôt que
                // d'annoncer une grille « ci-dessous » qui n'existe pas.
                pw.SizedBox(height: 6),
                pw.Text(kBailBaremeAbsentMention,
                    style: pw.TextStyle(
                        font: font, fontSize: 8, color: PdfColors.grey700)),
              ],
            ]),
          ]),

          // ══ IX — DIAGNOSTICS, ANNEXES & CLAUSES DIVERSES ═══════════════════
          section('IX. Diagnostics, annexes et clauses diverses', [
            article('9.1', 'Dossier de diagnostics techniques (annexes)', [
              for (final t in annexesParagraphs(
                dpeClasse: imm.dpeClasse,
                meuble: d.isMeuble,
                hasGarants: d.garants.isNotEmpty,
              ))
                para(t),
            ]),
            article('9.2', 'Modifications et litiges', [
              para(
                'Toute modification au présent contrat devra faire l\'objet d\'un avenant '
                'écrit signé par les deux parties. '
                'En cas de litige, les parties s\'engagent à tenter une résolution amiable '
                '(le cas échéant devant la commission départementale de conciliation) '
                'avant tout recours judiciaire.',
              ),
            ]),
          ]),
          ], // fin du bloc « sections II–IX »

          // ══ PARTIES COMMUNES (miroir de l'EDL collectif) ════════════════════
          if (showCommunes)
            section('Parties communes (annexe collective)', [
              para(
                "Le présent bail individuel donne au preneur l'accès et la "
                "jouissance des parties communes de l'immeuble listées ci-dessous, "
                "dans les conditions définies par le règlement intérieur. Leur état "
                "est constaté dans l'état des lieux collectif (partie commune), "
                "annexé au présent contrat.",
              ),
              pw.SizedBox(height: 4),
              pw.Text('Pièces et espaces communs :', style: bold),
              pw.SizedBox(height: 2),
              para(d.piecesCommunes
                  .map((p) => p.nom)
                  .where((n) => n.trim().isNotEmpty)
                  .join(' · ')),
              pw.SizedBox(height: 4),
              para(
                "L'entretien courant des parties communes est assuré conformément "
                "au règlement intérieur ; les réparations dues à la vétusté restent "
                "à la charge du bailleur.",
              ),
            ]),

          // ══ X — SIGNATURES ═════════════════════════════════════════════════
          // Pas de saut de page forcé (un `NewPage` laissait une grande zone
          // blanche avant les signatures) : le titre, les blocs de signature et
          // la ligne « Fait à » forment un seul conteneur non sécable (`keep`),
          // donc le MultiPage ne les coupe jamais — ils passent à la page
          // suivante seulement s'ils ne tiennent pas dans l'espace restant.
          section('X. Signatures', [
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _signatureBlock(
                  role: 'Le bailleur',
                  name: d.bailleur.displayName,
                  sigBytes: bailleurSig,
                  signedAt: d.edl.bailProprietaireSignedAtFormatted,
                  bold: bold,
                  base: base,
                ),
                _signatureBlock(
                  role: d.isColocation
                      ? 'Le(s) colocataire(s)'
                      : 'Le(s) locataire(s)',
                  name: d.preneurs.isNotEmpty ? d.preneurs.first.displayName : '',
                  sigBytes: preneurSig,
                  signedAt: d.edl.bailLocataireSignedAtFormatted,
                  bold: bold,
                  base: base,
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Text(
                bailFaitLine(
                    city: imm.city, date: d.edl.bailSignedAtFormatted),
                style: base),
            pw.SizedBox(height: 4),
            pw.Text(
                bailExemplairesLine(
                    anySigned: d.edl.bailProprietaireSignedAt != null ||
                        d.edl.bailLocataireSignedAt != null),
                style: italic),
            // Cachet de preuve de signature électronique (faisceau d'indices).
            buildSignatureProofBlock(
              base: base,
              bold: bold,
              signers: [
                ProofSigner(
                  role: 'Le bailleur',
                  name: d.bailleur.displayName,
                  email: d.bailleur.email,
                  signedAt: d.edl.bailProprietaireSignedAtFormatted,
                ),
                ProofSigner(
                  role: d.isColocation ? 'Le colocataire' : 'Le locataire',
                  name: d.preneurs.isNotEmpty
                      ? d.preneurs.first.displayName
                      : null,
                  email: d.preneurs.isNotEmpty ? d.preneurs.first.email : null,
                  signedAt: d.edl.bailLocataireSignedAtFormatted,
                ),
              ],
              fingerprint: integrityFingerprint([
                'BAIL',
                d.edl.id,
                d.bailleur.displayName,
                d.bailleur.email,
                for (final p in d.preneurs) '${p.displayName}/${p.email}',
                d.adresseBien,
                loyer,
                charges,
                depot,
                dateEntree,
                d.edl.bailProprietaireSignatureUrl,
                d.edl.bailLocataireSignatureUrl,
                d.edl.bailProprietaireSignedAtFormatted,
                d.edl.bailLocataireSignedAtFormatted,
              ]),
            ),
          ], keep: 6),

        ],
      ),
    );

    return doc;
  }

  // ── Helpers signature ───────────────────────────────────────────────────────

  /// Télécharge les bytes d'une image de signature (privée `doc:` ou URL
  /// publique). Retourne null si indisponible.
  Future<Uint8List?> _fetchImageBytes(String? ref) async {
    if (ref == null) return null;
    try {
      return await StorageService.downloadBytes(ref);
    } catch (_) {
      return null;
    }
  }

  /// Bloc de signature : rôle + nom + image de signature (ou ligne vierge).
  pw.Widget _signatureBlock({
    required String role,
    required String name,
    required Uint8List? sigBytes,
    required pw.TextStyle bold,
    required pw.TextStyle base,
    String? signedAt,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(role, style: bold),
        pw.SizedBox(height: 4),
        if (name.isNotEmpty) pw.Text(name, style: base),
        pw.SizedBox(height: 8),
        pw.Text(
          signedAt != null ? 'Signature (le $signedAt) :' : 'Signature :',
          style: base,
        ),
        pw.SizedBox(height: 4),
        if (sigBytes != null)
          pw.Container(
            width: 150,
            height: 48,
            alignment: pw.Alignment.centerLeft,
            child: pw.Image(
              pw.MemoryImage(sigBytes),
              fit: pw.BoxFit.contain,
              height: 48,
            ),
          )
        else
          pw.SizedBox(height: 24),
        pw.Container(width: 150, height: 1, color: PdfColors.black),
      ],
    );
  }

  // ── Helpers texte ──────────────────────────────────────────────────────────

  String _buildChargesDetail(BailPdfData d) {
    final parts = <String>[];

    final chargesRef = d.useChambreCharges
        ? [
            ...d.chambreChargesIncluses.map((c) =>
                '${cleanSpaces(c.chargeRef?.nom ?? "Charge")} : incluse dans le loyer'),
            ...d.chambreChargesFixes.map((c) =>
                '${cleanSpaces(c.chargeRef?.nom ?? "Charge")} : ${c.montant?.toStringAsFixed(2) ?? "—"} €/mois'),
          ]
        : [
            ...d.chargesIncluses.map((c) =>
                '${cleanSpaces(c.chargeRef?.nom ?? "Charge")} : incluse dans le loyer'),
            ...d.chargesFixesImmeuble.map((c) =>
                '${cleanSpaces(c.chargeRef?.nom ?? "Charge")} : ${c.montant?.toStringAsFixed(2) ?? "—"} €/mois'),
          ];

    if (chargesRef.isEmpty) return '';
    for (final item in chargesRef) {
      parts.add('— $item');
    }
    return 'Les charges locatives comprennent :\n${parts.join('\n')}';
  }

  String _buildMeubleList(BailPdfData d) {
    // On liste les équipements de la chambre si bail individuel
    // Le détail exhaustif est dans l'état des lieux — ici on donne un résumé.
    if (d.chambre?.selectedOptionIds.isNotEmpty == true) {
      return '(Voir inventaire joint à l\'état des lieux d\'entrée)';
    }
    return '(Voir inventaire joint à l\'état des lieux d\'entrée)';
  }

  static String _dateStr(DateTime dt) => formatBailDate(dt);

  /// Tableau de la grille de vétusté (article 8.4) : une ligne par catégorie.
  pw.Widget _baremeTable(
    List<VetusteBaremeModel> bareme,
    pw.Font fontBold,
    pw.Font font,
  ) {
    final headStyle = pw.TextStyle(font: fontBold, fontSize: 7.5);
    final cellStyle = pw.TextStyle(font: font, fontSize: 7.5);
    String pct(double v) => '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)} %';

    pw.Widget cell(String t, {pw.TextStyle? style, pw.Alignment? align}) => pw.Container(
          alignment: align ?? pw.Alignment.centerLeft,
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: pw.Text(t, style: style ?? cellStyle),
        );

    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          cell('Catégorie', style: headStyle),
          cell('Durée de vie', style: headStyle, align: pw.Alignment.center),
          cell('Franchise', style: headStyle, align: pw.Alignment.center),
          cell('Abattement / an', style: headStyle, align: pw.Alignment.center),
          cell('Valeur résiduelle min.', style: headStyle, align: pw.Alignment.center),
        ],
      ),
      for (final b in bareme)
        pw.TableRow(children: [
          cell(b.categorie),
          cell(anLabel(b.dureeVieAnnees), align: pw.Alignment.center),
          cell(anLabel(b.franchiseAnnees), align: pw.Alignment.center),
          cell(pct(b.coefficientAnnuel), align: pw.Alignment.center),
          cell(pct(b.residuelMinPct), align: pw.Alignment.center),
        ]),
    ];

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.2),
        1: pw.FlexColumnWidth(1.3),
        2: pw.FlexColumnWidth(1.3),
        3: pw.FlexColumnWidth(1.5),
        4: pw.FlexColumnWidth(1.8),
      },
      children: rows,
    );
  }
}
