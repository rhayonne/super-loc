import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/readiness_checklist.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester t, List<ChecklistItem> items) async {
  t.view.physicalSize = const Size(700, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: ReadinessChecklist(items: items))),
  ));
}

void main() {
  const docs = ChecklistItem(
    label: 'Documents du dossier (au moins une pièce d\'identité)',
    done: false,
    optional: true,
    actionLabel: 'Ajouter mes documents',
  );

  test('missingRequired ignore les éléments facultatifs', () {
    final items = [
      const ChecklistItem(label: 'Profil', done: false),
      const ChecklistItem(label: 'Signature', done: true),
      docs,
    ];
    expect(missingRequired(items).map((i) => i.label), ['Profil']);
    expect(missingRequired([docs]), isEmpty);
  });

  testWidgets('un élément facultatif ne compte pas dans « n/N »', (t) async {
    await _pump(t, [
      const ChecklistItem(label: 'Profil', done: true),
      const ChecklistItem(label: 'Signature', done: false, actionLabel: 'Créer'),
      docs,
    ]);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.textContaining('facultatif'), findsOneWidget);
  });

  testWidgets('obligatoire tout fait + facultatif en attente : la carte reste, sans bloquer',
      (t) async {
    await _pump(t, [const ChecklistItem(label: 'Profil', done: true), docs]);
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('Ajouter mes documents'), findsNothing,
        reason: 'pas de bouton sans onAction');
    expect(find.textContaining('Tout l\'essentiel est prêt'), findsOneWidget);
  });

  testWidgets('tout fait (même le facultatif) : la carte disparaît', (t) async {
    await _pump(t, [
      const ChecklistItem(label: 'Profil', done: true),
      const ChecklistItem(label: 'Docs', done: true, optional: true),
    ]);
    expect(find.text('Conditions pour louer'), findsNothing);
  });

  testWidgets('lien « Ajouter mes documents » appelle l\'action', (t) async {
    var n = 0;
    await _pump(t, [
      const ChecklistItem(label: 'Profil', done: true),
      ChecklistItem(
        label: 'Docs',
        done: false,
        optional: true,
        actionLabel: 'Ajouter mes documents',
        onAction: () => n++,
      ),
    ]);
    await t.tap(find.text('Ajouter mes documents'));
    expect(n, 1);
  });
}
