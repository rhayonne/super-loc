import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/presentation/widgets/edl_parcours_badge.dart';

EtatDesLieuxModel _edl({
  SituationEdl situation = SituationEdl.finalise,
  bool accepte = true,
  bool bailProprio = false,
  bool bailLocataire = false,
  DateTime? conge,
  String typeEdl = 'entree',
}) => EtatDesLieuxModel(
  id: 1,
  proprietaireId: 'p',
  immeubleId: 1,
  typeBail: 'location',
  typeEdl: typeEdl,
  dateEtatLieux: DateTime(2026, 11, 1),
  situation: situation,
  locataireAccepte: accepte,
  createdAt: DateTime(2026, 11, 1),
  partie: PartieEdl.commune,
  bailCongeDate: conge,
  bailProprietaireSignatureUrl: bailProprio ? 'doc:p.png' : null,
  bailLocataireSignatureUrl: bailLocataire ? 'doc:l.png' : null,
);

void main() {
  group('edlParcoursInfo', () {
    test('EDL pas finalisé → situation', () {
      expect(
        edlParcoursInfo(_edl(situation: SituationEdl.enCours)).kind,
        EdlParcoursKind.situation,
      );
    });

    test('finalisé non accepté → « État des lieux à signer » (libellé unifié)', () {
      final i = edlParcoursInfo(_edl(accepte: false));
      expect(i.kind, EdlParcoursKind.aSigner);
      expect(i.label, kLabelEdlASigner);
      expect(i.label, 'État des lieux à signer');
      expect(i.tooltip, contains("Accepter et signer l'état des lieux"));
    });

    test('bail : sous-libellé lisible, infobulle complète', () {
      final both = edlParcoursInfo(_edl());
      expect(both.label, 'Bail à signer');
      expect(both.subLabel, 'par le bailleur et le locataire');
      expect(both.tooltip, contains('le bailleur et le locataire'));

      final proprio = edlParcoursInfo(_edl(bailLocataire: true));
      expect(proprio.subLabel, 'par le bailleur');

      final loc = edlParcoursInfo(_edl(bailProprio: true));
      expect(loc.subLabel, 'par le locataire');
      expect(loc.tooltip, contains('le locataire'));
    });

    test('spectateur ayant déjà signé : « En attente de la signature de… »', () {
      // Le locataire a signé, pas le bailleur.
      final loc = edlParcoursInfo(_edl(bailLocataire: true),
          viewerRole: 'locataire');
      expect(loc.kind, EdlParcoursKind.enAttente);
      expect(loc.label, 'En attente de la signature du propriétaire');
      expect(loc.label, isNot(contains('Bail à signer')));

      // Symétrique : le bailleur a signé, pas le locataire.
      final prop = edlParcoursInfo(_edl(bailProprio: true),
          viewerRole: 'proprietaire');
      expect(prop.kind, EdlParcoursKind.enAttente);
      expect(prop.label, 'En attente de la signature du locataire');
    });

    test('spectateur n\'ayant PAS signé : reste « Bail à signer »', () {
      // Le bailleur a signé, le locataire (spectateur) doit encore signer.
      final loc = edlParcoursInfo(_edl(bailProprio: true),
          viewerRole: 'locataire');
      expect(loc.label, 'Bail à signer');
      expect(loc.subLabel, 'par le locataire');
      // Personne n'a signé.
      expect(edlParcoursInfo(_edl(), viewerRole: 'locataire').label,
          'Bail à signer');
    });

    test('vue neutre (sans rôle) : comportement historique', () {
      final i = edlParcoursInfo(_edl(bailLocataire: true));
      expect(i.label, 'Bail à signer');
      expect(i.subLabel, 'par le bailleur');
    });

    test('bail signé par les deux → « Bail signé »', () {
      final i = edlParcoursInfo(_edl(bailProprio: true, bailLocataire: true));
      expect(i.kind, EdlParcoursKind.signe);
      expect(i.label, 'Bail signé');
      expect(i.subLabel, isNull);
    });

    test('bail résilié prime', () {
      final i = edlParcoursInfo(_edl(conge: DateTime(2026, 12, 1)));
      expect(i.kind, EdlParcoursKind.resilie);
    });

    test('sortie finalisée signée → situation (pas de bail)', () {
      expect(
        edlParcoursInfo(_edl(typeEdl: 'sortie')).kind,
        EdlParcoursKind.situation,
      );
    });
  });

  group('edlBailActionLabel', () {
    test('bailleur n\'a pas signé → « Signer le bail »', () {
      expect(edlBailActionLabel(_edl()), 'Signer le bail');
      expect(
        edlBailActionLabel(_edl(bailLocataire: true)),
        'Signer le bail',
      );
    });

    test('bailleur a signé → « Consulter le bail »', () {
      expect(edlBailActionLabel(_edl(bailProprio: true)), 'Consulter le bail');
      expect(
        edlBailActionLabel(_edl(bailProprio: true, bailLocataire: true)),
        'Consulter le bail',
      );
    });
  });

  group('bailActionLabelFor (libellé selon qui regarde)', () {
    test('locataire : « Signer le bail » tant qu\'il n\'a pas signé', () {
      expect(bailActionLabelFor(_edl(), viewerRole: 'locataire'), 'Signer le bail');
      // Le bailleur a signé mais pas lui → il doit encore signer.
      expect(
        bailActionLabelFor(_edl(bailProprio: true), viewerRole: 'locataire'),
        'Signer le bail',
      );
    });

    test('locataire ayant signé → « Consulter le bail »', () {
      expect(
        bailActionLabelFor(_edl(bailLocataire: true), viewerRole: 'locataire'),
        'Consulter le bail',
      );
    });

    test('bailleur ayant signé → « Consulter le bail » (le locataire peut manquer)', () {
      expect(
        bailActionLabelFor(_edl(bailProprio: true), viewerRole: 'proprietaire'),
        'Consulter le bail',
      );
    });
  });

  testWidgets('EdlParcoursBadge (locataire ayant signé) : pas de « Bail à signer »',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EdlParcoursBadge(
            edl: _edl(bailLocataire: true), viewerRole: 'locataire'),
      ),
    ));
    expect(find.text('En attente de la signature du propriétaire'),
        findsOneWidget);
    expect(find.text('Bail à signer'), findsNothing);
  });
}
