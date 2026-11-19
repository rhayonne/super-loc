import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/models/inventaire.dart';
import 'package:habitafrance/presentation/widgets/electromenager_dialog.dart';

const _refs = [
  MeubleReferenceModel(id: 3, nom: 'Bureau', categorie: 'Mobilier'),
  MeubleReferenceModel(id: 16, nom: 'Lave-linge', categorie: 'Électroménager'),
  MeubleReferenceModel(
    id: 31,
    nom: 'Réfrigérateur',
    categorie: 'Électroménager',
  ),
];

class _Harness {
  final continues = <ArticleDraft>[];
  final results = <ArticleDraft?>[];
  Object? error;
}

Future<_Harness> _open(WidgetTester tester, {bool continuer = true}) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              h.results.add(
                await showElectromenagerDialog(
                  context,
                  refsLoader: () async => _refs,
                  onAjouterEtContinuer: continuer
                      ? (a) async {
                          if (h.error != null) throw h.error!;
                          h.continues.add(a);
                        }
                      : null,
                ),
              );
            },
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
  return h;
}

Finder get _nom => find.byType(TextField).first;

void main() {
  testWidgets('« Ajouter et continuer » remet l\'article, vide le formulaire '
      'et laisse le pop-up ouvert', (tester) async {
    final h = await _open(tester);
    expect(find.text('Ajouter et continuer'), findsOneWidget);
    expect(find.text('Enregistrer'), findsOneWidget);

    await tester.enterText(_nom, 'Réfrigérateur');
    await tester.pump();
    await tester.tap(find.text('Ajouter et continuer'));
    await tester.pumpAndSettle();

    expect(h.continues.single.ref?.id, 31);
    expect(h.continues.single.nomCustom, isNull);
    expect(h.results, isEmpty); // pas fermé
    expect(find.text('Ajouter un électroménager'), findsOneWidget);
    expect(find.text('Article ajouté : Réfrigérateur'), findsOneWidget);
    expect(tester.widget<TextField>(_nom).controller!.text, isEmpty);

    // Deuxième article puis « Enregistrer » : celui-ci revient par le résultat.
    await tester.enterText(_nom, 'Cave à vin');
    await tester.pump();
    await tester.tap(find.text('Ajouter et continuer'));
    await tester.pumpAndSettle();
    expect(h.continues.length, 2);
    expect(h.continues.last.nomCustom, 'Cave à vin');
    expect(
      find.text('Article ajouté : Cave à vin (2 ajoutés)'),
      findsOneWidget,
    );

    await tester.enterText(_nom, 'Lave-linge');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(h.results.single?.ref?.id, 16);
    expect(h.continues.length, 2);
    expect(find.text('Ajouter un électroménager'), findsNothing);
  });

  testWidgets('échec du callback : la saisie reste, rien n\'est confirmé', (
    tester,
  ) async {
    final h = await _open(tester);
    h.error = Exception('boom');
    await tester.enterText(_nom, 'Réfrigérateur');
    await tester.pump();
    await tester.tap(find.text('Ajouter et continuer'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(_nom).controller!.text, 'Réfrigérateur');
    expect(find.textContaining('Article ajouté'), findsNothing);
    // Message lisible (userMessage), jamais le détail technique brut.
    expect(find.textContaining('Une erreur est survenue'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('sans nom : rien n\'est remis', (tester) async {
    final h = await _open(tester);
    await tester.tap(find.text('Ajouter et continuer'));
    await tester.pump();
    expect(h.continues, isEmpty);
    expect(find.text("Saisissez le nom de l'électroménager."), findsOneWidget);
  });

  testWidgets('sans callback : comportement d\'origine (un seul bouton)', (
    tester,
  ) async {
    final h = await _open(tester, continuer: false);
    expect(find.text('Ajouter et continuer'), findsNothing);
    await tester.enterText(_nom, 'Lave-linge');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(h.results.single?.ref?.id, 16);
  });

  testWidgets('« frigo » propose le réfrigérateur, pas le bureau', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(_nom, 'frigo');
    await tester.pumpAndSettle();
    expect(find.text('Réfrigérateur'), findsOneWidget);
    expect(find.text('Bureau'), findsNothing);
  });
}
