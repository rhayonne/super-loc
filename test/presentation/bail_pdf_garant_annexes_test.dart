import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/edl_readiness.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/garant.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/presentation/users/proprietaires/acte_caution_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/presentation/widgets/bail_avertissements_banner.dart';

// Tickets W2-4 (caution : montant, durée, acte séparé) et W2-5 (DPE, annexes,
// restitution du dépôt). Helpers purs : aucun réseau, aucune police Google.

const _nb = ' ';

GarantModel _garant({
  String typeGarant = 'physique',
  String typeCaution = 'solidaire',
  String locataireId = 'uid-lucas',
}) =>
    GarantModel(
      id: 7,
      locataireId: locataireId,
      typeGarant: typeGarant,
      typeCaution: typeCaution,
      isActive: true,
      nom: 'Martin',
      prenom: 'Marc',
      adresse: '8 rue des Lilas',
      codePostal: '14000',
      ville: 'Caen',
      raisonSociale: typeGarant == 'morale' ? 'Martin SARL' : null,
      representantLegal: typeGarant == 'morale' ? 'Anne Martin' : null,
      createdAt: DateTime(2026, 1, 1),
    );

BailPdfData _bail({
  double? loyer = 450,
  String? dpe,
  String? irl,
  List<GarantModel>? garants,
}) {
  final edl = EtatDesLieuxModel(
    id: 42,
    proprietaireId: 'uid-prop',
    immeubleId: 10,
    typeBail: 'location',
    typeEdl: 'entree',
    dateEtatLieux: DateTime(2026, 9, 1),
    situation: SituationEdl.finalise,
    createdAt: DateTime(2026, 8, 1),
    locataireId: 'uid-lucas',
    dureeBailMois: 12,
    dateDebutBail: DateTime(2026, 9, 1),
  );
  return BailPdfData(
    edl: edl,
    immeuble: ImmeublesModel(
      id: 10,
      name: 'Résidence Test',
      address: '1 rue A 14000 Caen',
      codePostal: '14000',
      city: 'Caen',
      prixLoyer: loyer,
      dpeClasse: dpe,
      irlReference: irl,
    ),
    chambre: null,
    bailleur: const BailUserInfo(id: 'uid-prop', fullName: 'Camille Dubois'),
    preneurs: const [BailUserInfo(id: 'uid-lucas', fullName: 'Lucas Petit')],
    preneurDetails: const [],
    immeubleCharges: const [],
    chambreCharges: const [],
    garants: garants ?? [_garant()],
    bailType: BailType.locationNonMeuble,
  );
}

