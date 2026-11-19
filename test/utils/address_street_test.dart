import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/address_street.dart';

void main() {
  test('retire « CP Ville » de queue d\'un libellé BAN', () {
    expect(
      streetOnly('24 Rue Saint-Pierre 14000 Caen',
          postcode: '14000', city: 'Caen'),
      '24 Rue Saint-Pierre',
    );
  });

  test('ville accentuée / casse différente, virgule avant le code postal', () {
    expect(
      streetOnly('8 Rue de l\'Église, 77000 Melun',
          postcode: '77000', city: 'MELUN'),
      '8 Rue de l\'Église',
    );
    expect(
      streetOnly('3 Rue X 13001 Marseille 1er Arrondissement',
          postcode: '13001', city: 'Marseille'),
      '3 Rue X',
    );
  });

  test('code postal ou ville différents : on ne coupe pas (jamais d\'adresse amputée)', () {
    expect(
      streetOnly('24 Rue X 14000 Caen', postcode: '75001', city: 'Caen'),
      '24 Rue X 14000 Caen',
    );
    expect(
      streetOnly('24 Rue X 14000 Caen', postcode: '14000', city: 'Rouen'),
      '24 Rue X 14000 Caen',
    );
  });

  test('sans code postal ou sans rue : inchangé', () {
    expect(streetOnly('12 rue des Lilas'), '12 rue des Lilas');
    expect(streetOnly('14000 Caen', postcode: '14000', city: 'Caen'),
        '14000 Caen');
  });

  test('un numéro de voie à 5 chiffres au début n\'est pas pris pour un code postal', () {
    expect(streetOnly('12345 Chemin Y'), '12345 Chemin Y');
  });
}
