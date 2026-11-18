import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/demande_contact.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/presentation/widgets/edl_parcours_badge.dart';

EtatDesLieuxModel _edl({
  int id = 1,
  SituationEdl situation = SituationEdl.finalise,
  bool accepte = true,
  bool bailProprio = false,
  bool bailLocataire = false,
  DateTime? conge,
  String typeEdl = 'entree',
  String typeBail = 'location',
  PartieEdl partie = PartieEdl.commune,
  bool actif = true,
  String? locataireId = 'loc-1',
  int? chambreId = 10,
  DateTime? dateDebutBail,
}) => EtatDesLieuxModel(
  id: id,
  proprietaireId: 'p',
  locataireId: locataireId,
  immeubleId: 1,
  chambreId: chambreId,
  typeBail: typeBail,
  typeEdl: typeEdl,
  dateEtatLieux: DateTime(2026, 11, 1),
  situation: situation,
  locataireAccepte: accepte,
  createdAt: DateTime(2026, 11, 1),
  partie: partie,
  actif: actif,
  bailCongeDate: conge,
  dateDebutBail: dateDebutBail,
  immeubleNom: 'Les Tilleuls',
  chambreNom: 'Chambre 3',
  locataireNom: 'Camille Martin',
  bailProprietaireSignatureUrl: bailProprio ? 'doc:p.png' : null,
  bailLocataireSignatureUrl: bailLocataire ? 'doc:l.png' : null,
);

RecetteModel _rec({int? edlId = 1, String sens = 'recevoir', String? notes}) =>
    RecetteModel(
      id: 1,
      ownerId: 'p',
      locataireId: 'loc-1',
      edlId: edlId,
      chambreId: 10,
      montant: 400,
      dateEcheance: DateTime(2026, 12, 1),
      sens: sens,
      notes: notes,
      createdAt: DateTime(2026, 11, 1),
    );

DemandeContactModel _demande({
  int id = 7,
  StatutDemande statut = StatutDemande.nouveau,
  int? chambreId = 10,
}) => DemandeContactModel(
  id: id,
  createdAt: DateTime(2026, 11, 1),
  locataireId: 'loc-1',
  chambreId: chambreId,
  immeubleId: 1,
  statut: statut,
  contactEtabli: true,
  chambreName: 'Chambre 3',
  immeubleName: 'Les Tilleuls',
);

final _now = DateTime(2026, 11, 17);

ParcoursResume _p(
  String role, {
  EtatDesLieuxModel? edl,
  StatutDemande? statut,
  int? demandeId,
  DateTime? visite,
  bool echeances = false,
}) => computeParcours(
  viewerRole: role,
  edl: edl,
  contactStatut: statut,
  demandeId: demandeId,
  visiteDate: visite,
  echeancesGenerees: echeances,
  now: _now,
);

