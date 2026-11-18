import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/guide_progress_store.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/data/post_signature_guide.dart';
import 'package:shared_preferences/shared_preferences.dart';

RecetteModel _rec({
  int id = 1,
  String? notes,
  DateTime? echeance,
  String statut = 'a_recevoir',
  double montant = 400,
  int? edlId = 1,
  double? montantRecu,
}) => RecetteModel(
  id: id,
  ownerId: 'p',
  locataireId: 'loc-1',
  edlId: edlId,
  chambreId: 10,
  montant: montant,
  dateEcheance: echeance ?? DateTime(2026, 12, 1),
  statut: statut,
  notes: notes,
  montantRecu: montantRecu,
  createdAt: DateTime(2026, 11, 1),
);

RecetteModel _depot({String statut = 'a_recevoir'}) => _rec(
  id: 1,
  notes: 'Dépôt de garantie',
  echeance: DateTime(2026, 12, 1),
  statut: statut,
  montant: 450,
);

RecetteModel _loyer({String statut = 'a_recevoir'}) =>
    _rec(id: 2, echeance: DateTime(2026, 12, 1), statut: statut);

EtatDesLieuxModel _edl({String typeBail = 'location'}) => EtatDesLieuxModel(
  id: 1,
  proprietaireId: 'p',
  locataireId: 'loc-1',
  immeubleId: 1,
  chambreId: 10,
  typeBail: typeBail,
  typeEdl: 'entree',
  dateEtatLieux: DateTime(2026, 12, 1),
  situation: SituationEdl.finalise,
  locataireAccepte: true,
  createdAt: DateTime(2026, 11, 1),
  partie: typeBail == 'location' ? PartieEdl.commune : PartieEdl.privative,
  dateDebutBail: DateTime(2026, 12, 1),
  proprietaireSignatureUrl: 'doc:p',
  locataireSignatureUrl: 'doc:l',
  bailProprietaireSignatureUrl: 'doc:bp',
  bailLocataireSignatureUrl: 'doc:bl',
);

PostSignatureGuide _guide({
  String role = kRoleLocataire,
  DateTime? now,
  DateTime? debut,
  DateTime? edlDate,
  bool edlSigne = true,
  bool location = true,
  RecetteModel? depot,
  RecetteModel? loyer,
  Set<GuideKind> marques = const {},
}) => buildPostSignatureGuide(
  viewerRole: role,
  now: now ?? DateTime(2026, 11, 24),
  dateDebutBail: debut ?? DateTime(2026, 12, 1),
  dateEdlEntree: edlDate ?? DateTime(2026, 12, 1),
  edlEntreeSigne: edlSigne,
  bailLocation: location,
  depot: depot ?? _depot(),
  premierLoyer: loyer ?? _loyer(),
  marques: marques,
);

GuideItem _item(PostSignatureGuide g, GuideKind k) =>
    g.items.firstWhere((i) => i.kind == k);

