import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_adresse_gate.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart'
    show QuittanceKind;
import 'package:habitafrance/presentation/finances/quittance_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart'
    show PartyAddress;
import 'package:material_ui/material_ui.dart';

RecetteModel _rec() => RecetteModel(
  id: 7,
  ownerId: 'o',
  locataireId: 'l',
  montant: 450,
  dateEcheance: DateTime(2026, 12, 1),
  statut: 'recu',
  createdAt: DateTime(2026, 11, 1),
);

void main() {
  group('bailleurAdresseManquante (même règle que le PDF / le bail)', () {
    test('rien, vide ou espaces → manquante', () {
      expect(bailleurAdresseManquante(null), isTrue);
      expect(bailleurAdresseManquante(const PartyAddress()), isTrue);
      expect(
        bailleurAdresseManquante(
          const PartyAddress(adresse: '  ', codePostal: ' ', ville: ''),
        ),
        isTrue,
      );
    });

    test('adresse renseignée (même partielle) → pas manquante', () {
      expect(
        bailleurAdresseManquante(
          const PartyAddress(
            adresse: '12 rue des Tilleuls',
            codePostal: '14000',
            ville: 'Caen',
          ),
        ),
        isFalse,
      );
      expect(
        bailleurAdresseManquante(const PartyAddress(adresse: '12 rue X')),
        isFalse,
      );
    });

    test('le message est celui exigé par le métier', () {
      expect(
        kQuittanceAdresseBailleurMessage,
        'Complétez votre adresse (Mon Profil) : elle est obligatoire sur une '
        'quittance',
      );
    });
  });

  group('message du dialogue (quittance / reçu / prévenir)', () {
    test('quittance de loyer → « une quittance »', () {
      expect(
        quittanceAdresseBailleurMessage(kind: QuittanceKind.quittance),
        kQuittanceAdresseBailleurMessage,
      );
    });
    test('reçu (dépôt ou partiel) → « un reçu »', () {
      const attendu =
          'Complétez votre adresse (Mon Profil) : elle est obligatoire sur un '
          'reçu';
      expect(quittanceAdresseBailleurMessage(kind: QuittanceKind.recuDepot), attendu);
      expect(quittanceAdresseBailleurMessage(kind: QuittanceKind.recuPartiel), attendu);
    });
    test('type inconnu → « une quittance / un reçu »', () {
      expect(
        quittanceAdresseBailleurMessage(),
        endsWith('sur une quittance / un reçu'),
      );
    });
    test('avant de prévenir le locataire', () {
      expect(
        quittanceAdresseBailleurMessage(
          kind: QuittanceKind.recuPartiel,
          avantPrevenir: true,
        ),
        endsWith('sur un reçu, avant de prévenir le locataire'),
      );
    });
  });

  group('bailleurAdresseOk (porte de « Prévenir le locataire »)', () {
    Future<bool?> pump(
      WidgetTester tester, {
      required Future<PartyAddress?> Function() loader,
      required VoidCallback onProfil,
      RecetteModel? recette,
    }) async {
      bool? resultat;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async => resultat = await bailleurAdresseOk(
                  ctx,
                  recette ?? _rec(),
                  onOuvrirProfil: onProfil,
                  adresseLoader: loader,
                  avantPrevenir: true,
                ),
                child: const Text('Prévenir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Prévenir'));
      await tester.pumpAndSettle();
      return resultat;
    }

    testWidgets('adresse absente : bloque, message adapté, Mon Profil', (
      tester,
    ) async {
      var profil = 0;
      await pump(
        tester,
        loader: () async => const PartyAddress(),
        onProfil: () => profil++,
      );
      expect(
        find.text(
          'Complétez votre adresse (Mon Profil) : elle est obligatoire sur une '
          'quittance, avant de prévenir le locataire',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Mon Profil'));
      await tester.pumpAndSettle();
      expect(profil, 1);
    });

    testWidgets('adresse présente : on peut continuer, aucun dialogue', (
      tester,
    ) async {
      var ok = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async => ok = await bailleurAdresseOk(
                  ctx,
                  _rec(),
                  adresseLoader: () async => const PartyAddress(
                    adresse: '1 rue A',
                    codePostal: '14000',
                    ville: 'Caen',
                  ),
                ),
                child: const Text('Prévenir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Prévenir'));
      await tester.pumpAndSettle();
      expect(ok, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('openQuittanceBailleur', () {
    Future<void> pump(
      WidgetTester tester, {
      required Future<PartyAddress?> Function() loader,
      required VoidCallback onProfil,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => openQuittanceBailleur(
                  ctx,
                  _rec(),
                  onOuvrirProfil: onProfil,
                  adresseLoader: loader,
                ),
                child: const Text('Quittance'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Quittance'));
      await tester.pumpAndSettle();
    }

    testWidgets('adresse absente : dialogue bloquant, aucun aperçu PDF', (
      tester,
    ) async {
      var profil = 0;
      await pump(
        tester,
        loader: () async => const PartyAddress(),
        onProfil: () => profil++,
      );
      expect(find.text(kQuittanceAdresseBailleurMessage), findsOneWidget);
      expect(find.byType(QuittancePdfPreviewPage), findsNothing);

      await tester.tap(find.text('Mon Profil'));
      await tester.pumpAndSettle();
      expect(profil, 1);
      // Le document n'est toujours pas généré.
      expect(find.byType(QuittancePdfPreviewPage), findsNothing);
      expect(find.text(kQuittanceAdresseBailleurMessage), findsNothing);
    });

    testWidgets('« Fermer » : ne va pas au profil, ne génère rien', (
      tester,
    ) async {
      var profil = 0;
      await pump(
        tester,
        loader: () async => const PartyAddress(),
        onProfil: () => profil++,
      );
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(profil, 0);
      expect(find.byType(QuittancePdfPreviewPage), findsNothing);
    });
  });
}
