import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/locataire_help_card.dart';
import 'package:habitafrance/utils/user_manual.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('« Besoin d\'aide ? » : 3 liens vers les bonnes pages du manuel',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final pages = <String>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: LocataireHelpCard(onOpen: pages.add)),
    ));
    expect(find.text("Besoin d'aide ?"), findsOneWidget);
    await t.tap(find.text('Ouvrir le manuel utilisateur'));
    await t.tap(find.text('Comment signer mon bail ?'));
    await t.tap(find.text('Comment payer ?'));
    expect(pages, [kManualIndexPage, kManualSignerPage, kManualPayerPage]);
    expect(t.takeException(), isNull, reason: '360 px : aucun débordement');
  });
}
