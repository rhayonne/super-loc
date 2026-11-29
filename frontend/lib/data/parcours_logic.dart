import 'package:habitafrance/data/models/demande_contact.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';

// ─────────────────────────────────────────────────────────────────────────────
// « Du contact au bail » — logique pure (ni widget ni Supabase), testée sans
// base ([test/data/parcours_logic_test.dart]).
//
// Une frise de 5 étapes : Contact → Visite (facultative) → EDL d'entrée →
// Bail signé → Échéances. L'état de chaque étape est DÉDUIT des données déjà
// chargées par les écrans (demande de contact, EDL d'entrée, signatures du
// bail, échéances générées) — rien de nouveau n'est stocké.
//
// Cohérence avec la pastille SITUATION (`edlParcoursInfo`) : les mêmes getters
// du modèle (`situation`, `locataireAccepte`, `bailSignedBy`, `bailFullySigned`,
// `bailResilie`) pilotent les deux, un test vérifie leur accord.
// ─────────────────────────────────────────────────────────────────────────────

/// Les étapes de la frise, dans l'ordre.
enum ParcoursEtape {
  contact('Contact'),
  visite('Visite'),
  edlEntree('État des lieux'),
  bail('Bail signé'),
  echeances('Échéances');

  final String label;
  const ParcoursEtape(this.label);

  /// Une étape facultative n'est jamais « l'étape courante ».
  bool get facultative => this == ParcoursEtape.visite;
}

/// État d'une étape.
enum EtapeEtat {
  aFaire('À faire'),
  enCours('En cours'),
  fait('Fait'),
  bloque('Bloqué'),

  /// Étape facultative non réalisée (visite) : ne bloque rien, jamais courante.
  facultative('Facultatif');

  final String label;
  const EtapeEtat(this.label);
}

/// Destination d'une action (pas de closure : la logique reste pure, c'est
/// l'écran hôte qui sait naviguer).
enum ParcoursActionKind { none, openDiscussion, openEdl, openFinances, openSearch }

class ParcoursAction {
  final ParcoursActionKind kind;

  /// Fil à ouvrir pour [ParcoursActionKind.openDiscussion].
  final int? demandeId;

  const ParcoursAction(this.kind, {this.demandeId});

  static const none = ParcoursAction(ParcoursActionKind.none);
  static const openEdl = ParcoursAction(ParcoursActionKind.openEdl);
  static const openFinances = ParcoursAction(ParcoursActionKind.openFinances);
  static const openSearch = ParcoursAction(ParcoursActionKind.openSearch);

  static ParcoursAction discussion(int? demandeId) => demandeId == null
      ? none
      : ParcoursAction(ParcoursActionKind.openDiscussion, demandeId: demandeId);

  @override
  bool operator ==(Object other) =>
      other is ParcoursAction &&
      other.kind == kind &&
      other.demandeId == demandeId;

  @override
  int get hashCode => Object.hash(kind, demandeId);

  @override
  String toString() => 'ParcoursAction($kind, $demandeId)';
}

class EtapeParcours {
  final ParcoursEtape etape;
  final EtapeEtat etat;

  const EtapeParcours(this.etape, this.etat);
}

/// Résultat de [computeParcours].
class ParcoursResume {
  final List<EtapeParcours> etapes;

  /// Étape à traiter maintenant ; `null` = parcours terminé (ou résilié).
  final ParcoursEtape? courante;

  /// Texte « Prochaine étape : … » (ou message de fin).
  final String prochaine;

  final ParcoursAction action;

  /// Libellé court du bouton d'action (null = pas de bouton).
  final String? actionLabel;

  /// Bail résilié : plus rien à suivre.
  final bool resilie;

  const ParcoursResume({
    required this.etapes,
    required this.courante,
    required this.prochaine,
    required this.action,
    this.actionLabel,
    this.resilie = false,
  });

  EtapeEtat etatDe(ParcoursEtape e) =>
      etapes.firstWhere((x) => x.etape == e).etat;

  bool get termine => courante == null;

  /// Contrat complet (5 étapes « faites ») **et** toujours en cours : la ligne
  /// reste visible, en frise toute « faite », sans bouton.
  bool get complet => termine && !resilie;
  bool get aUnBlocage => etapes.any((e) => e.etat == EtapeEtat.bloque);
}

/// Texte d'un contrat complet (toutes les étapes faites) — sans bouton.
const String kParcoursCompletTexte =
    'Parcours du contrat complet — tout est en ordre';

