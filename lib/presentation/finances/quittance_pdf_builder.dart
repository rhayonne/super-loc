import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:habitafrance/utils/pdf_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:habitafrance/data/datasources/chambre_charges.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/edl_details.dart';
import 'package:habitafrance/data/datasources/immeuble_charges.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/users/proprietaires/acte_caution_pdf_builder.dart'
    show montantEnChiffres;
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart'
    show BailPdfData, PartyAddress, joinAddress;
import 'package:habitafrance/presentation/widgets/bail_adresse_banner.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/utils/user_message.dart';

// ─────────────────────────────────────────────────────────────────────────────
// QUITTANCE DE LOYER / REÇU DE DÉPÔT / REÇU DE PAIEMENT PARTIEL (ticket W4-3)
//
// Le document n'est PAS persisté : il est généré à la demande à partir de la
// ligne `Recettes` (comme le bail). Les formules sont des modèles usuels à faire
// valider par le bailleur (voir `quittance_model.dart`).
// ─────────────────────────────────────────────────────────────────────────────

/// Charge les parties, le bien et les montants du bien pour [r].
///
/// Best-effort sur tout ce qui n'est pas la ligne elle-même : une adresse
/// illisible (RLS) devient « Adresse non renseignée », une ventilation
/// introuvable devient « Loyer et charges » — le document reste générable.
/// `null` si la ligne n'ouvre droit à aucun document ([quittanceKindOf]).
Future<QuittanceData?> loadQuittanceData(
  RecetteModel r, {
  DateTime? now,
}) async {
  if (quittanceKindOf(r) == null) return null;
  final db = Supabase.instance.client;

  // ── Noms ────────────────────────────────────────────────────────────────
  Future<String?> nomDe(String id) async {
    try {
      final row = await db
          .from('Users_Client')
          .select('full_name')
          .eq('id', id)
          .maybeSingle();
      final n = (row?['full_name'] as String?)?.trim();
      return (n == null || n.isEmpty) ? null : n;
    } catch (_) {
      return null;
    }
  }

  final bailleurNom = await nomDe(r.ownerId);

  // Locataire(s) : `locataire_id` de la ligne ; sinon (bail location, ligne
  // sans locataire) les preneurs de l'EDL.
  final locIds = <String>[];
  final locNoms = <String?>[];
  final locAdrFallback = <String?>[];
  if (r.locataireId != null) {
    locIds.add(r.locataireId!);
    locNoms.add(r.locataireNom ?? await nomDe(r.locataireId!));
    locAdrFallback.add(null);
  } else if (r.edlId != null) {
    try {
      for (final p in await EdlDetailsDatasource.listPreneurs(r.edlId!)) {
        locIds.add(p.locataireId ?? '');
        locNoms.add(p.nom);
        locAdrFallback.add(p.adresse);
      }
    } catch (_) {
      // best-effort : sans preneurs lisibles, le document garde le nom du
      // locataire de la ligne (aucune donnée inventée).
    }
  }

  // ── Adresses (RPC du bail, sinon lecture directe) ───────────────────────
  var adresses = <String, PartyAddress>{};
  final ids = [r.ownerId, ...locIds.where((i) => i.isNotEmpty)];
  if (r.edlId != null) {
    adresses = await BailPdfData.loadPartyAddresses(db, r.edlId!, ids);
  } else {
    try {
      final rows = await db
          .from('Users_Client')
          .select('id, adresse, code_postal, ville')
          .inFilter('id', ids);
      adresses = {
        for (final row in rows) row['id'] as String: PartyAddress.fromRow(row),
      };
    } catch (_) {
      // best-effort : une adresse illisible reste vide sur le document
      // (jamais une adresse devinée) plutôt que de bloquer la quittance.
    }
  }
  String? adresseDe(String? id, {String? fallback}) {
    final a = id == null ? null : adresses[id];
    final j = joinAddress(a?.adresse, a?.codePostal, a?.ville);
    if (j.isNotEmpty) return j;
    final f = fallback?.trim() ?? '';
    return f.isEmpty ? null : f;
  }

  final locataires = <QuittancePartie>[
    for (var i = 0; i < locIds.length; i++)
      if ((locNoms[i] ?? '').trim().isNotEmpty)
        QuittancePartie(
          nom: locNoms[i]!.trim(),
          adresse: adresseDe(
            locIds[i].isEmpty ? null : locIds[i],
            fallback: locAdrFallback[i],
          ),
        ),
  ];

  // ── Bien, ville d'émission, montants du bien ────────────────────────────
  String? bienAdresse;
  String? immeubleVille;
  double? loyerHc;
  double? charges;
  try {
    if (r.immeubleId != null) {
      final imm = await ImmeublesDatasource.byId(r.immeubleId!);
      if (imm != null) {
        final j = joinAddress(imm.address, imm.codePostal, imm.city);
        bienAdresse = j.isEmpty ? null : j;
        immeubleVille = imm.city;
        loyerHc = imm.prixLoyer;
      }
    }
    if (r.chambreId != null) {
      final ch = await ChambresDatasource.byId(r.chambreId!);
      if (ch?.prixLoyer != null) loyerHc = ch!.prixLoyer;
    }
    if (r.nature == RecetteNature.loyer) {
      // Même règle que le bail : charges de la chambre si elles existent,
      // sinon celles de l'immeuble ; seules les charges « fixe » sont chiffrées.
      if (r.chambreId != null) {
        final cc = await ChambreChargesDatasource.listByChambre(r.chambreId!);
        if (cc.isNotEmpty) {
          charges = cc
              .where((c) => c.type == 'fixe')
              .fold<double>(0, (s, c) => s + (c.montant ?? 0));
        }
      }
      if (charges == null && r.immeubleId != null) {
        final ic = await ImmeubleChargesDatasource.listByImmeuble(
          r.immeubleId!,
        );
        charges = ic
            .where((c) => c.type == 'fixe')
            .fold<double>(0, (s, c) => s + (c.montant ?? 0));
      }
    }
  } catch (_) {
    // Ventilation indisponible → « Loyer et charges » (aucune invention).
    loyerHc = null;
    charges = null;
  }

  final bailleurAddr = adresses[r.ownerId];
  return QuittanceData.from(
    r,
    bailleur: QuittancePartie(
      nom: bailleurNom ?? 'Le bailleur',
      adresse: adresseDe(r.ownerId),
    ),
    locataires: locataires,
    bienAdresse: bienAdresse,
    lieuEmission: (bailleurAddr?.ville?.trim().isNotEmpty ?? false)
        ? bailleurAddr!.ville!.trim()
        : immeubleVille,
    loyerHc: loyerHc,
    charges: charges,
    emisLe: now ?? DateTime.now(),
  );
}