void main() {
  group('montantEnLettres', () {
    final cas = <num, String>{
      0: 'zéro euro',
      1: 'un euro',
      2: 'deux euros',
      16: 'seize euros',
      17: 'dix-sept euros',
      20: 'vingt euros',
      21: 'vingt et un euros',
      22: 'vingt-deux euros',
      31: 'trente et un euros',
      61: 'soixante et un euros',
      70: 'soixante-dix euros',
      71: 'soixante et onze euros',
      72: 'soixante-douze euros',
      80: 'quatre-vingts euros',
      81: 'quatre-vingt-un euros',
      90: 'quatre-vingt-dix euros',
      91: 'quatre-vingt-onze euros',
      99: 'quatre-vingt-dix-neuf euros',
      100: 'cent euros',
      101: 'cent un euros',
      180: 'cent quatre-vingts euros',
      200: 'deux cents euros',
      201: 'deux cent un euros',
      280: 'deux cent quatre-vingts euros',
      1000: 'mille euros',
      1001: 'mille un euros',
      1200: 'mille deux cents euros',
      1500: 'mille cinq cents euros',
      2000: 'deux mille euros',
      5460: 'cinq mille quatre cent soixante euros',
      6120: 'six mille cent vingt euros',
      10000: 'dix mille euros',
      21000: 'vingt et un mille euros',
      // « s » final de vingt/cent supprimé devant « mille ».
      80000: 'quatre-vingt mille euros',
      200000: 'deux cent mille euros',
      280000: 'deux cent quatre-vingt mille euros',
      1000000: "un million d'euros",
      2000000: "deux millions d'euros",
      1000001: 'un million un euros',
      200000000: "deux cents millions d'euros",
      420.5: 'quatre cent vingt euros et cinquante centimes',
      1.01: 'un euro et un centime',
      21.21: 'vingt et un euros et vingt et un centimes',
      0.5: 'cinquante centimes',
      0.01: 'un centime',
    };
    cas.forEach((v, attendu) {
      test('$v → $attendu', () => expect(montantEnLettres(v), attendu));
    });

    test('pas d\'erreur de flottant (centimes arrondis)', () {
      expect(montantEnLettres(0.1 + 0.2), 'trente centimes');
      expect(montantEnLettres(19.99), 'dix-neuf euros et quatre-vingt-dix-neuf centimes');
    });

    test('montant négatif ou non fini : ArgumentError', () {
      expect(() => montantEnLettres(-1), throwsArgumentError);
      expect(() => montantEnLettres(double.nan), throwsArgumentError);
    });
  });

  group('montantEnChiffres', () {
    test('espaces insécables, 2 décimales, virgule', () {
      expect(montantEnChiffres(6120), '6${_nb}120,00$_nb€');
      expect(montantEnChiffres(420.5), '420,50$_nb€');
      expect(montantEnChiffres(1234567.89), '1${_nb}234${_nb}567,89$_nb€');
      expect(montantEnChiffres(0), '0,00$_nb€');
    });
  });

  group('montantCautionDefaut / ligne de l\'article 4.5', () {
    test('(loyer + charges) × durée', () {
      expect(montantCautionDefaut(loyer: 450, charges: 60, dureeMois: 12), 6120);
      expect(montantCautionDefaut(loyer: 420.5, charges: 0, dureeMois: 3), 1261.5);
    });

    test('loyer inconnu / durée nulle : null (on ne devine pas)', () {
      expect(montantCautionDefaut(loyer: null, charges: 10, dureeMois: 12), isNull);
      expect(montantCautionDefaut(loyer: 0, charges: 10, dureeMois: 12), isNull);
      expect(montantCautionDefaut(loyer: 450, charges: 0, dureeMois: 0), isNull);
    });

    test('ligne : chiffres ET lettres, durée, « à valider par les parties »', () {
      final l = garantEngagementLine(montant: 6120, dureeMois: 12);
      expect(l, contains('Montant maximal de l\'engagement : 6${_nb}120,00$_nb€'));
      expect(l, contains('(en lettres : six mille cent vingt euros)'));
      expect(
        l,
        contains('durée : 12 mois à compter de la prise d\'effet du bail '
            '(puis jusqu\'à la fin de l\'éventuel renouvellement)'),
      );
      expect(l, contains('à valider par les parties'));
    });

    test('sans montant : à compléter, pas de chiffre inventé', () {
      final l = garantEngagementLine(montant: null, dureeMois: 36);
      expect(l, contains('à compléter par les parties'));
      expect(l, contains('36 mois'));
      expect(l, isNot(contains('€')));
      expect(l, isNot(contains('valider')));
    });

    test('intro : acte séparé, sans prétendre qu\'il est déjà signé', () {
      expect(
        kCautionnementIntro,
        contains('Un acte de cautionnement séparé, signé de la main du garant, '
            'est annexé au présent bail.'),
      );
      expect(kCautionnementIntro, isNot(contains('dont les actes sont annexés')));
      expect(kCautionnementIntro, isNot(contains('a été signé')));
    });
  });

  group('acte de cautionnement — Marc Martin (garant de Lucas)', () {
    // Fixture : loyer 450 €, aucune charge fixe, 12 mois → 5 400 €.
    final a = ActeCautionData.fromBail(_bail(irl: 'T2 2026'), _garant());

    test('locataire cautionné retrouvé par Garants.locataire_id', () {
      expect(a.locataireNom, 'Lucas Petit');
      expect(a.bailleurNom, 'Camille Dubois');
      expect(a.dureeMois, 12);
      expect(a.montant, 5400);
    });

    test('mention manuscrite : montant en lettres + chiffres, durée, solidaire',
        () {
      final m = a.mentionManuscrite;
      expect(m, startsWith('Je me porte caution solidaire de Lucas Petit'));
      expect(
        m,
        contains('dans la limite de la somme de cinq mille quatre cents euros '
            '(5${_nb}400,00$_nb€)'),
      );
      expect(m, contains('pour la durée de 12 mois à compter de la prise d\'effet '
          'du bail (01/09/2026), puis jusqu\'à la fin de l\'éventuel renouvellement'));
      expect(m, contains('Loyer mensuel de 450,00$_nb€ hors charges'));
      expect(m, contains('révisable annuellement selon l\'IRL (référence : T2 2026)'));
      expect(m, contains('nature et de l\'étendue'));
    });

    test('clause de solidarité et remise du bail', () {
      expect(a.clauseSolidarite, contains('s\'engage solidairement'));
      expect(a.clauseSolidarite, contains('renonce aux bénéfices de discussion et de division'));
      expect(a.rappelRemiseBail, contains('exemplaire du contrat de location'));
      expect(a.rappelRemiseBail, contains('22-1'));
      expect(a.consigneManuscrite, 'Mention à écrire de la main du garant :');
    });

    test('caution simple : jamais « solidaire »', () {
      final s = ActeCautionData.fromBail(_bail(), _garant(typeCaution: 'simple'));
      expect(s.mentionManuscrite, startsWith('Je me porte caution simple de'));
      expect(s.mentionManuscrite, isNot(contains('solidaire')));
      expect(s.clauseSolidarite, startsWith('Cautionnement simple'));
      expect(s.clauseSolidarite, contains('conserve les bénéfices'));
    });

    test('sans clause IRL : « sans clause de révision »', () {
      final s = ActeCautionData.fromBail(_bail(), _garant());
      expect(s.loyerEtRevision, contains('sans clause de révision'));
    });

    test('loyer inconnu : montant à compléter (pas de montant inventé)', () {
      final s = ActeCautionData.fromBail(_bail(loyer: null), _garant());
      expect(s.montant, isNull);
      expect(s.mentionManuscrite, contains('…………… euros'));
      expect(s.mentionManuscrite, contains('Loyer à compléter'));
    });

    test('garant personne morale : consigne adaptée (représentant légal)', () {
      final s = ActeCautionData.fromBail(_bail(), _garant(typeGarant: 'morale'));
      expect(s.isMorale, isTrue);
      expect(s.consigneManuscrite, contains('personnes physiques'));
      expect(s.consigneManuscrite, contains('Anne Martin'));
    });

    test('locataire du garant introuvable : repli sur le premier preneur', () {
      final s = ActeCautionData.fromBail(
          _bail(), _garant(locataireId: 'autre-uid'));
      expect(s.locataireNom, 'Lucas Petit');
    });
  });

  group('article 2 — classe DPE', () {
    test('renseignée : la classe ; sinon « Non renseigné »', () {
      expect(dpeLabel('D'), 'D');
      expect(dpeLabel(' E '), 'E');
      expect(dpeLabel(null), 'Non renseigné');
      expect(dpeLabel('  '), 'Non renseigné');
    });
  });

  group('article 9.1 — annexes', () {
    test('DPE renseigné + garant + meublé : liste réelle, formule « à remettre »',
        () {
      final p = annexesParagraphs(dpeClasse: 'C', meuble: true, hasGarants: true);
      expect(
        p.first,
        'Annexes à remettre au locataire à la signature : le diagnostic de '
        'performance énergétique (DPE) — classe C ; l\'état des lieux d\'entrée '
        'et l\'inventaire du mobilier ; l\'acte de cautionnement de chaque '
        'garant.',
      );
      expect(p.first, isNot(contains('Sont annexés')));
    });

    test('sans DPE ni garant, non meublé : ni DPE ni acte listés', () {
      final p = annexesParagraphs(dpeClasse: null, meuble: false, hasGarants: false);
      expect(p.first,
          'Annexes à remettre au locataire à la signature : l\'état des lieux d\'entrée.');
      expect(p.first, isNot(contains('DPE')));
      expect(p.first, isNot(contains('cautionnement')));
    });

    test('notice d\'information : remise mentionnée, rien de prétendument joint',
        () {
      final t = annexesParagraphs(dpeClasse: null, meuble: false, hasGarants: false)[1];
      expect(t, contains('notice d\'information'));
      expect(t, contains('remis au locataire par le bailleur à la signature'));
      expect(t, contains('ne sont pas reproduits dans le présent document'));
      expect(t, isNot(contains('sont annexés')));
    });
  });

  group('article 4.4 — restitution du dépôt', () {
    test('1 mois si EDL de sortie conforme, 2 mois sinon', () {
      final t = depotRestitutionSentence();
      expect(t, contains('délai maximal d\'un mois si l\'état des lieux de sortie '
          'est conforme'));
      expect(t, contains('de deux mois sinon'));
      expect(t, contains('article 22 de la loi du 6 juillet 1989'));
      expect(t, isNot(contains('2 mois')));
    });

    test('sans intérêt + majoration de 10 % en cas de retard (art. 22)', () {
      final t = depotRestitutionSentence();
      expect(t, contains('ne porte pas intérêt'));
      expect(t, contains('majoré d\'une somme égale à 10 % du loyer mensuel'));
    });
  });

  group('article 6 — mentions de résiliation (loi 1989, art. 15 et 24)', () {
    test('la clause résolutoire annonce six semaines, plus « deux mois »', () {
      // Garde-fou textuel : le délai est vérifié dans le source du builder
      // (le PDF lui-même n'est pas décodé ici).
      final src = File('lib/presentation/users/proprietaires/bail_pdf_builder.dart')
          .readAsStringSync();
      expect(src, contains('six (6) semaines'));
      expect(src, isNot(contains('deux (2) mois')));
      expect(src, contains('acte de commissaire de justice'));
      expect(src, isNot(contains("signification d\\'huissier")));
    });
  });

  group('EdlReadiness — avertissement DPE non bloquant', () {
    test('DPE absent : un avertissement non bloquant, libellé attendu', () {
      for (final dpe in <String?>[null, '', '  ']) {
        final a = EdlReadiness.avertissements(dpeClasse: dpe);
        expect(a, hasLength(1));
        expect(a.single.label, "DPE de l'immeuble renseigné");
        expect(a.single.bloquant, isFalse);
        expect(a.single.detail, isNotNull);
      }
    });

    test('DPE présent : aucun avertissement', () {
      expect(EdlReadiness.avertissements(dpeClasse: 'D'), isEmpty);
    });

    test('missing() inchangé : le DPE n\'entre ni dans le badge ni dans le verrou',
        () {
      expect(
        EdlReadiness.missing(
          avenantWindowDays: 30,
          bailAvecGarant: true,
          garantsCount: 1,
          cautionMode: 'virement',
        ),
        isEmpty,
      );
      final tout = EdlReadiness.missing(
        avenantWindowDays: null,
        bailAvecGarant: null,
        garantsCount: 0,
        cautionMode: null,
      );
      expect(tout.map((r) => r.label), [
        "Fenêtre d'avenant",
        'Bail avec ou sans garant',
        'Mode de règlement de la caution',
      ]);
      expect(tout.every((r) => r.bloquant), isTrue);
      expect(
        EdlReadiness.missing(
          avenantWindowDays: 30,
          bailAvecGarant: true,
          garantsCount: 0,
          cautionMode: 'cheque',
        ).single.label,
        'Au moins un garant',
      );
    });

    test('texte du bandeau', () {
      final r = EdlReadiness.avertissements(dpeClasse: null).single;
      expect(BailAvertissementsBanner.messageFor(r),
          startsWith("À compléter — DPE de l'immeuble renseigné : "));
    });
  });
}
