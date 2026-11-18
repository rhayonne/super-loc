import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/finance_summary_chip.dart';
import 'package:habitafrance/presentation/widgets/locataire_recettes_view.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'locataire_recettes_view_test.dart' show rec;

// Audit M1 : les cartes-filtres des écrans Finances doivent se manier au
// clavier (Tab → Entrée / Espace) et être annoncées « bouton, sélectionné ».

Future<void> _pumpChip(
  WidgetTester tester, {
  required VoidCallback? onTap,
  bool selected = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: FinanceSummaryChip(
            label: 'En retard',
            amount: 120,
            color: Colors.red,
            selected: selected,
            onTap: onTap,
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  testWidgets('Tab puis Entrée active la carte ; Espace aussi', (tester) async {
    var taps = 0;
    await _pumpChip(tester, onTap: () => taps++);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('annoncée comme bouton sélectionnable avec montant et libellé', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpChip(tester, onTap: () {}, selected: true);

    final node = tester.getSemantics(find.byType(FinanceSummaryChip));
    expect(node.label, contains('En retard'));
    expect(node.label, contains('120,00'));
    expect(
      node,
      matchesSemantics(
        label: 'En retard, 120,00\u00a0€',
        isButton: true,
        isFocusable: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('sans onTap : carte d\'information, pas un bouton', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpChip(tester, onTap: null);

    expect(
      tester.getSemantics(find.byType(FinanceSummaryChip)),
      matchesSemantics(label: 'En retard, 120,00\u00a0€'),
    );
    // Tab ne s'arrête pas dessus.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<InkWell>()),
    );
    handle.dispose();
  });

  testWidgets('« Mes Finances » : Tab jusqu\'à « En retard » + Entrée filtre', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocataireRecettesView(
            recettes: [
              rec(id: 1, echeance: DateTime(2027, 1, 1)),
              rec(id: 2, echeance: DateTime(2027, 2, 1)),
            ],
            payCardBuilder: () => const SizedBox.shrink(),
          ),
        ),
      ),
    );

    // Champ de recherche → À payer → À recevoir → Payé → En retard.
    await tester.tap(find.byType(TextField));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // Aucune échéance en retard dans ce jeu de données → état vide du filtre.
    expect(find.text('Aucune échéance pour ce filtre.'), findsOneWidget);

    // Espace = bascule : le filtre est retiré.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Aucune échéance pour ce filtre.'), findsNothing);
  });
}
