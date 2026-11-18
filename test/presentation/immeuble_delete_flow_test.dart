import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/immeuble_delete_policy.dart';
import 'package:habitafrance/presentation/widgets/immeuble_delete_flow.dart';

/// Monte un bouton qui lance le parcours et mémorise son résultat.
Future<bool?> _run(
  WidgetTester tester, {
  required ImmeubleDeleteCounts counts,
  required List<int> deleted,
  Object? deleteError,
  Object? countsError,
}) async {
  bool? result;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await runImmeubleDeleteFlow(
              context,
              immeubleId: 7,
              immeubleNom: 'Villa Rose',
              loadCounts: (_) async {
                if (countsError != null) throw countsError;
                return counts;
              },
              delete: (id) async {
                if (deleteError != null) throw deleteError;
                deleted.add(id);
              },
            );
          },
          child: const Text('go'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('historique : refus expliqué, rien n\'est supprimé', (tester) async {
    final deleted = <int>[];
    await _run(tester,
        counts: const ImmeubleDeleteCounts(edl: 2), deleted: deleted);
    expect(find.text('Suppression impossible'), findsOneWidget);
    expect(find.textContaining('2 états des lieux'), findsOneWidget);
    expect(find.text('Supprimer'), findsNothing);
    await tester.tap(find.text('Compris'));
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);
  });

  testWidgets('immeuble libre : confirmation destructive puis suppression',
      (tester) async {
    final deleted = <int>[];
    await _run(tester,
        counts: const ImmeubleDeleteCounts(chambres: 2, pieces: 3),
        deleted: deleted);
    expect(find.text("Supprimer l'immeuble ?"), findsOneWidget);
    expect(find.textContaining('2 chambres, 3 pièces'), findsOneWidget);
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(deleted, [7]);
    expect(find.text('Immeuble supprimé.'), findsOneWidget);
  });

  testWidgets('Annuler ne supprime rien', (tester) async {
    final deleted = <int>[];
    await _run(tester, counts: const ImmeubleDeleteCounts(), deleted: deleted);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);
  });

  testWidgets('erreur technique : message français, pas d\'exception brute',
      (tester) async {
    final deleted = <int>[];
    await _run(tester,
        counts: const ImmeubleDeleteCounts(),
        deleted: deleted,
        deleteError: Exception('boom PostgrestException(xyz)'));
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('PostgrestException'), findsNothing);
    expect(deleted, isEmpty);
  });
}
