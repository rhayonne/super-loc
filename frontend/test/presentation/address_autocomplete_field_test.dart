import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/presentation/widgets/address_autocomplete_field.dart';
import 'package:material_ui/material_ui.dart';

// Constat de la campagne : on tape « 24 rue Saint-Pierre Caen », la BAN
// propose la rue sans numéro, et le champ perdait le « 24 » au choix.

const _rue = AddressSuggestion(
  label: 'Rue Saint-Pierre 14000 Caen',
  city: 'Caen',
  postcode: '14000',
  department: 'Calvados',
  region: 'Normandie',
);

void main() {
  testWidgets('choisir la rue (sans numéro BAN) garde le numéro tapé',
      (t) async {
    final changes = <String>[];
    AddressSuggestion? picked;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AddressAutocompleteField(
          initialValue: '',
          onChanged: changes.add,
          onSuggestionSelected: (s) => picked = s,
          search: (_) async => [_rue],
        ),
      ),
    ));
    await t.enterText(find.byType(TextFormField), '24 rue Saint-Pierre Caen');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    await t.tap(find.text('Rue Saint-Pierre 14000 Caen').last);
    await t.pump();

    final field = t.widget<TextFormField>(find.byType(TextFormField));
    expect(field.controller!.text, '24 Rue Saint-Pierre 14000 Caen');
    expect(changes.last, '24 Rue Saint-Pierre 14000 Caen');
    expect(picked, _rue);
  });

  testWidgets('sans numéro tapé : libellé BAN inchangé', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AddressAutocompleteField(
          initialValue: '',
          onChanged: (_) {},
          onSuggestionSelected: (_) {},
          search: (_) async => [_rue],
        ),
      ),
    ));
    await t.enterText(find.byType(TextFormField), 'rue Saint-Pierre Caen');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    await t.tap(find.text('Rue Saint-Pierre 14000 Caen').last);
    await t.pump();
    final field = t.widget<TextFormField>(find.byType(TextFormField));
    expect(field.controller!.text, 'Rue Saint-Pierre 14000 Caen');
  });
}