const String kRoleLocataire = 'locataire';
const String kRoleProprietaire = 'proprietaire';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Calcule la frise d'un contrat.
///
/// - [edl] : l'EDL **d'entrée** du contrat (privatif en bail individuel,
///   commune en bail location) ; `null` = pas encore créé (stade contact).
/// - [contactStatut]/[demandeId] : la demande de contact, si on la connaît.
///   **Règle 1** : dès qu'une étape ultérieure a commencé, les précédentes
///   sont « faites » — un locataire invité (`invite-locataire`) n'a jamais de
///   demande de contact et ne doit pas voir « Contact : à faire ».
/// - [visiteDate] : date d'une visite liée au locataire (facultative). Une
///   visite passée = faite ; sinon « Facultatif » (jamais l'étape courante).
/// - [echeancesGenerees] : des `Recettes` sont rattachées au bail.
/// - [viewerRole] : `locataire` / `proprietaire` — change le texte et l'action.
ParcoursResume computeParcours({
  required String viewerRole,
  EtatDesLieuxModel? edl,
  StatutDemande? contactStatut,
  int? demandeId,
  DateTime? visiteDate,
  bool echeancesGenerees = false,
  DateTime? now,
}) {
  final locataire = viewerRole == kRoleLocataire;
  final today = _day(now ?? DateTime.now());

  // ── Contact ────────────────────────────────────────────────────────────────
  final EtapeEtat contact;
  if (edl != null) {
    contact = EtapeEtat.fait; // Règle 1
  } else if (contactStatut == null) {
    contact = EtapeEtat.aFaire;
  } else {
    contact = switch (contactStatut) {
      StatutDemande.nouveau || StatutDemande.nonRepondu => EtapeEtat.enCours,
      StatutDemande.repondu => EtapeEtat.fait,
      StatutDemande.ignore => EtapeEtat.bloque,
    };
  }

  // ── Visite (facultative — Règle 2) ─────────────────────────────────────────
  final visite = (visiteDate != null && !_day(visiteDate).isAfter(today))
      ? EtapeEtat.fait
      : EtapeEtat.facultative;

  // ── EDL d'entrée ──────────────────────────────────────────────────────────
  final bool edlFinalise = edl?.situation == SituationEdl.finalise;
  final EtapeEtat edlEtat = edl == null
      ? EtapeEtat.aFaire
      : (edlFinalise && edl.locataireAccepte)
      ? EtapeEtat.fait
      : EtapeEtat.enCours;

  // ── Bail ──────────────────────────────────────────────────────────────────
  final EtapeEtat bailEtat = edlEtat != EtapeEtat.fait || edl == null
      ? EtapeEtat.aFaire
      : edl.bailFullySigned
      ? EtapeEtat.fait
      : EtapeEtat.enCours;

  // ── Échéances (Règle 3) ───────────────────────────────────────────────────
  final resilie = edl?.bailResilie ?? false;
  final EtapeEtat echeancesEtat = bailEtat != EtapeEtat.fait
      ? EtapeEtat.aFaire
      : (echeancesGenerees || resilie)
      ? EtapeEtat.fait
      : EtapeEtat.bloque;

  final etapes = [
    EtapeParcours(ParcoursEtape.contact, contact),
    EtapeParcours(ParcoursEtape.visite, visite),
    EtapeParcours(ParcoursEtape.edlEntree, edlEtat),
    EtapeParcours(ParcoursEtape.bail, bailEtat),
    EtapeParcours(ParcoursEtape.echeances, echeancesEtat),
  ];

  if (resilie) {
    return ParcoursResume(
      etapes: etapes,
      courante: null,
      prochaine: 'Bail résilié : ce parcours est terminé.',
      action: ParcoursAction.none,
      resilie: true,
    );
  }

  // Étape courante = première étape non faite, hors facultative.
  ParcoursEtape? courante;
  for (final e in etapes) {
    if (e.etape.facultative) continue;
    if (e.etat != EtapeEtat.fait) {
      courante = e.etape;
      break;
    }
  }

  final (texte, action, label) = _prochaine(
    locataire: locataire,
    courante: courante,
    etat: courante == null
        ? EtapeEtat.fait
        : etapes.firstWhere((e) => e.etape == courante).etat,
    edl: edl,
    demandeId: demandeId,
    contactStatut: contactStatut,
  );

  return ParcoursResume(
    etapes: etapes,
    courante: courante,
    prochaine: texte,
    action: action,
    actionLabel: label,
  );
}

