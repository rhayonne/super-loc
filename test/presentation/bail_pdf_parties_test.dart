import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/utils/address_number.dart';

// Ticket W2-2 : adresse des parties du bail. Helpers purs, aucun réseau.
void main() {
  group('composePartyAddress', () {
    test('libellé BAN + CP + ville : pas de répétition (joinAddress)', () {
      expect(
        composePartyAddress(const PartyAddress(
          adresse: '24 Rue Saint-Pierre 14000 Caen',
          codePostal: '14000',
          ville: 'Caen',
        )),
        '24 Rue Saint-Pierre 14000 Caen',
      );
    });

    test('adresse seule + CP + ville saisis à part', () {
      expect(
        composePartyAddress(const PartyAddress(
          adresse: '5 place du Marché',
          codePostal: '76000',
          ville: 'Rouen',
        )),
        '5 place du Marché, 76000 Rouen',
      );
    });

    test('rien en base : repli sur l\'adresse du preneur de l\'EDL', () {
      expect(composePartyAddress(null, fallback: ' 3 rue X, Paris '),
          '3 rue X, Paris');
      expect(
        composePartyAddress(const PartyAddress(), fallback: '3 rue X'),
        '3 rue X',
      );
    });

    test('la base prime sur le repli', () {
      expect(
        composePartyAddress(const PartyAddress(adresse: '1 rue A 75001 Paris'),
            fallback: '9 rue B'),
        '1 rue A 75001 Paris',
      );
    });

    test('rien du tout / blancs : null', () {
      expect(composePartyAddress(null), isNull);
      expect(composePartyAddress(const PartyAddress(adresse: '  ')), isNull);
      expect(composePartyAddress(null, fallback: '  '), isNull);
    });
  });

  group('adresse affichée dans le PDF', () {
    test('renseignée : l\'adresse', () {
      const u = BailUserInfo(id: 'a', address: '1 rue A 75001 Paris');
      expect(u.adresseAffichee, '1 rue A 75001 Paris');
      expect(u.adresseManquante, isFalse);
    });

    test('lisible mais vide : mention explicite', () {
      const u = BailUserInfo(id: 'a');
      expect(u.adresseAffichee, kAdresseNonRenseignee);
      expect(u.adresseManquante, isTrue);
      expect(const BailUserInfo(id: 'a', address: '  ').adresseAffichee,
          kAdresseNonRenseignee);
    });

    test('illisible (RLS) : ni mention ni alerte — illisible n\'est pas vide', () {
      const u = BailUserInfo(id: 'a', adresseVerifiable: false);
      expect(u.adresseAffichee, isNull);
      expect(u.adresseManquante, isFalse);
    });
  });

  group('adressesManquantes / message de bannière', () {
    const ok = BailUserInfo(id: 'b', fullName: 'Camille', address: '1 rue A');
    const sans = BailUserInfo(id: 'c', fullName: 'Lucas Martin');
    const sansBailleur = BailUserInfo(id: 'b', fullName: 'Camille Dubois');
    const cache =
        BailUserInfo(id: 'd', fullName: 'Sofia', adresseVerifiable: false);

    test('tout est renseigné : liste vide, pas de message', () {
      final l = adressesManquantes(bailleur: ok, preneurs: [ok]);
      expect(l, isEmpty);
      expect(adresseManquanteMessage(l), isNull);
    });

    test('bailleur et preneur sans adresse', () {
      final l = adressesManquantes(bailleur: sansBailleur, preneurs: [sans]);
      expect(l, ['Bailleur (Camille Dubois)', 'Lucas Martin']);
      expect(
        adresseManquanteMessage(l),
        'Adresse manquante : Bailleur (Camille Dubois), Lucas Martin '
        '— à compléter dans Mon Profil',
      );
    });

    test('un colocataire illisible n\'est pas signalé', () {
      expect(adressesManquantes(bailleur: ok, preneurs: [sans, cache]),
          ['Lucas Martin']);
    });
  });

  group('UsersClient — adresse', () {
    Map<String, dynamic> base() => {
          'id': 'u1',
          'email': 'a@b.fr',
          'created_at': '2026-01-01T00:00:00Z',
        };

    test('colonnes absentes (schéma non migré) : tolérant', () {
      final u = UsersClient.fromJson(base());
      expect(u.adresse, isNull);
      expect(u.codePostal, isNull);
      expect(u.ville, isNull);
      expect(u.hasAdresse, isFalse);
    });

    test('lecture + nettoyage des blancs', () {
      final u = UsersClient.fromJson({
        ...base(),
        'adresse': '  24 Rue Saint-Pierre 14000 Caen ',
        'code_postal': '14000',
        'ville': ' Caen',
      });
      expect(u.adresse, '24 Rue Saint-Pierre 14000 Caen');
      expect(u.codePostal, '14000');
      expect(u.ville, 'Caen');
      expect(u.hasAdresse, isTrue);
    });

    test('chaîne vide ou type inattendu : traité comme absent', () {
      final u = UsersClient.fromJson(
          {...base(), 'adresse': '  ', 'code_postal': 14000, 'ville': ''});
      expect(u.hasAdresse, isFalse);
      expect(u.codePostal, isNull);
      expect(u.ville, isNull);
    });

    test('toJson n\'écrit les champs que s\'ils existent', () {
      expect(UsersClient.fromJson(base()).toJson().containsKey('adresse'),
          isFalse);
      final j = UsersClient.fromJson({...base(), 'adresse': '1 rue A'})
          .toJson();
      expect(j['adresse'], '1 rue A');
    });
  });

  group('keepTypedHouseNumber', () {
    test('la BAN n\'a pas de numéro : on garde celui tapé', () {
      expect(
        keepTypedHouseNumber(
            '24 rue saint pierre caen', 'Rue Saint-Pierre 14000 Caen'),
        '24 Rue Saint-Pierre 14000 Caen',
      );
    });

    test('suffixes bis / ter / lettre', () {
      expect(keepTypedHouseNumber('12 bis rue de la Paix', 'Rue de la Paix 75002 Paris'),
          '12 bis Rue de la Paix 75002 Paris');
      expect(keepTypedHouseNumber('7b avenue Foch', 'Avenue Foch 75116 Paris'),
          '7b Avenue Foch 75116 Paris');
      expect(keepTypedHouseNumber('3 Ter, rue X', 'Rue X 14000 Caen'),
          '3 Ter Rue X 14000 Caen');
    });

    test('la BAN connaît le numéro : son libellé gagne', () {
      expect(
        keepTypedHouseNumber('24 rue saint', '24 Rue Saint-Pierre 14000 Caen'),
        '24 Rue Saint-Pierre 14000 Caen',
      );
      expect(
        keepTypedHouseNumber('22 rue saint', '24 Rue Saint-Pierre 14000 Caen'),
        '24 Rue Saint-Pierre 14000 Caen',
      );
    });

    test('pas de numéro tapé : libellé inchangé', () {
      expect(keepTypedHouseNumber('rue saint pierre', 'Rue Saint-Pierre 14000 Caen'),
          'Rue Saint-Pierre 14000 Caen');
      expect(keepTypedHouseNumber('', 'Rue X 14000 Caen'), 'Rue X 14000 Caen');
    });

    test('un code postal n\'est pas un numéro de voie', () {
      expect(keepTypedHouseNumber('14000 Caen', 'Caen 14000'), 'Caen 14000');
    });

    test('un numéro seul (rien après) n\'est pas repris', () {
      expect(keepTypedHouseNumber('24', 'Rue X 14000 Caen'), 'Rue X 14000 Caen');
    });
  });
}
