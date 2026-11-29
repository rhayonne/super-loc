import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/presentation/widgets/bail_adresse_banner.dart';
import 'package:habitafrance/presentation/widgets/complete_address_dialog.dart';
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

  group('ownAddressMissing — seule SA propre adresse est corrigeable', () {
    const bailleurSans = BailUserInfo(id: 'p', fullName: 'Camille Dubois');
    const preneurSans = BailUserInfo(id: 'l', fullName: 'Lucas Martin');

    test('le locataire sans adresse : oui ; le bailleur renseigné : non', () {
      expect(
        ownAddressMissing(
            userId: 'l', bailleur: _bailleurOk, preneurs: const [preneurSans]),
        isTrue,
      );
      expect(
        ownAddressMissing(
            userId: 'p', bailleur: _bailleurOk, preneurs: const [preneurSans]),
        isFalse,
      );
    });

    test('seule l\'adresse du bailleur manque : le locataire n\'a pas de raccourci',
        () {
      expect(
        ownAddressMissing(
            userId: 'l', bailleur: bailleurSans, preneurs: const [_preneurOk]),
        isFalse,
      );
      expect(
        ownAddressMissing(
            userId: 'p', bailleur: bailleurSans, preneurs: const [_preneurOk]),
        isTrue,
      );
    });

    test('adresse illisible (RLS), non connecté, preneur sans compte : non', () {
      expect(
        ownAddressMissing(
          userId: 'l',
          bailleur: _bailleurOk,
          preneurs: const [
            BailUserInfo(id: 'l', fullName: 'X', adresseVerifiable: false)
          ],
        ),
        isFalse,
      );
      expect(
        ownAddressMissing(
            userId: null, bailleur: bailleurSans, preneurs: const [preneurSans]),
        isFalse,
      );
      expect(
        ownAddressMissing(
          userId: '',
          bailleur: _bailleurOk,
          preneurs: const [BailUserInfo(id: '', fullName: 'Sans compte')],
        ),
        isFalse,
      );
    });
  });

  group('« Compléter mon adresse »', () {
    testWidgets('bannière : bouton présent et actif quand onComplete fourni',
        (t) async {
      var n = 0;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BailAdresseBanner(
            message: 'Adresse manquante : Lucas Martin — à compléter dans Mon Profil',
            onComplete: () => n++,
          ),
        ),
      ));
      await t.tap(find.text('Compléter mon adresse'));
      expect(n, 1);
    });

    testWidgets('bannière : pas de bouton sans onComplete (adresse d\'un autre)',
        (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: BailAdresseBanner(message: 'Adresse manquante : Bailleur (C)'),
        ),
      ));
      expect(find.textContaining('Adresse manquante'), findsOneWidget);
      expect(find.text('Compléter mon adresse'), findsNothing);
    });

    testWidgets('barre de confirmation : Confirmer reste désactivé, raccourci actif',
        (t) async {
      var confirm = 0, complete = 0;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BailSignatureConfirmBar(
            canConfirm: false,
            blockedMessage: 'Adresse manquante : Lucas Martin',
            onCompleteAddress: () => complete++,
            onConfirm: () => confirm++,
            onCancel: () {},
          ),
        ),
      ));
      await t.tap(find.text('Compléter mon adresse'));
      await t.tap(find.text('Confirmer ma signature'), warnIfMissed: false);
      expect(complete, 1);
      expect(confirm, 0);
    });

    testWidgets('barre : pas de raccourci sans onCompleteAddress', (t) async {
      await t.pumpWidget(_bar(message: 'Adresse manquante : X', onConfirm: () {}));
      expect(find.text('Compléter mon adresse'), findsNothing);
    });

    testWidgets('diálogo : héberge la section « Mon adresse » du profil courant,'
        ' ferme avec true à l\'enregistrement', (t) async {
      bool? res;
      final profile = UsersClient(
        id: 'l',
        createdAt: DateTime(2026, 1, 1),
        email: 'l@x.fr',
        fullName: 'Lucas Martin',
      );
      VoidCallback? saved;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                res = await showCompleteAddressDialog(
                  ctx,
                  isLocataire: true,
                  loadProfile: () async => profile,
                  sectionBuilder: (p, onSaved) {
                    saved = onSaved;
                    return Text('section pour ${p?.fullName}');
                  },
                );
              },
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      expect(find.text('section pour Lucas Martin'), findsOneWidget);
      saved!();
      await t.pumpAndSettle();
      expect(res, isTrue);
    });

    testWidgets('diálogo avec la vraie section : champs « Code postal » / « Ville »',
        (t) async {
      t.view.physicalSize = const Size(900, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      bool? res;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                res = await showCompleteAddressDialog(
                  ctx,
                  isLocataire: true,
                  loadProfile: () async => UsersClient(
                    id: 'l',
                    createdAt: DateTime(2026, 1, 1),
                    email: 'l@x.fr',
                  ),
                );
              },
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      expect(find.text('Mon adresse'), findsOneWidget);
      expect(find.text('Code postal'), findsOneWidget);
      await t.tap(find.text('Fermer'));
      await t.pumpAndSettle();
      expect(res, isFalse);
    });
  });
}
