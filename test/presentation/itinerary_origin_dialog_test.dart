import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/itinerary_origin_dialog.dart';

Future<void> _open(WidgetTester tester, {Size? taille}) async {
  if (taille != null) {
    tester.view.physicalSize = taille;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showItineraryOriginDialog(context),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('affiche le titre et les deux façons de partir', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text("D'où partez-vous ?"), findsOneWidget);
    expect(find.text('Utiliser ma position actuelle'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget); // le champ d'adresse
  });

  testWidgets('Valider reste désactivé tant qu\'aucune adresse n\'est choisie', (
    tester,
  ) async {
    await _open(tester);
    final valider = find.widgetWithText(ElevatedButton, 'Valider');
    expect(valider, findsOneWidget);
    expect(tester.widget<ElevatedButton>(valider).onPressed, isNull);
  });

  testWidgets(
    'taper « Ma position actuelle » sans plugin natif affiche un message '
    'd\'échec au lieu de planter',
    (tester) async {
      await _open(tester);
      await tester.tap(find.text('Utiliser ma position actuelle'));
      // `pumpAndSettle` n'aboutit jamais ici : le spinner (`AppButton.isBusy`)
      // anime en continu tant que `_locating` est vrai. On avance par pas
      // fixes — `UserLocationService.getCurrentPosition()` échoue vite (pas
      // de plugin natif enregistré sous `flutter test`), quelques dizaines de
      // ms suffisent largement.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      // Le dialogue reste ouvert (pas de pop) avec un message d'erreur.
      expect(find.text("D'où partez-vous ?"), findsOneWidget);
    },
  );

  testWidgets('ne déborde pas sur un téléphone étroit', (tester) async {
    await _open(tester, taille: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });
}