(String, ParcoursAction, String?) _prochaine({
  required bool locataire,
  required ParcoursEtape? courante,
  required EtapeEtat etat,
  required EtatDesLieuxModel? edl,
  required int? demandeId,
  required StatutDemande? contactStatut,
}) {
  const pre = 'Prochaine étape : ';
  final role = locataire ? kRoleLocataire : kRoleProprietaire;
  final autre = locataire ? kRoleProprietaire : kRoleLocataire;

  switch (courante) {
    case null:
      return (
        kParcoursCompletTexte,
        ParcoursAction.none,
        null,
      );

    case ParcoursEtape.contact:
    case ParcoursEtape.visite:
      if (contactStatut == null) {
        return locataire
            ? (
                '${pre}contacter un propriétaire depuis une annonce.',
                ParcoursAction.openSearch,
                'Rechercher une location',
              )
            : (
                '${pre}attendre une demande de contact.',
                ParcoursAction.none,
                null,
              );
      }
      if (etat == EtapeEtat.bloque) {
        return locataire
            ? (
                "Cette demande n'a pas reçu de suite : vous pouvez contacter "
                    "d'autres annonces.",
                ParcoursAction.openSearch,
                'Rechercher une location',
              )
            : (
                'Demande ignorée : elle peut être rouverte depuis Messages.',
                ParcoursAction.discussion(demandeId),
                'Ouvrir la discussion',
              );
      }
      return locataire
          ? (
              '${pre}le propriétaire doit répondre à votre demande.',
              ParcoursAction.discussion(demandeId),
              'Ouvrir la discussion',
            )
          : (
              '${pre}répondre à la demande de contact.',
              ParcoursAction.discussion(demandeId),
              'Répondre',
            );

    case ParcoursEtape.edlEntree:
      if (edl == null) {
        return locataire
            ? (
                "${pre}le propriétaire planifie l'état des lieux d'entrée.",
                ParcoursAction.discussion(demandeId),
                demandeId == null ? null : 'Ouvrir la discussion',
              )
            : (
                "${pre}planifier une visite (facultative) ou créer l'état "
                    "des lieux d'entrée.",
                ParcoursAction.openEdl,
                'Créer l’état des lieux',
              );
      }
      if (edl.situation != SituationEdl.finalise) {
        return locataire
            ? (
                "${pre}le propriétaire finalise l'état des lieux d'entrée.",
                ParcoursAction.openEdl,
                'Voir l’état des lieux',
              )
            : (
                "${pre}finaliser l'état des lieux d'entrée.",
                ParcoursAction.openEdl,
                'Continuer l’état des lieux',
              );
      }
      return locataire
          ? (
              "${pre}relire et signer l'état des lieux d'entrée.",
              ParcoursAction.openEdl,
              'Relire et signer',
            )
          : (
              "${pre}le locataire signe l'état des lieux d'entrée.",
              ParcoursAction.openEdl,
              'Voir l’état des lieux',
            );

    case ParcoursEtape.bail:
      final jaiSigne = edl?.bailSignedBy(role) ?? false;
      final autreSigne = edl?.bailSignedBy(autre) ?? false;
      if (jaiSigne && !autreSigne) {
        return (
          locataire
              ? '${pre}le propriétaire signe le bail.'
              : '${pre}le locataire signe le bail.',
          ParcoursAction.openEdl,
          'Voir le bail',
        );
      }
      return (
        '${pre}signer le bail.',
        ParcoursAction.openEdl,
        'Signer le bail',
      );

    case ParcoursEtape.echeances:
      if (locataire) {
        return (
          "${pre}le propriétaire génère l'échéancier (dépôt de garantie et "
              'loyers).',
          ParcoursAction.none,
          null,
        );
      }
      final sansDate = edl?.dateDebutBail == null;
      return (
        sansDate
            ? "${pre}renseigner la date de début du bail pour générer les "
                  'échéances.'
            : '${pre}générer les échéances (ouvrez la fiche du bail).',
        ParcoursAction.openEdl,
        'Ouvrir le bail',
      );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Lignes (une par contrat) — pour les listes
// ─────────────────────────────────────────────────────────────────────────────

/// Un EDL fait-il l'objet d'une ligne de parcours ? Une ligne = un **contrat
/// d'entrée** : le privatif en bail individuel, la commune en bail location.
/// Exclus : sorties, EDL désactivés, collectif interne d'un bail individuel.
bool isParcoursEdl(EtatDesLieuxModel e) =>
    e.actif && e.typeEdl == 'entree' && !e.isCollectifInterne && e.isBailEligible;

/// Les échéances d'un contrat sont-elles générées ? Les `Recettes` portent
/// `etat_de_lieux_id` = l'EDL sur lequel le bail a été signé ; repli sur
/// (locataire + chambre) pour les données plus anciennes.
bool hasEcheancesFor(EtatDesLieuxModel edl, Iterable<RecetteModel> recettes) =>
    recettes.any(
      (r) =>
          r.sens == 'recevoir' &&
          (r.edlId == edl.id ||
              (r.edlId == null &&
                  edl.locataireId != null &&
                  r.locataireId == edl.locataireId &&
                  r.chambreId == edl.chambreId)),
    );

/// Une ligne de la liste « Parcours » (un contrat, ou une demande de contact
/// pas encore passée en contrat côté locataire).
class ParcoursRow {
  final String key;

  /// Locataire (vue propriétaire) ; `null` côté locataire (c'est lui).
  final String? titre;
  final String lieu;
  final EtatDesLieuxModel? edl;
  final ParcoursResume resume;

  const ParcoursRow({
    required this.key,
    required this.titre,
    required this.lieu,
    required this.edl,
    required this.resume,
  });
}

/// Construit les lignes de contrats à partir des EDL déjà chargés.
///
/// Un contrat **complet** (5 étapes faites) reste affiché : la frise toute
/// « faite » + « Parcours du contrat complet — tout est en ordre » (sans bouton) rassure
/// au lieu de laisser un tableau de bord vide. Seuls les contrats **terminés
/// pour de bon** sont omis : bail résilié, ou état des lieux de sortie
/// finalisé (présent dans [edls]). [visitesParLocataire] = date de visite par id de
/// locataire (propriétaire uniquement, optionnel).
///
/// [echeancesConnues] = les recettes ont été lues **avec succès** et couvrent
/// ces contrats. Quand c'est faux (lecture en échec), on ne peut pas juger de
/// l'étape Échéances : un bail signé des deux parties est alors omis plutôt que
/// présenté à tort comme « bloqué » — ou comme « complet ».
List<ParcoursRow> buildContratRows({
  required String viewerRole,
  required Iterable<EtatDesLieuxModel> edls,
  Iterable<RecetteModel> recettes = const [],
  Map<String, DateTime> visitesParLocataire = const {},
  bool echeancesConnues = true,
  DateTime? now,
}) {
  final rows = <ParcoursRow>[];
  final liste = edls.toList();
  for (final e in liste.where(isParcoursEdl)) {
    // Contrat terminé pour de bon : sortie finalisée liée à cette entrée.
    final sortieFinalisee = liste.any(
      (s) =>
          s.actif &&
          s.typeEdl == 'sortie' &&
          s.edlEntreeId == e.id &&
          s.situation == SituationEdl.finalise,
    );
    if (sortieFinalisee) continue;
    final echeances = hasEcheancesFor(e, recettes);
    final resume = computeParcours(
      viewerRole: viewerRole,
      edl: e,
      visiteDate: e.locataireId == null
          ? null
          : visitesParLocataire[e.locataireId],
      echeancesGenerees: !echeancesConnues || echeances,
      now: now,
    );
    if (resume.resilie) continue;
    // Recettes illisibles : impossible d'affirmer « tout est en ordre ».
    if (resume.termine && !echeancesConnues && !echeances) continue;
    rows.add(
      ParcoursRow(
        key: 'edl-${e.id}',
        titre: viewerRole == kRoleProprietaire ? e.displayLocataire : null,
        lieu: e.lieuLabel,
        edl: e,
        resume: resume,
      ),
    );
  }
  return rows;
}

/// Lignes « demande de contact » du **locataire** : ses demandes actives
/// (hors « ignorées ») qui n'ont pas (encore) de contrat sur la même chambre /
/// le même immeuble. Plafonné à [max] pour ne pas noyer le tableau de bord.
List<ParcoursRow> buildDemandeRowsLocataire({
  required Iterable<DemandeContactModel> demandes,
  required Iterable<EtatDesLieuxModel> edls,
  int max = 3,
  DateTime? now,
}) {
  final rows = <ParcoursRow>[];
  for (final d in demandes) {
    if (d.statut == StatutDemande.ignore) continue;
    final aContrat = edls.any(
      (e) =>
          e.typeEdl == 'entree' &&
          e.actif &&
          (d.chambreId != null
              ? e.chambreId == d.chambreId
              : e.immeubleId == d.immeubleId),
    );
    if (aContrat) continue;
    final lieu = [d.immeubleName, d.chambreName]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(' — ');
    rows.add(
      ParcoursRow(
        key: 'demande-${d.id}',
        titre: null,
        lieu: lieu.isEmpty ? 'Demande de contact' : lieu,
        edl: null,
        resume: computeParcours(
          viewerRole: kRoleLocataire,
          contactStatut: d.statut,
          demandeId: d.id,
          now: now,
        ),
      ),
    );
    if (rows.length >= max) break;
  }
  return rows;
}
