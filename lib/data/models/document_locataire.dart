/// Coffre-fort de documents du locataire (tables `Document_Types_Reference` et
/// `Documents_Locataire`). Dart pur : testable sans Supabase.
///
/// Règle de visibilité (appliquée côté serveur par la RLS, pas ici) : seul le
/// locataire lit/écrit ses documents ; son bailleur y a accès en lecture
/// pendant le contrat (voir la migration `20261117000300_coffre_documents`).
library;

/// Type de document attendu (ligne de `Document_Types_Reference`).
class DocumentTypeRef {
  final String code;
  final String label;

  /// `locataire` (document de la personne) ou `garant` (rattaché à un garant).
  final String categorie;

  /// Plusieurs fichiers possibles pour ce type (ex. 3 bulletins de salaire).
  final bool multiple;
  final int ordre;

  const DocumentTypeRef({
    required this.code,
    required this.label,
    required this.categorie,
    this.multiple = false,
    this.ordre = 0,
  });

  bool get isGarant => categorie == 'garant';

  /// Code du PDF « dossier complet » importé depuis DossierFacile (F7).
  static const String dossierFacileCode = 'dossierfacile_pdf';

  /// Ce type est l'import DossierFacile : **facultatif** (il ne compte ni dans
  /// « N / M fournis » ni dans le résumé de candidature) et déposé depuis son
  /// propre bloc de « Mon dossier », pas depuis la liste « Mes documents ».
  bool get isDossierFacile => code == dossierFacileCode;

  factory DocumentTypeRef.fromMap(Map<String, dynamic> m) => DocumentTypeRef(
        code: m['code'] as String,
        label: m['label'] as String,
        categorie: (m['categorie'] as String?) ?? 'locataire',
        multiple: (m['multiple'] as bool?) ?? false,
        ordre: (m['ordre'] as num?)?.toInt() ?? 0,
      );
}

/// Un fichier du coffre (ligne de `Documents_Locataire`).
class DocumentLocataire {
  final int id;
  final String ownerId;
  final String typeCode;
  final int? garantId;
  final String nomFichier;

  /// Chemin dans le bucket privé `documents` (`coffre/<locataire>/<ts>.<ext>`).
  final String storagePath;
  final String mime;
  final int taille;
  final bool actif;
  final DateTime? createdAt;

  const DocumentLocataire({
    required this.id,
    required this.ownerId,
    required this.typeCode,
    this.garantId,
    required this.nomFichier,
    required this.storagePath,
    required this.mime,
    required this.taille,
    this.actif = true,
    this.createdAt,
  });

  /// Référence privée `doc:<path>` (jamais une URL publique).
  String get ref => 'doc:$storagePath';

  bool get isPdf => mime == 'application/pdf';
  bool get isImage => mime.startsWith('image/');

  factory DocumentLocataire.fromMap(Map<String, dynamic> m) => DocumentLocataire(
        id: (m['id'] as num).toInt(),
        ownerId: m['owner_id'] as String,
        typeCode: m['type_code'] as String,
        garantId: (m['garant_id'] as num?)?.toInt(),
        // Les lignes déjà en base peuvent porter le préfixe « scaled_ ».
        nomFichier: DocumentRules.cleanFileName(
            (m['nom_fichier'] as String?) ?? ''),
        storagePath: m['storage_path'] as String,
        mime: (m['mime'] as String?) ?? 'application/octet-stream',
        taille: (m['taille'] as num?)?.toInt() ?? 0,
        actif: (m['actif'] as bool?) ?? true,
        createdAt: m['created_at'] == null
            ? null
            : DateTime.tryParse(m['created_at'] as String)?.toLocal(),
      );
}

/// Règles de fichier — **miroir** des contraintes SQL (la base reste l'autorité).
class DocumentRules {
  DocumentRules._();

  static const int maxBytes = 10 * 1024 * 1024; // 10 Mo
  static const Set<String> allowedMimes = {
    'application/pdf',
    'image/jpeg',
    'image/png',
  };

