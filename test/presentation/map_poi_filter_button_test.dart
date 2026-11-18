import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/presentation/widgets/map_poi_filter_button.dart';

Future<Set<MapPoiCategory>> _pumpAndToggle(
  WidgetTester tester, {
  required Set<MapPoiCategory> initial,
  required MapPoiCategory toggle,
}) async {
  var current = initial;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: StatefulBuilder(
            builder: (context, setState) => MapPoiFilterButton(
              selected: current,
              onChanged: (c) => setState(() => current = c),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byType(MapPoiFilterButton));
  await tester.pumpAndSettle();
  await tester.tap(find.text(toggle.label));
  await tester.pumpAndSettle();
  return current;
}

void main() {
  group('MapPoiFilterButton', () {
    testWidgets('affiche les 4 catégories dans le popover', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapPoiFilterButton(selected: const {}, onChanged: (_) {}),
          ),
        ),
      );
      await tester.tap(find.byType(MapPoiFilterButton));
      await tester.pumpAndSettle();

      for (final c in MapPoiCategory.values) {
        expect(find.text(c.label), findsOneWidget);
      }
    });

    testWidgets('cocher une catégorie l\'ajoute à la sélection',
        (tester) async {
      final result = await _pumpAndToggle(
        tester,
        initial: const {},
        toggle: MapPoiCategory.supermarche,
      );
      expect(result, {MapPoiCategory.supermarche});
    });

    testWidgets('décocher une catégorie la retire de la sélection',
        (tester) async {
      final result = await _pumpAndToggle(
        tester,
        initial: {MapPoiCategory.supermarche},
        toggle: MapPoiCategory.supermarche,
      );
      expect(result, isEmpty);
    });

    testWidgets('le badge affiche le nombre de catégories actives',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapPoiFilterButton(
              selected: const {
                MapPoiCategory.supermarche,
                MapPoiCategory.velo,
              },
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('2'), findsOneWidget);
    });
  });
}