/// Génère le PDF (polices Noto : sans elles « é », « — » ne s'impriment pas).
///
/// [signatureBailleur] : image de la signature enregistrée du bailleur (cadre
/// « Signature du bailleur ») ; `null` → cadre vide à signer à la main.
Future<Uint8List> buildQuittancePdf(
  QuittanceData d, {
  Uint8List? signatureBailleur,
}) async {
  final fonts = await loadPdfFonts();
  final font = fonts.regular;
  final fontBold = fonts.bold;
  final base = pw.TextStyle(font: font, fontSize: 10);
  final bold = pw.TextStyle(font: fontBold, fontSize: 10);
  final small = pw.TextStyle(font: font, fontSize: 8, color: PdfColors.grey700);
  final h1 = pw.TextStyle(font: fontBold, fontSize: 18);
  final h2 = pw.TextStyle(font: fontBold, fontSize: 10.5);
  final primary = PdfColor.fromHex('006685');
  final border = pw.Border.all(color: PdfColor.fromHex('D1D5DB'), width: 0.6);

  pw.Widget box(String titre, List<pw.Widget> children) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(border: border),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(titre.toUpperCase(), style: small),
          pw.SizedBox(height: 3),
          ...children,
        ],
      ),
    ),
  );

  pw.Widget partie(QuittancePartie p) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(p.nom, style: bold),
        pw.Text(p.adresseAffichee, style: base),
      ],
    ),
  );

  pw.Widget ligneMontant(String label, double montant, {bool strong = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label, style: strong ? bold : base),
            pw.Text(montantEnChiffres(montant), style: strong ? bold : base),
          ],
        ),
      );

  final doc = pw.Document(
    title: d.titre,
    author: 'HabitaFrance',
    subject: 'Réf. ${d.recetteId}',
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (_) => pw.Text(kQuittanceGratuite, style: small),
      build: (_) => [
        pw.Text(d.titre, style: h1.copyWith(color: primary)),
        pw.SizedBox(height: 2),
        pw.Text(
          (d.kind == QuittanceKind.recuDepot || d.nature == RecetteNature.depot)
              ? 'Dépôt de garantie — échéance du ${quittanceDate(d.dateEcheance)}'
              : 'Période : ${d.periodeLabel}',
          style: base,
        ),
        pw.SizedBox(height: 14),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            box('Bailleur', [partie(d.bailleur)]),
            pw.SizedBox(width: 10),
            box('Locataire${d.locataires.length > 1 ? 's' : ''}', [
              for (final l in d.locataires) partie(l),
            ]),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: border),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('LOGEMENT', style: small),
              pw.SizedBox(height: 3),
              pw.Text(d.bienLabel.isEmpty ? '—' : d.bienLabel, style: bold),
              if (d.bienAdresse != null) pw.Text(d.bienAdresse!, style: base),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Text(d.corps, style: base, textAlign: pw.TextAlign.justify),
        pw.SizedBox(height: 14),
        pw.Text('Détail', style: h2),
        pw.SizedBox(height: 4),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: pw.BoxDecoration(border: border),
          child: pw.Column(
            children: [
              if (d.kind == QuittanceKind.recuDepot)
                ligneMontant('Dépôt de garantie', d.montant)
              else if (d.kind == QuittanceKind.recuPartiel) ...[
                ligneMontant(
                  d.nature == RecetteNature.depot
                      ? 'Dépôt de garantie (montant total)'
                      : 'Terme de ${d.moisLabel} (montant total)',
                  d.montant,
                ),
                ligneMontant('Somme reçue', d.montantRecu),
                ligneMontant('Solde restant dû', d.solde, strong: true),
              ] else
                for (final l in d.ventilation.lignes)
                  ligneMontant(
                    l.label,
                    l.montant,
                    strong: l.label == 'Total' || !d.ventilation.detaillee,
                  ),
            ],
          ),
        ),
        if (d.kind == QuittanceKind.quittance &&
            d.ventilation.note != null) ...[
          pw.SizedBox(height: 3),
          pw.Text(d.ventilation.note!, style: small),
        ],
        pw.SizedBox(height: 8),
        pw.Text(d.paiementLabel, style: base),
        pw.SizedBox(height: 10),
        for (final m in d.mentions)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Text(m, style: base),
          ),
        pw.SizedBox(height: 22),
        pw.Text(d.lieuDateLabel, style: base),
        pw.SizedBox(height: 8),
        pw.Container(
          width: 230,
          height: 70,
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(border: border),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Signature du bailleur', style: small),
              if (signatureBailleur != null)
                pw.Expanded(
                  child: pw.Center(
                    child: pw.Image(
                      pw.MemoryImage(signatureBailleur),
                      fit: pw.BoxFit.contain,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}

/// Signature enregistrée du bailleur, **seulement** quand c'est lui qui ouvre
/// le document (la signature principale est celle de la session courante).
/// Best-effort : toute erreur → `null` (cadre vide, document toujours valide).
Future<Uint8List?> loadBailleurSignature(RecetteModel r) async {
  try {
    if (AuthService.currentUser?.id != r.ownerId) return null;
    final ref = await SignaturesDatasource.getPrincipalRef();
    if (ref == null || ref.isEmpty) return null;
    return await StorageService.downloadBytes(ref);
  } catch (_) {
    return null;
  }
}

/// Aperçu + impression / téléchargement. Charge les données, puis délègue à
/// `PdfPreview` (package `printing`, qui lit `flutter/material` → scope legacy).
class QuittancePdfPreviewPage extends StatefulWidget {
  final RecetteModel recette;
  const QuittancePdfPreviewPage({super.key, required this.recette});

  @override
  State<QuittancePdfPreviewPage> createState() =>
      _QuittancePdfPreviewPageState();
}

class _QuittancePdfPreviewPageState extends State<QuittancePdfPreviewPage> {
  late final Future<QuittanceData?> _future;
  late final Future<Uint8List?> _signature;

  @override
  void initState() {
    super.initState();
    _future = loadQuittanceData(widget.recette);
    _signature = loadBailleurSignature(widget.recette);
  }

  @override
  Widget build(BuildContext context) {
    final kind = quittanceKindOf(widget.recette);
    return Scaffold(
      appBar: AppBar(
        title: Text(kind == null ? 'Document' : quittanceTitre(kind)),
      ),
      body: FutureBuilder<QuittanceData?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snap.data;
          if (snap.hasError || data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  snap.hasError
                      ? 'Impossible de préparer le document. ${userMessage(snap.error!)}'
                      : 'Aucun document à établir pour cette ligne.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          // Le locataire ne peut pas corriger l'adresse du bailleur : on ne le
          // bloque pas, mais on l'avertit (bandeau d'aperçu, jamais imprimé).
          final bandeau = quittanceAfficheBandeauAdresseBailleur(
            data,
            viewerId: AuthService.currentUser?.id,
            ownerId: widget.recette.ownerId,
          );
          final preview = LegacyMaterialScope(
            child: PdfPreview(
              build: (_) async =>
                  buildQuittancePdf(data, signatureBailleur: await _signature),
              pdfFileName: data.fileName,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
          );
          if (!bandeau) return preview;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BailAdresseBanner(
                message: kQuittanceAdresseBailleurBandeauLocataire,
              ),
              Expanded(child: preview),
            ],
          );
        },
      ),
    );
  }
}

/// Ouvre l'aperçu de la quittance / du reçu de [r].
Future<void> showQuittancePreview(BuildContext context, RecetteModel r) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => QuittancePdfPreviewPage(recette: r),
    ),
  );
}