void main() {
  group('J-… relatif', () {
    test('compare des dates, pas des instants', () {
      final d = DateTime(2026, 12, 1);
      expect(jLabel(d, DateTime(2026, 11, 24)), 'J-7');
      expect(jLabel(d, DateTime(2026, 12, 1, 23, 59)), 'J-0');
      expect(jLabel(d, DateTime(2026, 11, 30, 23, 59)), 'J-1');
      expect(jLabel(d, DateTime(2026, 12, 4)), 'J+3');
    });

    test('passage de mois/année et de changement d’heure', () {
      expect(jLabel(DateTime(2027, 1, 3), DateTime(2026, 12, 30)), 'J-4');
      // Dimanche 25/10/2026 : fin de l'heure d'été — toujours 1 jour calendaire.
      expect(jLabel(DateTime(2026, 10, 26), DateTime(2026, 10, 25)), 'J-1');
    });
  });

  group('items et échéances', () {
    test('locataire en bail location : les 7 items, triés par échéance', () {
      final g = _guide();
      expect(g.items.map((i) => i.kind).toSet(), GuideKind.values.toSet());
      final dates = g.items.map((i) => i.echeance).whereType<DateTime>().toList();
      expect(dates, [...dates]..sort());
      // adresse = début + 30 j ; dernière.
      expect(g.items.last.kind, GuideKind.adresse);
      expect(_item(g, GuideKind.adresse).echeance, DateTime(2026, 12, 31));
    });

    test('colocation individuelle : pas d’item « contrats »', () {
      final g = _guide(location: false);
      expect(g.items.any((i) => i.kind == GuideKind.contrats), isFalse);
    });

    test('délais relatifs et urgence', () {
      final g = _guide(now: DateTime(2026, 11, 24));
      final depot = _item(g, GuideKind.depot);
      expect(depot.relatif, 'J-7');
      expect(depot.urgence, GuideUrgence.proche);
      expect(depot.echeance, DateTime(2026, 12, 1));

      final tard = _guide(now: DateTime(2026, 11, 10));
      expect(_item(tard, GuideKind.depot).urgence, GuideUrgence.plusTard);

      final retard = _guide(now: DateTime(2026, 12, 4));
      expect(_item(retard, GuideKind.depot).relatif, 'J+3');
      expect(_item(retard, GuideKind.depot).urgence, GuideUrgence.retard);
    });

    test('dépôt avec acompte : « reçu X € · reste Y € », pas encore fait', () {
      final partiel = _rec(
        id: 1,
        notes: 'Dépôt de garantie',
        echeance: DateTime(2026, 12, 1),
        montant: 450,
        montantRecu: 200,
      );
      for (final role in [kRoleLocataire, kRoleProprietaire]) {
        final d = _item(_guide(role: role, depot: partiel), GuideKind.depot);
        expect(d.fait, isFalse, reason: role);
        expect(d.detail, contains('reçu 200 € · reste 250 €'), reason: role);
        expect(d.detail, contains('450 €'), reason: role);
      }
      // Sans acompte : aucune mention.
      expect(
        _item(_guide(), GuideKind.depot).detail,
        isNot(contains('reçu')),
      );
      // Entièrement reçu : fait, et pas de ligne « reste ».
      final recu = _item(_guide(depot: _depot(statut: 'recu')), GuideKind.depot);
      expect(recu.fait, isTrue);
      expect(recu.detail, isNot(contains('reste')));
    });

    test('dépôt : fait (déduit) quand reçu ; omis s’il n’y en a pas', () {
      final recu = _guide(depot: _depot(statut: 'recu'));
      final d = _item(recu, GuideKind.depot);
      expect(d.fait, isTrue);
      expect(d.deduit, isTrue);
      expect(d.relatif, isNull);

      final sans = buildPostSignatureGuide(
        viewerRole: kRoleLocataire,
        now: DateTime(2026, 11, 24),
        dateDebutBail: DateTime(2026, 12, 1),
        premierLoyer: _loyer(),
      );
      expect(sans.items.any((i) => i.kind == GuideKind.depot), isFalse);
    });

    test('clés : faites seulement si EDL signé ET date atteinte', () {
      // Date future : pas encore.
      expect(
        _item(_guide(now: DateTime(2026, 11, 24)), GuideKind.cles).fait,
        isFalse,
      );
      // Le jour J, EDL signé → fait.
      expect(
        _item(_guide(now: DateTime(2026, 12, 1)), GuideKind.cles).fait,
        isTrue,
      );
      // Date passée mais EDL non signé → à faire.
      expect(
        _item(
          _guide(now: DateTime(2026, 12, 5), edlSigne: false),
          GuideKind.cles,
        ).fait,
        isFalse,
      );
    });

    test('quittance : faite quand le 1er loyer est payé', () {
      expect(_item(_guide(), GuideKind.quittance).fait, isFalse);
      final g = _guide(loyer: _loyer(statut: 'recu'));
      expect(_item(g, GuideKind.quittance).fait, isTrue);
      expect(_item(g, GuideKind.quittance).deduit, isTrue);
    });

    test('marques manuelles : assurance/APL/adresse (non déduits)', () {
      final g = _guide(marques: {GuideKind.assurance});
      final a = _item(g, GuideKind.assurance);
      expect(a.fait, isTrue);
      expect(a.deduit, isFalse);
      expect(_item(g, GuideKind.aideLogement).fait, isFalse);
    });

    test('sans date de début de bail : items sans J-…, pas de crash', () {
      final g = buildPostSignatureGuide(
        viewerRole: kRoleLocataire,
        now: DateTime(2026, 11, 24),
        depot: _depot(),
      );
      // Dépôt : repli sur l'échéance de la recette.
      expect(_item(g, GuideKind.depot).echeance, DateTime(2026, 12, 1));
      expect(_item(g, GuideKind.aideLogement).relatif, isNull);
      expect(_item(g, GuideKind.adresse).echeance, isNull);
    });
  });

  group('texte neutre', () {
    test('APL : renvoie à caf.fr sans promettre d’éligibilité', () {
      final apl = _item(_guide(), GuideKind.aideLogement);
      expect(apl.detail, contains('caf.fr'));
      expect(apl.detail, contains('ne préjuge pas'));
      expect(apl.infoUrl, 'https://www.caf.fr');
      expect(apl.detail.toLowerCase(), isNot(contains('vous avez droit')));
    });

    test('adresse : service-public.fr « Changer d\'adresse »', () {
      final a = _item(_guide(), GuideKind.adresse);
      expect(a.infoLabel, contains("Changer d'adresse"));
      expect(a.infoUrl, startsWith('https://www.service-public.fr'));
    });
  });

  group('visibilité (disparaît quand tout est fait / périmé)', () {
    test('visible tant qu’il reste quelque chose', () {
      expect(_guide().visible, isTrue);
    });

    test('tout fait → invisible', () {
      final g = _guide(
        now: DateTime(2026, 12, 20),
        depot: _depot(statut: 'recu'),
        loyer: _loyer(statut: 'recu'),
        marques: {
          GuideKind.assurance,
          GuideKind.contrats,
          GuideKind.aideLogement,
          GuideKind.adresse,
        },
      );
      expect(g.toutFait, isTrue);
      expect(g.visible, isFalse);
    });

    test('périmé (> 60 jours après la date clé) → invisible même non coché',
        () {
      final limite = _guide(now: DateTime(2027, 1, 30)); // 60 j après le 01/12
      expect(limite.expire, isFalse);
      expect(limite.visible, isTrue);
      final apres = _guide(now: DateTime(2027, 1, 31)); // 61 j
      expect(apres.expire, isTrue);
      expect(apres.visible, isFalse);
    });
  });

  group('version propriétaire « Suivi »', () {
    test('4 items max, formulés pour le bailleur', () {
      final g = _guide(role: kRoleProprietaire);
      expect(
        g.items.map((i) => i.kind).toSet(),
        {
          GuideKind.depot,
          GuideKind.assurance,
          GuideKind.cles,
          GuideKind.quittance,
        },
      );
      expect(_item(g, GuideKind.depot).title, 'Dépôt de garantie à recevoir');
      expect(_item(g, GuideKind.quittance).title, 'Première quittance à émettre');
    });

    test('1er loyer reçu : « Première quittance disponible » (fait déduit)', () {
      final g = _guide(role: kRoleProprietaire, loyer: _loyer(statut: 'recu'));
      final q = _item(g, GuideKind.quittance);
      expect(q.title, 'Première quittance disponible');
      expect(q.fait, isTrue);
      expect(q.deduit, isTrue);
      // Côté locataire le libellé ne change pas.
      expect(
        _item(
          _guide(loyer: _loyer(statut: 'recu')),
          GuideKind.quittance,
        ).title,
        'Première quittance de loyer',
      );
    });
  });

  group('guideFromEdl / guideApplies', () {
    test('sélectionne dépôt et 1er loyer de CE bail', () {
      final g = guideFromEdl(
        edl: _edl(),
        recettes: [
          _depot(),
          _loyer(),
          _rec(id: 9, edlId: 99, notes: 'Dépôt de garantie'), // autre bail
          _rec(id: 8, edlId: 1, notes: 'Remboursement', echeance: DateTime(2026, 11, 1)),
        ],
        viewerRole: kRoleLocataire,
        now: DateTime(2026, 11, 24),
      );
      expect(_item(g, GuideKind.depot).detail, contains('450 €'));
      expect(g.items.any((i) => i.kind == GuideKind.quittance), isTrue);
      // L'EDL est signé mais sa date (01/12) n'est pas atteinte.
      expect(_item(g, GuideKind.cles).fait, isFalse);
    });

    test('guideApplies : bail signé des deux, entrée, non résilié', () {
      expect(guideApplies(_edl()), isTrue);
      final nonSigne = EtatDesLieuxModel(
        id: 2,
        proprietaireId: 'p',
        immeubleId: 1,
        typeBail: 'location',
        typeEdl: 'entree',
        dateEtatLieux: DateTime(2026, 12, 1),
        situation: SituationEdl.finalise,
        createdAt: DateTime(2026, 11, 1),
        partie: PartieEdl.commune,
      );
      expect(guideApplies(nonSigne), isFalse);
    });
  });

  group('péremption et sélection des cartes', () {
    EtatDesLieuxModel contrat(
      int id, {
      DateTime? debut,
      DateTime? signeLe,
      DateTime? dateEdl,
    }) => EtatDesLieuxModel(
      id: id,
      proprietaireId: 'p',
      locataireId: 'loc-$id',
      immeubleId: 1,
      chambreId: id,
      typeBail: 'location',
      typeEdl: 'entree',
      dateEtatLieux: dateEdl ?? DateTime(2026, 12, 1),
      situation: SituationEdl.finalise,
      locataireAccepte: true,
      createdAt: DateTime(2026, 11, 1),
      partie: PartieEdl.commune,
      dateDebutBail: debut,
      proprietaireSignatureUrl: 'doc:p',
      locataireSignatureUrl: 'doc:l',
      bailProprietaireSignatureUrl: 'doc:bp',
      bailLocataireSignatureUrl: 'doc:bl',
      bailProprietaireSignedAt: signeLe,
      bailLocataireSignedAt: signeLe,
    );

    test('contrat ancien sans aucune date de bail ni recette : périme sur la '
        'date de signature / de l’EDL', () {
      final ancien = contrat(
        1,
        signeLe: DateTime(2026, 1, 10),
        dateEdl: DateTime(2026, 1, 10),
      );
      final g = guideFromEdl(
        edl: ancien,
        recettes: const [],
        viewerRole: kRoleProprietaire,
        now: DateTime(2026, 11, 24),
      );
      expect(g.expire, isTrue);
      expect(g.visible, isFalse);
      // Récent : même absence de dates de bail, mais pas périmé.
      final recent = contrat(2, signeLe: DateTime(2026, 11, 20), dateEdl: DateTime(2026, 11, 20));
      expect(
        guideFromEdl(
          edl: recent,
          recettes: const [],
          viewerRole: kRoleProprietaire,
          now: DateTime(2026, 11, 24),
        ).expire,
        isFalse,
      );
    });

    test('les périmés ne prennent pas de place : le récent passe avant le '
        'plafond', () {
      final now = DateTime(2026, 11, 24);
      final vieux = [
        for (var i = 1; i <= 3; i++)
          contrat(
            i,
            debut: DateTime(2026, 1, i),
            signeLe: DateTime(2026, 1, i),
            dateEdl: DateTime(2026, 1, i),
          ),
      ];
      final recent = contrat(
        9,
        debut: DateTime(2026, 12, 1),
        signeLe: DateTime(2026, 11, 20),
      );
      final c = guideCandidates(
        edls: [...vieux, recent],
        recettes: const [],
        viewerRole: kRoleProprietaire,
        now: now,
      );
      expect(c.map((e) => e.id), [9]);
      expect(c.take(3).first.id, 9);
    });

    test('tri : bail signé le plus récemment en premier', () {
      final now = DateTime(2026, 11, 24);
      final a = contrat(1, debut: DateTime(2026, 12, 1), signeLe: DateTime(2026, 11, 10));
      final b = contrat(2, debut: DateTime(2026, 12, 1), signeLe: DateTime(2026, 11, 22));
      final c = guideCandidates(
        edls: [a, b],
        recettes: const [],
        viewerRole: kRoleLocataire,
        now: now,
      );
      expect(c.map((e) => e.id), [2, 1]);
    });
  });

  group('GuideProgressStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('aller-retour, isolé par rôle et par EDL', () async {
      await GuideProgressStore.save(
        kRoleLocataire,
        1,
        {GuideKind.assurance, GuideKind.adresse},
      );
      expect(
        await GuideProgressStore.load(kRoleLocataire, 1),
        {GuideKind.assurance, GuideKind.adresse},
      );
      expect(await GuideProgressStore.load(kRoleProprietaire, 1), isEmpty);
      expect(await GuideProgressStore.load(kRoleLocataire, 2), isEmpty);
    });
  });
}
