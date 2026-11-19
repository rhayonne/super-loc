import 'package:intl/intl.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Parcours du locataire — logique pure (ni widget ni Supabase), testée sans
// base ([test/presentation/locataire_parcours_test.dart]).
//
//  • W3-6 : « Réserves » (ex-« Avenants/Additions ») sur l'état des lieux —
//    texte de la fenêtre, choix du mur, aide du plan en lecture seule.
//  • W3-7 : tableau de bord — titre, compteur et bouton principal selon les
//    tâches réelles, texte de la carte « Baux à signer ».
// ─────────────────────────────────────────────────────────────────────────────

final DateFormat _fmt = DateFormat('dd/MM/yyyy');

// ═════════════════════════════════════════════════════════════════════════════
// W3-6 — Réserves
// ═════════════════════════════════════════════════════════════════════════════

/// Index de l'onglet « Réserves » dans `EdlIndividuelMeubleePage` (après
/// La chambre · Parties communes · Relevés · Clés · Divers).
const int kReservesTabIndex = 5;

/// Un choix de mur pour une réserve : [key] est la valeur enregistrée dans
/// `etat_de_lieux_observations.wall_key` (`null` = observation générale).
typedef ReserveWall = ({String? key, String label});

/// Murs proposés dans le dialogue « Ajouter une réserve ». « Général » vaut
/// `null` (et **jamais** `'divers'` : ce serait rangé dans l'onglet Divers).
const List<ReserveWall> kReserveWalls = [
  (key: 'fond', label: 'Mur du fond'),
  (key: 'gauche', label: 'Mur gauche'),
  (key: 'droit', label: 'Mur droit'),
  (key: 'porte', label: 'Porte'),
  (key: 'sol', label: 'Sol'),
  (key: 'plafond', label: 'Plafond'),
  (key: null, label: 'Général'),
];

/// Dernier jour **inclus** où une réserve peut encore être ajoutée.
///
/// Miroir de la règle serveur/modèle (`now < date_finalisation + N jours`,
/// borne exclusive à minuit) : avec N = 30 et une finalisation le 01/11, la
/// dernière journée utile est le 30/11. `null` si la fenêtre n'a pas de date
/// de départ (pas encore signé) ou si N ≤ 0 (« Sans avenant »).
DateTime? reserveWindowLastDay(DateTime? dateFinalisation, int windowDays) {
  if (dateFinalisation == null || windowDays <= 0) return null;
  return DateTime(
    dateFinalisation.year,
    dateFinalisation.month,
    dateFinalisation.day + windowDays - 1,
  );
}

/// **Unique** formulation de la fenêtre de réserves (bandeaux de l'onglet
/// « Réserves » et de « Parties communes »).
///
/// [open] = l'appelant a déjà décidé que la fenêtre est ouverte (finalisé, pas
/// résilié, N > 0, date limite pas dépassée) ; [windowDays] = durée réelle
/// (`avenant_window_days`).
String reserveWindowText({
  required bool finalise,
  required bool open,
  required int windowDays,
  DateTime? dateFinalisation,
}) {
  if (!finalise) {
    return "Les réserves seront possibles dès que l'état des lieux sera "
        'finalisé par le propriétaire.';
  }
  if (windowDays <= 0) {
    return "Aucune période de réserves n'est prévue pour cet état des lieux.";
  }
  final last = reserveWindowLastDay(dateFinalisation, windowDays);
  if (open) {
    return last != null
        ? 'Vous pouvez ajouter des réserves jusqu\'au ${_fmt.format(last)}.'
        : 'Vous pouvez ajouter des réserves pendant $windowDays jours à '
              "compter de la signature de l'état des lieux.";
  }
  return last != null
      ? 'La période de réserves est terminée (elle courait jusqu\'au '
            '${_fmt.format(last)}).'
      : 'La période de réserves est terminée.';
}

/// Pastille compacte du tableau (colonne étroite) : jours restants.
String reserveChipLabel(int jours) => 'Réserves : $jours j';

/// Aide affichée sous le titre du plan quand il est en **lecture seule** + texte
/// du snackbar au clic sur un mur.
class RoomReadOnlyHint {
  /// Texte d'aide sous le titre du plan.
  final String help;

  /// Message du snackbar quand on touche un mur.
  final String tapMessage;

  /// `true` = proposer un lien vers l'onglet « Réserves » (seulement si on y
  /// peut effectivement ajouter quelque chose).
  final bool canOpenReserves;

  const RoomReadOnlyHint({
    required this.help,
    required this.tapMessage,
    required this.canOpenReserves,
  });
}

/// Aide du plan en lecture seule selon qui regarde et où en est l'EDL.
///
/// On n'envoie vers « Réserves » que lorsque [reservesOpen] : sinon l'onglet
/// n'aurait aucun bouton d'ajout.
RoomReadOnlyHint roomReadOnlyHint({
  required bool isLocataire,
  required bool finalise,
  required bool reservesOpen,
  bool signed = false,
}) {
  if (!isLocataire) {
    return const RoomReadOnlyHint(
      help: "L'état des lieux est finalisé : les observations sont listées "
          'sous le plan.',
      tapMessage: "Lecture seule : l'état des lieux est finalisé.",
      canOpenReserves: false,
    );
  }
  if (!finalise) {
    return const RoomReadOnlyHint(
      help: "Le propriétaire n'a pas encore finalisé l'état des lieux : "
          'vous pourrez ajouter vos remarques ensuite.',
      tapMessage: "Lecture seule : l'état des lieux n'est pas encore finalisé.",
      canOpenReserves: false,
    );
  }
  if (reservesOpen) {
    return RoomReadOnlyHint(
      help: signed
          ? 'Une remarque à signaler ? Ajoutez-la dans l\'onglet « Réserves ».'
          : 'Vous avez une remarque avant de signer ? Ajoutez-la dans '
                'l\'onglet « Réserves ».',
      tapMessage: 'Lecture seule : ajoutez vos remarques dans « Réserves ».',
      canOpenReserves: true,
    );
  }
  return const RoomReadOnlyHint(
    help: 'Lecture seule : la période de réserves est terminée.',
    tapMessage: 'Lecture seule : la période de réserves est terminée.',
    canOpenReserves: false,
  );
}

