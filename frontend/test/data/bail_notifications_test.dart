import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/bail_notifications.dart';
import 'package:habitafrance/data/models/notification_model.dart';

void main() {
  group('bailBienLabel', () {
    test('joint immeuble et chambre, ignore les vides', () {
      expect(
        bailBienLabel('Résidence Les Tilleuls', 'Chambre Rue'),
        'Résidence Les Tilleuls · Chambre Rue',
      );
      expect(bailBienLabel('Résidence Les Tilleuls', null), 'Résidence Les Tilleuls');
      expect(bailBienLabel('  ', ' Chambre Rue '), 'Chambre Rue');
      expect(bailBienLabel(null, null), '');
    });
  });

  group('bailASignerContent', () {
    test('nomme le signataire et le bien', () {
      final c = bailASignerContent(
        signerRole: 'proprietaire',
        signerName: 'Camille Dubois',
        bien: 'Résidence Les Tilleuls · Chambre Jardin',
      );
      expect(c.title, 'Bail à signer');
      expect(c.body, contains('Camille Dubois a signé le bail de Résidence'));
      expect(c.body, contains('votre signature'));
    });

    test('sans nom : repli selon le rôle du signataire', () {
      expect(
        bailASignerContent(signerRole: 'locataire').body,
        startsWith('Votre locataire a signé le bail.'),
      );
      expect(
        bailASignerContent(signerRole: 'proprietaire', signerName: '  ').body,
        startsWith('Votre bailleur a signé le bail.'),
      );
    });
  });

  group('bailSigneContent', () {
    test('avec et sans nom', () {
      expect(
        bailSigneContent(signerName: 'Lucas Martin', bien: 'X · Y').body,
        'Lucas Martin vient de signer : le bail de X · Y est signé par les deux parties.',
      );
      expect(
        bailSigneContent().body,
        contains('La dernière signature vient d\'être apposée'),
      );
    });
  });

  group('bailSignatureOutcome', () {
    test('l\'autre partie doit encore signer', () {
      final o = bailSignatureOutcome(fullySigned: false, otherName: 'Lucas Martin');
      expect(o.title, 'Signature enregistrée');
      expect(o.message, startsWith('Lucas Martin doit encore signer le bail.'));
      expect(o.fullySigned, isFalse);
      expect(o.offerFinances, isFalse);
    });

    test('nom inconnu → « L\'autre partie »', () {
      final o = bailSignatureOutcome(fullySigned: false);
      expect(o.message, startsWith('L\'autre partie doit encore signer'));
    });

    test('signé des deux côtés : dépôt + N loyers, bouton Finances', () {
      final o = bailSignatureOutcome(fullySigned: true, loyers: 12, depot: true);
      expect(o.title, 'Bail signé par les deux parties');
      expect(
        o.message,
        'Bail signé par les deux parties : dépôt de garantie + 12 loyers créés. '
        'Retrouvez les échéances dans Finances.',
      );
      expect(o.echeancesCreated, isTrue);
      expect(o.offerFinances, isTrue);
    });

    test('singulier, sans dépôt, dépôt seul', () {
      expect(
        bailSignatureOutcome(fullySigned: true, loyers: 1, depot: true).message,
        contains('dépôt de garantie + 1 loyer créé'),
      );
      expect(
        bailSignatureOutcome(fullySigned: true, loyers: 3).message,
        contains('3 loyers créés'),
      );
      expect(
        bailSignatureOutcome(fullySigned: true, depot: true).message,
        contains('dépôt de garantie créé'),
      );
    });

    test('signé mais aucune échéance : on le dit, pas de bouton Finances', () {
      final o = bailSignatureOutcome(fullySigned: true);
      expect(o.fullySigned, isTrue);
      expect(o.echeancesCreated, isFalse);
      expect(o.offerFinances, isFalse);
      expect(o.message, contains('n\'ont pas pu être créées'));
    });
  });

  group('bailNotifTarget', () {
    test('route les types du bail', () {
      expect(bailNotifTarget('bail_a_signer'), BailNotifTarget.edl);
      expect(bailNotifTarget('bail_signe'), BailNotifTarget.edl);
      expect(bailNotifTarget('echeances_creees'), BailNotifTarget.finances);
      expect(bailNotifTarget('nouvelle_demande'), BailNotifTarget.none);
      expect(bailNotifTarget('edl_a_signer'), BailNotifTarget.none);
    });
  });

  group('bailNotifTarget — W4-16', () {
    test('« Votre quittance … est disponible » ouvre Finances', () {
      expect(bailNotifTarget('quittance_disponible'), BailNotifTarget.finances);
    });
    test('« Nouvelle réserve » (edl_addition) mène aux états des lieux', () {
      expect(bailNotifTarget('edl_addition'), BailNotifTarget.edl);
    });
    test('type inconnu / vide → aucune destination', () {
      expect(bailNotifTarget('admin_message'), BailNotifTarget.none);
      expect(bailNotifTarget(''), BailNotifTarget.none);
    });
  });

  group('bailNotifTarget — W4-4 (relances automatiques)', () {
    test('rappel et retard d\'échéance ouvrent Finances', () {
      expect(bailNotifTarget('echeance_rappel'), BailNotifTarget.finances);
      expect(bailNotifTarget('echeance_en_retard'), BailNotifTarget.finances);
    });
  });

  group('NotificationModel.demandeId', () {
    Map<String, dynamic> row({Object? demandeId}) => {
      'id': 1,
      'proprietaire_id': 'p',
      'type': 'nouvelle_demande',
      'title': 'Nouvelle demande de contact — Lucas Martin',
      'created_at': '2026-11-16T10:00:00+00:00',
      'demande_id': demandeId,
    };

    test('lu depuis la colonne demande_id', () {
      expect(NotificationModel.fromMap(row(demandeId: 7)).demandeId, 7);
    });
    test('absent → null (autres types / anciennes lignes)', () {
      expect(NotificationModel.fromMap(row()).demandeId, isNull);
    });
  });
}
