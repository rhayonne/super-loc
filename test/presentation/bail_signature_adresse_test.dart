import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_preview_page.dart';
import 'package:material_ui/material_ui.dart';

// Art. 3 du bail : le contrat identifie le domicile des deux parties. Tant
// que l'adresse du bailleur ou d'un preneur manque, « Confirmer ma signature »
// est désactivé et la raison est affichée (même prédicat que le bandeau
// « Adresse manquante » : adresseManquanteMessage).

const _bailleurOk = BailUserInfo(
    id: 'p', fullName: 'Camille Dubois', address: '12 rue A, 14000 Caen');
const _preneurOk =
    BailUserInfo(id: 'l', fullName: 'Lucas Martin', address: '3 rue X 14000 Caen');

Widget _bar({
  required String? message,
  required VoidCallback onConfirm,
}) =>
    MaterialApp(
      home: Scaffold(
        bottomNavigationBar: BailSignatureConfirmBar(
          canConfirm: message == null,
          blockedMessage: message,
          onConfirm: onConfirm,
          onCancel: () {},
        ),
      ),
    );

void main() {
  group('prédicat (adresseManquanteMessage)', () {
    test('adresses présentes → aucun message, signature possible', () {
      final m = adresseManquanteMessage(adressesManquantes(
          bailleur: _bailleurOk, preneurs: const [_preneurOk]));
      expect(m, isNull);
    });

    test('adresse du bailleur absente → message explicite', () {
      final m = adresseManquanteMessage(adressesManquantes(
        bailleur: const BailUserInfo(id: 'p', fullName: 'Camille Dubois'),
        preneurs: const [_preneurOk],
      ));
      expect(m, startsWith('Adresse manquante : Bailleur (Camille Dubois)'));
      expect(m, endsWith('à compléter dans Mon Profil'));
    });

    test('adresse d\'un preneur absente → message avec son nom', () {
      final m = adresseManquanteMessage(adressesManquantes(
        bailleur: _bailleurOk,
        preneurs: const [BailUserInfo(id: 'l', fullName: 'Lucas Martin')],
      ));
      expect(m, contains('Lucas Martin'));
    });

    test('adresse illisible (RLS) ≠ manquante → pas de blocage', () {
      final m = adresseManquanteMessage(adressesManquantes(
        bailleur: _bailleurOk,
        preneurs: const [
          BailUserInfo(id: 'l2', fullName: 'Sofia', adresseVerifiable: false)
        ],
      ));
      expect(m, isNull);
    });
  });

  group('BailSignatureConfirmBar — adresse manquante', () {
    testWidgets('adresse absente : message affiché, Confirmer désactivé',
        (t) async {
      var ok = 0;
      final msg = adresseManquanteMessage(adressesManquantes(
        bailleur: const BailUserInfo(id: 'p', fullName: 'Camille Dubois'),
        preneurs: const [_preneurOk],
      ));
      await t.pumpWidget(_bar(message: msg, onConfirm: () => ok++));
      expect(find.textContaining('Adresse manquante'), findsOneWidget);
      expect(find.textContaining('à compléter dans Mon Profil'), findsOneWidget);
      await t.tap(find.text('Confirmer ma signature'), warnIfMissed: false);
      expect(ok, 0);
    });

    testWidgets('adresses présentes : Confirmer actif, pas de message',
        (t) async {
      var ok = 0;
      await t.pumpWidget(_bar(message: null, onConfirm: () => ok++));
      expect(find.textContaining('Adresse manquante'), findsNothing);
      await t.tap(find.text('Confirmer ma signature'));
      expect(ok, 1);
    });
  });
}