  /// Type MIME déduit de l'extension, `null` si le format n'est pas accepté.
  static String? mimeFromFilename(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0) return null;
    return switch (filename.substring(dot + 1).toLowerCase()) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => null,
    };
  }

  /// Type MIME réel d'après les premiers octets (signature du format) ;
  /// `null` si ce n'est ni un PDF, ni un JPEG, ni un PNG. Évite qu'un fichier
  /// quelconque renommé en `.pdf` entre dans le coffre.
  static String? sniffMime(List<int> b) {
    bool starts(List<int> sig) =>
        b.length >= sig.length &&
        List.generate(sig.length, (i) => b[i] == sig[i]).every((x) => x);
    if (starts([0x25, 0x50, 0x44, 0x46])) return 'application/pdf'; // %PDF
    if (starts([0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (starts([0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    return null;
  }

  static String extensionOf(String mime) => switch (mime) {
        'application/pdf' => 'pdf',
        'image/png' => 'png',
        _ => 'jpg',
      };

  /// Message d'erreur (français) ou `null` si le fichier est acceptable.
  static String? validate({required String filename, required int size}) {
    if (mimeFromFilename(filename) == null) {
      return 'Format non accepté. Utilisez un PDF, un JPG ou un PNG.';
    }
    if (size <= 0) return 'Le fichier est vide.';
    if (size > maxBytes) return 'Fichier trop volumineux (10 Mo maximum).';
    return null;
  }

  /// Chemin de stockage : toujours dans le dossier du propriétaire.
  static String pathFor(String ownerId, String mime, {DateTime? now}) {
    final ts = (now ?? DateTime.now()).microsecondsSinceEpoch;
    return 'coffre/$ownerId/$ts.${extensionOf(mime)}';
  }

  /// Nom affiché : sans chemin, plafonné à 255 caractères (limite SQL).
  static String displayName(String filename) {
    final base = cleanFileName(filename.split(RegExp(r'[\\/]')).last.trim());
    final name = base.isEmpty ? 'document' : base;
    return name.length > 255 ? name.substring(0, 255) : name;
  }

  /// Retire le préfixe « scaled_ » que le sélecteur de fichiers/photos ajoute
  /// aux images recompressées (ex. `scaled_IMG_1234.jpg`). Sans effet sur un
  /// nom ordinaire ; ne renvoie jamais une chaîne vide si le nom d'origine ne
  /// l'était pas (un nom qui n'est QUE « scaled_ » est conservé tel quel).
  static String cleanFileName(String name) {
    var out = name;
    final re = RegExp(r'^scaled_', caseSensitive: false);
    while (re.hasMatch(out) && out.length > 'scaled_'.length) {
      out = out.replaceFirst(re, '');
    }
    return out;
  }
}

/// Une « case » du dossier : un type de document (pour le locataire ou pour un
/// garant précis) et les fichiers fournis.
class DossierSlot {
  final DocumentTypeRef type;
  final int? garantId;
  final String? garantLabel;
  final List<DocumentLocataire> docs;

  const DossierSlot({
    required this.type,
    this.garantId,
    this.garantLabel,
    this.docs = const [],
  });

  bool get fourni => docs.isNotEmpty;
  String get statutLabel => fourni ? 'Fourni' : 'À fournir';
}

/// Construit les cases du dossier : un slot par type « locataire », et un slot
/// par (garant × type « garant »). Seuls les documents **actifs** comptent.
List<DossierSlot> buildDossierSlots({
  required List<DocumentTypeRef> types,
  required List<DocumentLocataire> docs,
  Map<int, String> garants = const {},
}) {
  final actifs = docs.where((d) => d.actif).toList();
  final sorted = [...types]..sort((a, b) => a.ordre.compareTo(b.ordre));
  final slots = <DossierSlot>[];
  for (final t in sorted.where((t) => !t.isGarant)) {
    slots.add(DossierSlot(
      type: t,
      docs: actifs.where((d) => d.typeCode == t.code && d.garantId == null).toList(),
    ));
  }
  for (final g in garants.entries) {
    for (final t in sorted.where((t) => t.isGarant)) {
      slots.add(DossierSlot(
        type: t,
        garantId: g.key,
        garantLabel: g.value,
        docs: actifs
            .where((d) => d.typeCode == t.code && d.garantId == g.key)
            .toList(),
      ));
    }
  }
  return slots;
}
