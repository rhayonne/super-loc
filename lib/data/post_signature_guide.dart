import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:intl/intl.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Guide post-signature « Prochaines étapes » — logique pure (sans réseau, sans
// `DateTime.now()` : l'instant est injecté), testée dans
// [test/data/post_signature_guide_test.dart].
//
// Une fois le bail signé par les deux parties, on déduit des DATES du bail une
// liste de choses à faire (dépôt de garantie, assurance, clés, contrats, aide
// au logement, adresse, première quittance), chacune avec un délai relatif
// (J-7, J-0, J+3) et un état quand il est déductible (dépôt reçu via Recettes,
// première quittance après le 1er loyer…).
//
// ⚠️ Texte volontairement NEUTRE : ce guide est une aide à l'organisation, pas
// un conseil juridique, et ne préjuge jamais d'une éligibilité (APL/CAF).
// ─────────────────────────────────────────────────────────────────────────────

/// Fin de vie du guide : il disparaît au plus tard [kGuideExpiryDays] jours
/// après la dernière date clé (début du bail / 1re échéance), même si le
/// locataire n'a rien coché — sinon un item non déductible (assurance, APL…)
/// le garderait affiché indéfiniment.
const int kGuideExpiryDays = 60;

enum GuideKind {
  depot,
  assurance,
  cles,
  contrats,
  aideLogement,
  adresse,
  quittance,
}

enum GuideEtat { aFaire, fait }

/// Urgence relative d'un item (pilote la couleur de la pastille « J-… »).
enum GuideUrgence { aucune, retard, proche, plusTard }

/// `J-7` / `J-0` / `J+3` : écart (en jours calendaires) entre [echeance] et
/// [now]. Positif = à venir.
String jLabel(DateTime echeance, DateTime now) {
  final d = daysUntil(echeance, now);
  return d >= 0 ? 'J-$d' : 'J+${-d}';
}

/// Jours calendaires de [now] à [echeance] (négatif = dépassé). Compare des
/// dates, pas des instants : « demain 8 h » est J-1 même à 23 h.
int daysUntil(DateTime echeance, DateTime now) {
  final a = DateTime.utc(echeance.year, echeance.month, echeance.day);
  final b = DateTime.utc(now.year, now.month, now.day);
  return a.difference(b).inDays;
}

class GuideItem {
  final GuideKind kind;
  final String title;
  final String detail;
  final DateTime? echeance;
  final GuideEtat etat;

  /// `true` = l'état vient des données (dépôt reçu…) : l'utilisateur ne peut
  /// pas le (dé)cocher à la main.
  final bool deduit;

  /// Précision informative (nom du site à consulter), jamais une promesse.
  final String? infoLabel;
  final String? infoUrl;

  /// `J-7`… ; `null` si fait ou sans date.
  final String? relatif;
  final GuideUrgence urgence;

  const GuideItem({
    required this.kind,
    required this.title,
    required this.detail,
    required this.etat,
    required this.deduit,
    this.echeance,
    this.infoLabel,
    this.infoUrl,
    this.relatif,
    this.urgence = GuideUrgence.aucune,
  });

  bool get fait => etat == GuideEtat.fait;
}

class PostSignatureGuide {
  final List<GuideItem> items;

  /// Le guide a dépassé sa durée de vie ([kGuideExpiryDays]).
  final bool expire;

  const PostSignatureGuide({required this.items, required this.expire});

  bool get toutFait => items.isNotEmpty && items.every((i) => i.fait);
  int get nbFaits => items.where((i) => i.fait).length;

  /// À afficher ? Non si rien à dire, tout est fait, ou le guide est périmé.
  bool get visible => items.isNotEmpty && !toutFait && !expire;
}

final DateFormat _fmt = DateFormat('dd/MM/yyyy');

/// Construit le guide.
///
/// - [viewerRole] : `locataire` (guide complet) ou `proprietaire` (version
///   « Suivi » : dépôt, assurance, clés, 1re quittance).
/// - [depot] : la ligne « Dépôt de garantie » des Recettes, si elle existe
///   (absente = pas de dépôt → l'item est omis).
/// - [premierLoyer] : la première échéance de loyer.
/// - [marques] : items cochés à la main (non déductibles : assurance, APL…).
PostSignatureGuide buildPostSignatureGuide({
  required String viewerRole,
  required DateTime now,
  DateTime? dateDebutBail,
  DateTime? dateEdlEntree,
  bool edlEntreeSigne = false,
  bool bailLocation = false,
  RecetteModel? depot,
  RecetteModel? premierLoyer,

  /// Date de signature du bail : ancre de péremption de repli quand ni la date
  /// de début ni la 1re échéance ne sont connues (contrat ancien).
  DateTime? dateSignature,
  Set<GuideKind> marques = const {},
}) {
  final locataire = viewerRole == kRoleLocataire;
  final items = <GuideItem>[];

  GuideItem make({
    required GuideKind kind,
    required String title,
    required String detail,
    DateTime? echeance,
    bool? deduitFait,
    String? infoLabel,
    String? infoUrl,
  }) {
    final deduit = deduitFait != null;
    final fait = deduitFait ?? marques.contains(kind);
    final days = echeance == null ? null : daysUntil(echeance, now);
    return GuideItem(
      kind: kind,
      title: title,
      detail: detail,
      echeance: echeance,
      etat: fait ? GuideEtat.fait : GuideEtat.aFaire,
      deduit: deduit,
      infoLabel: infoLabel,
      infoUrl: infoUrl,
      relatif: (fait || echeance == null) ? null : jLabel(echeance, now),
      urgence: (fait || days == null)
          ? GuideUrgence.aucune
          : days < 0
          ? GuideUrgence.retard
          : days <= 7
          ? GuideUrgence.proche
          : GuideUrgence.plusTard,
    );
  }

  // Dépôt de garantie : échéance = début du bail (délai habituel de remise).
  if (depot != null) {
    final due = dateDebutBail ?? depot.dateEcheance;
    // Acompte versé : on dit où on en est (« reçu X € · reste Y € »).
    final acompte = depot.isPartiel
        ? ' Acompte : reçu ${_euros(depot.montantRecuEffectif)} · '
              'reste ${_euros(depot.solde)}.'
        : '';
    items.add(
      make(
        kind: GuideKind.depot,
        title: locataire
            ? 'Verser le dépôt de garantie'
            : 'Dépôt de garantie à recevoir',
        detail: locataire
            ? 'Montant : ${_euros(depot.montant)}, à régler au plus tard à '
                  "l'entrée dans les lieux (${_fmt.format(due)}).$acompte"
            : 'Montant : ${_euros(depot.montant)}, attendu pour le '
                  '${_fmt.format(due)}.$acompte',
        echeance: due,
        deduitFait: depot.isPaid,
      ),
    );
  }

  // Assurance habitation : à fournir avant la remise des clés.
  final cleDate = dateEdlEntree ?? dateDebutBail;
  items.add(
    make(
      kind: GuideKind.assurance,
      title: locataire
          ? "Fournir l'attestation d'assurance habitation"
          : "Attestation d'assurance du locataire",
      detail: locataire
          ? "Votre bailleur peut la demander avant la remise des clés. "
                "Contactez l'assureur de votre choix."
          : "À recevoir du locataire avant la remise des clés. Cochez-la une "
                'fois reçue.',
      echeance: cleDate,
    ),
  );

  // Remise des clés / EDL d'entrée : fait quand l'EDL est signé et que sa
  // date est atteinte.
  final aujourdhui = DateTime(now.year, now.month, now.day);
  final clesFait =
      edlEntreeSigne &&
      (cleDate == null || !DateTime(cleDate.year, cleDate.month, cleDate.day)
          .isAfter(aujourdhui));
  items.add(
    make(
      kind: GuideKind.cles,
      title: "Remise des clés et état des lieux d'entrée",
      detail: cleDate != null
          ? 'Prévue le ${_fmt.format(cleDate)}.'
          : 'La date sera convenue avec le propriétaire.',
      echeance: cleDate,
      deduitFait: clesFait,
    ),
  );

  if (locataire) {
    // Contrats : seulement pour un logement loué en entier (bail location) —
    // en colocation individuelle, les abonnements restent en général au nom
    // du bailleur.
    if (bailLocation) {
      items.add(
        make(
          kind: GuideKind.contrats,
          title: 'Ouvrir vos contrats (électricité, internet)',
          detail:
              "Selon le logement, pensez à ouvrir ou transférer vos contrats "
              "à la date d'entrée.",
          echeance: dateDebutBail,
        ),
      );
    }
    items.add(
      make(
        kind: GuideKind.aideLogement,
        title: 'Se renseigner sur une aide au logement',
        detail:
            'Selon votre situation, une aide (APL/CAF) peut exister. '
            'Renseignez-vous sur caf.fr : ce guide ne préjuge pas de '
            'votre éligibilité.',
        echeance: dateDebutBail,
        infoLabel: 'caf.fr',
        infoUrl: 'https://www.caf.fr',
      ),
    );
    items.add(
      make(
        kind: GuideKind.adresse,
        title: 'Signaler votre nouvelle adresse',
        detail:
            "Dans le mois qui suit votre emménagement, pensez à déclarer "
            "votre changement d'adresse.",
        echeance: dateDebutBail?.add(const Duration(days: 30)),
        infoLabel: 'service-public.fr — « Changer d\'adresse »',
        infoUrl: 'https://www.service-public.fr/particuliers/vosdroits/R11193',
      ),
    );
  }

  // Quittance : attendue après le règlement du premier loyer.
  if (premierLoyer != null) {
    items.add(
      make(
        kind: GuideKind.quittance,
        title: locataire
            ? 'Première quittance de loyer'
            : premierLoyer.isPaid
            ? 'Première quittance disponible'
            : 'Première quittance à émettre',
        detail: locataire
            ? 'Elle est attendue après le règlement du premier loyer '
                  "(échéance du ${_fmt.format(premierLoyer.dateEcheance)})."
            : premierLoyer.isPaid
            ? 'Le premier loyer est reçu : la quittance peut être émise '
                  'depuis Finances.'
            : 'À émettre après réception du premier loyer (échéance du '
                  '${_fmt.format(premierLoyer.dateEcheance)}).',
        echeance: premierLoyer.dateEcheance,
        deduitFait: premierLoyer.isPaid,
      ),
    );
  }

  items.sort((a, b) {
    final da = a.echeance, db = b.echeance;
    if (da != null && db != null) {
      final c = da.compareTo(db);
      if (c != 0) return c;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return a.kind.index.compareTo(b.kind.index);
  });

  // Péremption : dernière date clé + N jours.
  final cles = [
    dateDebutBail,
    premierLoyer?.dateEcheance,
  ].whereType<DateTime>().toList();
  if (cles.isEmpty) {
    final repli = dateSignature ?? dateEdlEntree;
    if (repli != null) cles.add(repli);
  }
  final expire = cles.isNotEmpty &&
      daysUntil(
            cles.reduce((a, b) => a.isAfter(b) ? a : b),
            now,
          ) <
          -kGuideExpiryDays;

  return PostSignatureGuide(items: items, expire: expire);
}

String _euros(double v) =>
    '${v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 2).replaceAll('.', ',')} €';

/// Le bail est-il signé des DEUX parties, non résilié, d'une entrée ? Seul cas
/// où le guide a un sens.
bool guideApplies(EtatDesLieuxModel e) =>
    isParcoursEdl(e) && e.bailFullySigned && !e.bailResilie;

/// Guide d'un contrat à partir de l'EDL + des recettes déjà chargées.
PostSignatureGuide guideFromEdl({
  required EtatDesLieuxModel edl,
  required Iterable<RecetteModel> recettes,
  required String viewerRole,
  required DateTime now,
  Set<GuideKind> marques = const {},
}) {
  final siennes = recettes
      .where(
        (r) =>
            r.sens == 'recevoir' &&
            (r.edlId == edl.id ||
                (r.edlId == null &&
                    edl.locataireId != null &&
                    r.locataireId == edl.locataireId &&
                    r.chambreId == edl.chambreId)),
      )
      .toList()
    ..sort((a, b) => a.dateEcheance.compareTo(b.dateEcheance));
  RecetteModel? depot, loyer;
  for (final r in siennes) {
    if (r.nature == RecetteNature.depot) depot ??= r;
    if (r.nature == RecetteNature.loyer) loyer ??= r;
  }
  return buildPostSignatureGuide(
    viewerRole: viewerRole,
    now: now,
    dateDebutBail: edl.dateDebutBail,
    dateEdlEntree: edl.dateEtatLieux,
    edlEntreeSigne: edl.edlFullySigned || edl.locataireAccepte,
    bailLocation: edl.typeBail == 'location',
    depot: depot,
    premierLoyer: loyer,
    dateSignature: edl.bailSignedAt,
    marques: marques,
  );
}

/// Contrats dont le guide mérite une carte : bail signé des deux parties, guide
/// **non périmé** (la péremption ne dépend pas des coches manuelles), du plus
/// récemment signé au plus ancien. À appliquer **avant** de plafonner le
/// nombre de cartes : trois vieux contrats périmés ne doivent pas occuper les
/// places d'un bail récent.
List<EtatDesLieuxModel> guideCandidates({
  required Iterable<EtatDesLieuxModel> edls,
  required Iterable<RecetteModel> recettes,
  required String viewerRole,
  required DateTime now,
}) {
  final list = edls
      .where(guideApplies)
      .where(
        (e) => !guideFromEdl(
          edl: e,
          recettes: recettes,
          viewerRole: viewerRole,
          now: now,
        ).expire,
      )
      .toList()
    ..sort(
      (a, b) => (b.bailSignedAt ?? b.dateEtatLieux).compareTo(
        a.bailSignedAt ?? a.dateEtatLieux,
      ),
    );
  return list;
}
