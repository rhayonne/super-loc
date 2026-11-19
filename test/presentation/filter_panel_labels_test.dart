import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/filter_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('titres clairs + « Réinitialiser » neutre (pas un bouton destructif)',
      (t) async {
    t.view.physicalSize = const Size(900, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FilterPanel(
          filter: ChambreFilter.empty,
          onChanged: (_) {},
          modules: const {FilterModule.bail, FilterModule.meuble},
        ),
      ),
    ));
    await t.tap(find.text('Filtres'));
    await t.pumpAndSettle();

    expect(find.text('Type de bail : Location / Colocation'), findsOneWidget);
    expect(find.text('Ameublement : Meublée / Non meublée'), findsOneWidget);
    // Plus de titre ambigu « Location » seul au-dessus de Meublée/Non meublée.
    expect(find.text('Location'), findsOneWidget, reason: 'seulement la puce de bail');

    final reset = t.widget<AppButton>(find.byKey(const ValueKey('filtres-reinitialiser')));
    expect(reset.variant, AppButtonVariant.cancel);
    expect(reset.label, 'Réinitialiser');
  });
}