void main() {
  group('Contact (Règle 1 : une étape ultérieure rend les précédentes faites)',
      () {
    test('locataire invité (EDL, aucune demande) → Contact fait', () {
      final r = _p(kRoleProprietaire, edl: _edl());
      expect(r.etatDe(ParcoursEtape.contact), EtapeEtat.fait);
    });

    test('rien du tout → Contact à faire, étape courante', () {
      final r = _p(kRoleLocataire);
      expect(r.etatDe(ParcoursEtape.contact), EtapeEtat.aFaire);
      expect(r.courante, ParcoursEtape.contact);
      expect(r.action, ParcoursAction.openSearch);
    });

    test('statuts de la demande', () {
      expect(
        _p(kRoleLocataire, statut: StatutDemande.nouveau, demandeId: 7)
            .etatDe(ParcoursEtape.contact),
        EtapeEtat.enCours,
      );
      expect(
        _p(kRoleLocataire, statut: StatutDemande.nonRepondu, demandeId: 7)
            .etatDe(ParcoursEtape.contact),
        EtapeEtat.enCours,
      );
      expect(
        _p(kRoleLocataire, statut: StatutDemande.repondu, demandeId: 7)
            .etatDe(ParcoursEtape.contact),
        EtapeEtat.fait,
      );
      final ignore =
          _p(kRoleLocataire, statut: StatutDemande.ignore, demandeId: 7);
      expect(ignore.etatDe(ParcoursEtape.contact), EtapeEtat.bloque);
      expect(ignore.aUnBlocage, isTrue);
    });

    test('demande répondue sans EDL → étape courante = EDL, jamais Visite', () {
      final r = _p(kRoleProprietaire, statut: StatutDemande.repondu);
      expect(r.courante, ParcoursEtape.edlEntree);
      expect(r.prochaine, contains('Prochaine étape : planifier une visite'));
    });

    test('action « ouvrir la discussion » porte le fil', () {
      final r =
          _p(kRoleLocataire, statut: StatutDemande.nouveau, demandeId: 7);
      expect(r.action, ParcoursAction.discussion(7));
      // Sans fil connu → aucune action (pas d'id inventé).
      expect(ParcoursAction.discussion(null), ParcoursAction.none);
    });
  });

  group('Visite (facultative — Règle 2)', () {
    test('sans visite → facultative, jamais courante', () {
      for (final e in [null, _edl(), _edl(situation: SituationEdl.enCours)]) {
        final r = _p(kRoleProprietaire, edl: e, statut: StatutDemande.repondu);
        expect(r.etatDe(ParcoursEtape.visite), EtapeEtat.facultative);
        expect(r.courante, isNot(ParcoursEtape.visite));
      }
    });

    test('visite passée ou du jour → faite ; future → toujours facultative',
        () {
      expect(
        _p(kRoleProprietaire, visite: DateTime(2026, 11, 10))
            .etatDe(ParcoursEtape.visite),
        EtapeEtat.fait,
      );
      expect(
        _p(kRoleProprietaire, visite: DateTime(2026, 11, 17, 18))
            .etatDe(ParcoursEtape.visite),
        EtapeEtat.fait,
      );
      expect(
        _p(kRoleProprietaire, visite: DateTime(2026, 11, 18))
            .etatDe(ParcoursEtape.visite),
        EtapeEtat.facultative,
      );
    });
  });

  group('EDL → Bail → Échéances', () {
    test('EDL en cours (pas finalisé)', () {
      final r = _p(
        kRoleProprietaire,
        edl: _edl(situation: SituationEdl.enCours, accepte: false),
      );
      expect(r.etatDe(ParcoursEtape.edlEntree), EtapeEtat.enCours);
      expect(r.etatDe(ParcoursEtape.bail), EtapeEtat.aFaire);
      expect(r.courante, ParcoursEtape.edlEntree);
      expect(r.prochaine, "Prochaine étape : finaliser l'état des lieux d'entrée.");
    });

    test('EDL finalisé non signé par le locataire', () {
      final loc = _p(kRoleLocataire, edl: _edl(accepte: false));
      expect(loc.etatDe(ParcoursEtape.edlEntree), EtapeEtat.enCours);
      expect(
        loc.prochaine,
        "Prochaine étape : relire et signer l'état des lieux d'entrée.",
      );
      final prop = _p(kRoleProprietaire, edl: _edl(accepte: false));
      expect(
        prop.prochaine,
        "Prochaine étape : le locataire signe l'état des lieux d'entrée.",
      );
    });

    test('bail : texte selon le rôle et qui a signé', () {
      final aucun = _edl();
      expect(_p(kRoleLocataire, edl: aucun).prochaine,
          'Prochaine étape : signer le bail.');
      expect(_p(kRoleProprietaire, edl: aucun).prochaine,
          'Prochaine étape : signer le bail.');

      final proprioSigne = _edl(bailProprio: true);
      expect(_p(kRoleLocataire, edl: proprioSigne).prochaine,
          'Prochaine étape : signer le bail.');
      expect(_p(kRoleProprietaire, edl: proprioSigne).prochaine,
          'Prochaine étape : le locataire signe le bail.');

      final locSigne = _edl(bailLocataire: true);
      expect(_p(kRoleLocataire, edl: locSigne).prochaine,
          'Prochaine étape : le propriétaire signe le bail.');
      expect(_p(kRoleProprietaire, edl: locSigne).prochaine,
          'Prochaine étape : signer le bail.');
    });

    test('bail signé des deux sans échéances → Échéances BLOQUÉ', () {
      final e = _edl(bailProprio: true, bailLocataire: true);
      final r = _p(kRoleProprietaire, edl: e);
      expect(r.etatDe(ParcoursEtape.bail), EtapeEtat.fait);
      expect(r.etatDe(ParcoursEtape.echeances), EtapeEtat.bloque);
      expect(r.courante, ParcoursEtape.echeances);
      expect(r.aUnBlocage, isTrue);
      // Sans date de début de bail : le texte le dit.
      expect(r.prochaine, contains('date de début du bail'));
      // Le locataire n'a rien à faire : pas de bouton.
      final l = _p(kRoleLocataire, edl: e);
      expect(l.action, ParcoursAction.none);
      expect(l.actionLabel, isNull);
    });

    test('bail signé + échéances générées → parcours terminé', () {
      final e = _edl(bailProprio: true, bailLocataire: true);
      final r = _p(kRoleLocataire, edl: e, echeances: true);
      expect(r.termine, isTrue);
      expect(r.courante, isNull);
      expect(r.complet, isTrue);
      // Complet : message de réassurance, jamais de bouton d'action.
      expect(r.action, ParcoursAction.none);
      expect(r.actionLabel, isNull);
      expect(r.prochaine, kParcoursCompletTexte);
      expect(r.prochaine, 'Parcours du contrat complet — tout est en ordre');
    });

    test('bail résilié : terminé, pas de blocage même sans échéances', () {
      final e = _edl(
        bailProprio: true,
        bailLocataire: true,
        conge: DateTime(2026, 12, 1),
      );
      final r = _p(kRoleProprietaire, edl: e);
      expect(r.resilie, isTrue);
      expect(r.termine, isTrue);
      expect(r.complet, isFalse);
      expect(r.aUnBlocage, isFalse);
    });
  });

  group('accord avec la pastille SITUATION (edlParcoursInfo)', () {
    // Les deux lisent les mêmes getters : on le vérifie sur toutes les
    // combinaisons EDL × signatures du bail.
    test('mêmes verdicts « EDL à signer / bail à signer / bail signé »', () {
      for (final situation in SituationEdl.values) {
        for (final accepte in [false, true]) {
          for (final bp in [false, true]) {
            for (final bl in [false, true]) {
              final e = _edl(
                situation: situation,
                accepte: accepte,
                bailProprio: bp,
                bailLocataire: bl,
              );
              final info = edlParcoursInfo(e);
              final r = _p(kRoleProprietaire, edl: e, echeances: true);
              final ctx = '$situation accepte=$accepte bp=$bp bl=$bl';
              final edlFait = r.etatDe(ParcoursEtape.edlEntree) == EtapeEtat.fait;
              final bailFait = r.etatDe(ParcoursEtape.bail) == EtapeEtat.fait;

              expect(bailFait, info.kind == EdlParcoursKind.signe, reason: ctx);
              if (info.kind == EdlParcoursKind.aSigner && info.label == kLabelEdlASigner) {
                expect(edlFait, isFalse, reason: ctx);
                expect(r.etatDe(ParcoursEtape.edlEntree), EtapeEtat.enCours);
              }
              if (info.kind == EdlParcoursKind.aSigner &&
                  info.label == 'Bail à signer') {
                expect(edlFait, isTrue, reason: ctx);
                expect(r.etatDe(ParcoursEtape.bail), EtapeEtat.enCours);
              }
            }
          }
        }
      }
    });
  });

  group('lignes (une par contrat)', () {
    test('hasEcheancesFor : par edl id, repli locataire + chambre', () {
      final e = _edl(partie: PartieEdl.privative, typeBail: 'individuel');
      expect(hasEcheancesFor(e, [_rec(edlId: 1)]), isTrue);
      expect(hasEcheancesFor(e, [_rec(edlId: 99)]), isFalse);
      expect(hasEcheancesFor(e, [_rec(edlId: null)]), isTrue); // repli
      // Un remboursement (sens=payer) n'est pas une échéance du bail.
      expect(hasEcheancesFor(e, [_rec(edlId: 1, sens: 'payer')]), isFalse);
      expect(hasEcheancesFor(e, const []), isFalse);
    });

    test('exclut sortie, inactif, collectif interne', () {
      final contrat = _edl(id: 1, partie: PartieEdl.privative, typeBail: 'individuel');
      final sortie = _edl(id: 2, typeEdl: 'sortie');
      final inactif = _edl(id: 3, actif: false);
      final collectifInterne = _edl(id: 4, typeBail: 'individuel');
      final complet = _edl(
        id: 5,
        bailProprio: true,
        bailLocataire: true,
        partie: PartieEdl.privative,
        typeBail: 'individuel',
      );
      final rows = buildContratRows(
        viewerRole: kRoleProprietaire,
        edls: [contrat, sortie, inactif, collectifInterne, complet],
        recettes: [_rec(edlId: 5)],
        now: _now,
      );
      // Le contrat complet (5) reste visible : seuls sortie/inactif/collectif
      // interne sont exclus.
      expect(rows.map((r) => r.key), ['edl-1', 'edl-5']);
      expect(rows.first.titre, 'Camille Martin');
      expect(rows.first.lieu, contains('Les Tilleuls'));
    });

    for (final role in [kRoleLocataire, kRoleProprietaire]) {
      test('contrat complet (5 étapes faites) génère une ligne — $role', () {
        final complet = _edl(bailProprio: true, bailLocataire: true);
        final rows = buildContratRows(
          viewerRole: role,
          edls: [complet],
          recettes: [_rec(edlId: 1)],
          now: _now,
        );
        expect(rows, hasLength(1));
        final r = rows.single.resume;
        expect(r.complet, isTrue);
        expect(r.etapes.where((e) => !e.etape.facultative).every(
          (e) => e.etat == EtapeEtat.fait,
        ), isTrue);
        expect(r.prochaine, kParcoursCompletTexte);
        expect(r.action, ParcoursAction.none);
        expect(r.actionLabel, isNull);
      });
    }

    test('contrat résilié ou sortie finalisée : omis de la liste', () {
      final resilie = _edl(
        id: 1,
        bailProprio: true,
        bailLocataire: true,
        conge: DateTime(2026, 12, 1),
      );
      expect(
        buildContratRows(
          viewerRole: kRoleProprietaire,
          edls: [resilie],
          now: _now,
        ),
        isEmpty,
      );
      final entree = _edl(id: 2, bailProprio: true, bailLocataire: true);
      final sortie = EtatDesLieuxModel(
        id: 3,
        proprietaireId: 'p',
        immeubleId: 1,
        typeBail: 'location',
        typeEdl: 'sortie',
        dateEtatLieux: DateTime(2026, 11, 10),
        situation: SituationEdl.finalise,
        locataireAccepte: true,
        createdAt: DateTime(2026, 11, 10),
        partie: PartieEdl.commune,
        edlEntreeId: 2,
      );
      expect(
        buildContratRows(
          viewerRole: kRoleProprietaire,
          edls: [entree, sortie],
          recettes: [_rec(edlId: 2)],
          now: _now,
        ),
        isEmpty,
      );
      // Sortie pas encore finalisée : le contrat reste visible.
      final sortieOuverte = EtatDesLieuxModel(
        id: 3,
        proprietaireId: 'p',
        immeubleId: 1,
        typeBail: 'location',
        typeEdl: 'sortie',
        dateEtatLieux: DateTime(2026, 11, 10),
        situation: SituationEdl.enCours,
        locataireAccepte: false,
        createdAt: DateTime(2026, 11, 10),
        partie: PartieEdl.commune,
        edlEntreeId: 2,
      );
      expect(
        buildContratRows(
          viewerRole: kRoleProprietaire,
          edls: [entree, sortieOuverte],
          recettes: [_rec(edlId: 2)],
          now: _now,
        ),
        hasLength(1),
      );
    });

    test('recettes illisibles (échec) : bail signé omis, jamais « bloqué »', () {
      final signe = _edl(bailProprio: true, bailLocataire: true);
      expect(
        buildContratRows(
          viewerRole: kRoleProprietaire,
          edls: [signe],
          echeancesConnues: false,
          now: _now,
        ),
        isEmpty,
      );
      // Recettes connues et vides → bien « bloqué ».
      final rows = buildContratRows(
        viewerRole: kRoleProprietaire,
        edls: [signe],
        now: _now,
      );
      expect(rows.single.resume.aUnBlocage, isTrue);
    });

    test('vue locataire : pas de titre (c’est lui)', () {
      final rows = buildContratRows(
        viewerRole: kRoleLocataire,
        edls: [_edl()],
        now: _now,
      );
      expect(rows.single.titre, isNull);
    });

    test('visite connue du locataire → étape Visite faite', () {
      final rows = buildContratRows(
        viewerRole: kRoleProprietaire,
        edls: [_edl()],
        visitesParLocataire: {'loc-1': DateTime(2026, 10, 30)},
        now: _now,
      );
      expect(rows.single.resume.etatDe(ParcoursEtape.visite), EtapeEtat.fait);
    });

    test('demandes du locataire : actives, sans contrat, plafonnées', () {
      final rows = buildDemandeRowsLocataire(
        demandes: [
          _demande(id: 1),
          _demande(id: 2, statut: StatutDemande.ignore),
          _demande(id: 3, chambreId: 10), // chambre déjà sous contrat
          _demande(id: 4, chambreId: 11),
          _demande(id: 5, chambreId: 12),
          _demande(id: 6, chambreId: 13),
        ],
        edls: [_edl(chambreId: 10)],
        max: 2,
        now: _now,
      );
      // 1 et 3 sont sur la chambre 10 (contrat) ; 2 est ignorée.
      expect(rows.map((r) => r.key), ['demande-4', 'demande-5']);
      expect(rows.first.resume.etatDe(ParcoursEtape.contact), EtapeEtat.enCours);
      expect(rows.first.resume.action, ParcoursAction.discussion(4));
    });
  });
}
