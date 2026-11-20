import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/profile_address_section.dart';
import 'package:material_ui/material_ui.dart';

UsersClient _p({String? adresse, String? cp, String? ville}) => UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 't@exemple.fr',
      adresse: adresse,
      codePostal: cp,
      ville: ville,
    );

Future<void> _pump(WidgetTester t, UsersClient p) async {
  t.view.physicalSize = const Size(800, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ProfileAddressSection(profile: p, isLocataire: true),
      ),
    ),
  ));
}

void main() {
  testWidgets('adresse enregistrée : lecture + bouton « Modifier », sans doublon CP/ville',
      (t) async {
    await _pump(t, _p(adresse: '24 Rue Saint-Pierre', cp: '14000', ville: 'Caen'));
    expect(find.byKey(const ValueKey('adresse-lecture')), findsOneWidget);
    expect(find.text('24 Rue Saint-Pierre, 14000 Caen'), findsOneWidget);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);
  });

  testWidgets('legacy : adresse qui contient déjà CP + ville → pas répétés à la lecture',
      (t) async {
    await _pump(t,
        _p(adresse: '24 Rue Saint-Pierre 14000 Caen', cp: '14000', ville: 'Caen'));
    expect(find.text('24 Rue Saint-Pierre 14000 Caen'), findsOneWidget);
  });

  testWidgets('« Modifier » ouvre les champs ; « Annuler » revient à la lecture',
      (t) async {
    await _pump(t, _p(adresse: '24 Rue Saint-Pierre', cp: '14000', ville: 'Caen'));
    await t.tap(find.text('Modifier'));
    await t.pump();
    expect(find.text('Enregistrer'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);
    expect(find.widgetWithText(TextField, '14000'), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await t.pump();
    expect(find.byKey(const ValueKey('adresse-lecture')), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);
  });

  testWidgets('sans adresse : saisie directe, pas d\'« Annuler »', (t) async {
    await _pump(t, _p());
    expect(find.text('Modifier'), findsNothing);
    expect(find.text('Enregistrer'), findsOneWidget);
    expect(find.text('Annuler'), findsNothing);
  });

  testWidgets('édition d\'une adresse legacy « … 14000 Caen » : le champ n\'affiche que la rue',
      (t) async {
    await _pump(t,
        _p(adresse: '24 Rue Saint-Pierre 14000 Caen', cp: '14000', ville: 'Caen'));
    await t.tap(find.text('Modifier'));
    await t.pump();
    expect(find.widgetWithText(TextField, '24 Rue Saint-Pierre'), findsOneWidget);
    expect(find.widgetWithText(TextField, '24 Rue Saint-Pierre 14000 Caen'),
        findsNothing);
    expect(find.widgetWithText(TextField, '14000'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Caen'), findsOneWidget);
  });

  testWidgets('édition : la queue qui ne correspond pas au CP/ville enregistrés est gardée',
      (t) async {
    await _pump(t,
        _p(adresse: '24 Rue Saint-Pierre 75001 Paris', cp: '14000', ville: 'Caen'));
    await t.tap(find.text('Modifier'));
    await t.pump();
    expect(find.widgetWithText(TextField, '24 Rue Saint-Pierre 75001 Paris'),
        findsOneWidget);
  });
}
