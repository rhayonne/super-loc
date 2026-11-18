import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';

Widget _host(Widget child, {double width = 800}) => MaterialApp(
      home: Scaffold(body: SizedBox(width: width, height: 600, child: child)),
    );

void main() {
  group('AppEmptyState', () {
    testWidgets('affiche icône, titre et explication, sans action',
        (t) async {
      await t.pumpWidget(_host(const AppEmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'Aucun contrat archivé',
        message: 'Un contrat est archivé dès la sortie finalisée.',
      )));
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
      expect(find.text('Aucun contrat archivé'), findsOneWidget);
      expect(find.textContaining('dès la sortie'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('affiche l\'action quand elle est fournie et elle répond',
        (t) async {
      var taps = 0;
      await t.pumpWidget(_host(AppEmptyState(
        icon: Icons.shield_outlined,
        title: 'Aucun garant enregistré',
        message: 'Ajoutez vos garants.',
        action: FilledButton(
          onPressed: () => taps++,
          child: const Text('Ajouter un garant'),
        ),
      )));
      await t.tap(find.text('Ajouter un garant'));
      expect(taps, 1);
    });

    testWidgets('reste lisible à 360 px (texte long, sans overflow)',
        (t) async {
      await t.pumpWidget(_host(
        const AppEmptyState(
          icon: Icons.description_outlined,
          title: 'Aucun bail signé pour le moment dans votre dossier',
          message: 'Vos baux apparaissent ici après avoir accepté et signé '
              'un état des lieux, puis une fois le bail signé par les deux '
              'parties.',
        ),
        width: 360,
      ));
      expect(t.takeException(), isNull);
      expect(find.byType(AppEmptyState), findsOneWidget);
    });
  });
}
