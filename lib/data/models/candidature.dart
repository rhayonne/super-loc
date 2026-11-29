/// Candidature avec dossier (F2) : consentement de partage, **par demande et
/// par document**, entre un locataire et le propriétaire de l'immeuble visé.
/// Dart pur : testable sans Supabase. L'accès réel est décidé par la RLS
/// (migration `20261117000600_candidature_dossier`), jamais ici.
library;

import 'package:habitafrance/data/models/document_locataire.dart';

/// Une ligne de `Candidature_Documents` (+ le document embarqué quand la RLS
/// le laisse lire).
class CandidatureDocument {
  final int id;
  final int demandeId;
  final int documentId;
  final DateTime? sharedAt;
  final DateTime? revokedAt;
  final DocumentLocataire? document;

  const CandidatureDocument({
    required this.id,
    required this.demandeId,
    required this.documentId,
    this.sharedAt,
    this.revokedAt,
    this.document,
  });

  /// Consentement encore en vigueur.
  bool get actif => revokedAt == null;

  factory CandidatureDocument.fromMap(Map<String, dynamic> m) {
    final doc = m['document'];
    return CandidatureDocument(
      id: (m['id'] as num).toInt(),
      demandeId: (m['demande_id'] as num).toInt(),
      documentId: (m['document_id'] as num).toInt(),
      sharedAt: m['shared_at'] == null
          ? null
          : DateTime.tryParse(m['shared_at'] as String)?.toLocal(),
      revokedAt: m['revoked_at'] == null
          ? null
          : DateTime.tryParse(m['revoked_at'] as String)?.toLocal(),
      document: doc is Map<String, dynamic> ? DocumentLocataire.fromMap(doc) : null,
    );
  }
}

/// Résumé « N/M documents fournis » : M = types « locataire » actifs, hors import DossierFacile facultatif (les
/// pièces des garants s'ajoutent à la liste mais ne comptent pas dans M).
class DossierSummary {
  final int fournis;
  final int total;
  const DossierSummary({required this.fournis, required this.total});

  factory DossierSummary.from({
    required List<DocumentTypeRef> types,
    required List<DocumentLocataire> docs,
  }) {
    // L'import DossierFacile est facultatif : il ne fait pas « manquer » un type.
    final locTypes =
        types.where((t) => !t.isGarant && !t.isDossierFacile).toList();
    final actifs = docs.where((d) => d.actif && d.garantId == null);
    final fournis = locTypes
        .where((t) => actifs.any((d) => d.typeCode == t.code))
        .length;
    return DossierSummary(fournis: fournis, total: locTypes.length);
  }

  bool get vide => fournis == 0;
  String get label => '$fournis/$total documents fournis';
}

/// Un document proposé au partage (case à cocher du diagnostic).
class DossierChoice {
  final DocumentLocataire doc;
  final String typeLabel;
  const DossierChoice({required this.doc, required this.typeLabel});
}

/// Documents actifs du coffre, triés dans l'ordre des types, avec leur libellé.
/// Un document dont le type est inconnu garde son nom de fichier comme libellé.
List<DossierChoice> buildDossierChoices({
  required List<DocumentTypeRef> types,
  required List<DocumentLocataire> docs,
}) {
  final byCode = {for (final t in types) t.code: t};
  final actifs = docs.where((d) => d.actif).toList()
    ..sort((a, b) {
      final oa = byCode[a.typeCode]?.ordre ?? 1 << 20;
      final ob = byCode[b.typeCode]?.ordre ?? 1 << 20;
      return oa != ob ? oa.compareTo(ob) : a.id.compareTo(b.id);
    });
  return [
    for (final d in actifs)
      DossierChoice(doc: d, typeLabel: byCode[d.typeCode]?.label ?? d.nomFichier),
  ];
}

/// Message pré-rempli de la candidature (modifiable). **Dynamique** : la phrase
/// « Vous trouverez les pièces de mon dossier jointes… » n'apparaît que si au
/// moins un document est sélectionné ([selectedCount] > 0) — sinon elle
/// promettrait des pièces que le propriétaire ne recevra jamais.
String candidatureMessage({
  String? chambreName,
  required String immeubleName,
  required int selectedCount,
}) {
  final bien = chambreName == null || chambreName.isEmpty
      ? immeubleName
      : '$chambreName ($immeubleName)';
  if (selectedCount > 0) {
    return 'Bonjour, je souhaite candidater pour $bien. '
        'Vous trouverez les pièces de mon dossier jointes à cette candidature. '
        'Je reste à votre disposition pour tout complément.';
  }
  return 'Bonjour, je souhaite candidater pour $bien. '
      "N'hésitez pas à me contacter pour la suite.";
}

/// Le message a été envoyé mais le partage du dossier a échoué (rien n'est
/// partagé : l'échec est sans risque pour la confidentialité).
class CandidatureShareException implements Exception {
  final int demandeId;
  final Object cause;
  CandidatureShareException(this.demandeId, this.cause);
  @override
  String toString() => 'Le dossier n\'a pas pu être partagé.';
}