// ═════════════════════════════════════════════════════════════════════════════
// W3-7 — Tableau de bord
// ═════════════════════════════════════════════════════════════════════════════

/// Le bail exige-t-il un garant ? Vrai seulement si au moins un EDL du
/// locataire a `bail_avec_garant == true` (`null` = pas encore choisi → on ne
/// l'exige pas, on n'invente pas).
bool garantRequired(Iterable<bool?> bailAvecGarantFlags) =>
    bailAvecGarantFlags.any((f) => f == true);

/// Action principale du bandeau d'accueil.
enum DashboardCta { signEdl, signBail, completeDossier, search }

class DashboardSummary {
  /// Nombre d'éléments en attente (EDL + baux à signer + éléments obligatoires
  /// du dossier + notifications non lues).
  final int count;

  /// « Vous êtes à jour ✓ » ou « N élément(s) en attente ».
  final String title;

  /// Détail (« 1 EDL à signer · 1 bail à signer … ») ou message « à jour ».
  final String detail;

  final DashboardCta cta;
  final String ctaLabel;

  const DashboardSummary({
    required this.count,
    required this.title,
    required this.detail,
    required this.cta,
    required this.ctaLabel,
  });

  bool get upToDate => count == 0;
}

String _plural(int n, String singular, [String? plural]) =>
    '$n ${n > 1 ? (plural ?? '${singular}s') : singular}';

/// Résumé du tableau de bord à partir des tâches **réelles**.
///
/// [missingDossier] = éléments **obligatoires** non faits de la checklist
/// « Conditions pour louer » (les facultatifs, comme l'ajout de documents, ne
/// comptent jamais). Le bouton principal est la première tâche actionnable ;
/// « Rechercher une location » seulement s'il n'y a rien d'autre.
///
/// [dossierCtaLabel] : libellé du bouton quand la tâche est un élément manquant
/// de la checklist — il doit nommer la **destination réelle** (« Compléter mon
/// profil » → Mon Profil, « Créer ma signature »…), jamais un « dossier »
/// ambigu (le mot désigne aussi « Mon dossier », les documents).
///
/// **Une seule phrase** : quand une seule catégorie est en attente, la phrase
/// complète est le titre (« 3 éléments à compléter ») et [detail] reste vide —
/// on ne répète plus « 3 éléments en attente » puis « 3 éléments … ».
DashboardSummary summarizeDashboard({
  required int edlToSign,
  required int bailToSign,
  required int missingDossier,
  required int unreadNotifs,
  String dossierCtaLabel = 'Compléter mon profil',
}) {
  final count = edlToSign + bailToSign + missingDossier + unreadNotifs;
  final parts = <String>[
    if (edlToSign > 0) '${_plural(edlToSign, "état des lieux", "états des lieux")} à signer',
    if (bailToSign > 0) '${_plural(bailToSign, "bail", "baux")} à signer',
    if (missingDossier > 0)
      '${_plural(missingDossier, "élément")} à compléter',
    if (unreadNotifs > 0)
      _plural(unreadNotifs, 'notification non lue', 'notifications non lues'),
  ];
  final (cta, label) = edlToSign > 0
      ? (DashboardCta.signEdl, "Relire et signer l'état des lieux")
      : bailToSign > 0
      ? (DashboardCta.signBail, 'Signer le bail')
      : missingDossier > 0
      ? (DashboardCta.completeDossier, dossierCtaLabel)
      : (DashboardCta.search, 'Rechercher une location');
  final String title;
  final String detail;
  if (count == 0) {
    title = 'Vous êtes à jour ✓';
    detail = 'Rien en attente : aucun document à signer, profil complet.';
  } else if (parts.length == 1) {
    title = parts.first[0].toUpperCase() + parts.first.substring(1);
    detail = '';
  } else {
    title = '${_plural(count, "élément")} en attente';
    detail = parts.join(' · ');
  }
  return DashboardSummary(
    count: count,
    title: title,
    detail: detail,
    cta: cta,
    ctaLabel: label,
  );
}

/// Sous-titre de la carte « Baux à signer » : échéance = **début du bail** (pas
/// la date de l'EDL) + mention du bailleur s'il a déjà signé ; texte neutre
/// sinon.
String bailToSignSubtitle({
  DateTime? dateDebutBail,
  String? bailleurNom,
  required bool bailleurSigned,
}) {
  final base = dateDebutBail != null
      ? 'À signer avant le ${_fmt.format(dateDebutBail)}'
      : 'À signer';
  if (!bailleurSigned) return base;
  final nom = bailleurNom?.trim();
  final qui = (nom != null && nom.isNotEmpty) ? nom : 'Le bailleur';
  return '$base — $qui a déjà signé';
}
