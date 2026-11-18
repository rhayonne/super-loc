import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/edl_prefill_logic.dart';
import 'package:habitafrance/presentation/widgets/edl_prefill_banner.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(Widget w) => MaterialApp(home: Scaffold(body: w));

void main() {
  testWidgets('banner : compteur, selo, indication masquée, dossier', (t) async {
    var edited = 0;
    await t.pumpWidget(wrap(EdlPrefillBanner(
      fields: const [
        PrefilledField(key: 'a', label: 'Adresse — Anne', value: '1 rue A', source: PrefillSource.profil, auto: true, preneurId: 1),
        PrefilledField(key: 'b', label: 'Adresse — Bob', source: PrefillSource.profil, hint: kPrefillMasked, preneurId: 2),
      ],
      dossierLabel: dossierIndicator(2),
      onDossier: () {},
      onEdit: (_) => edited++,
    )));
    expect(find.text('1 champ pré-rempli'), findsOneWidget);
    expect(find.text('Pré-rempli'), findsOneWidget);
    expect(find.text(kPrefillMasked), findsOneWidget);
    // Phrase courte (la colonne Locataire est étroite) + action « Saisir ».
    expect(kPrefillMasked, 'Adresse non communiquée');
    expect(kPrefillMasked.length, lessThan(30));
    expect(find.text('Saisir'), findsOneWidget);
    expect(find.text('Dossier : 2 documents partagés'), findsOneWidget);
    await t.tap(find.text('Saisir'));
    expect(edited, 1);
  });

  testWidgets('suggestions candidat : 1 clic, masqué si déjà choisi', (t) async {
    String? picked;
    Future<List<CandidateSuggestion>> loader() async => const [
      CandidateSuggestion(demandeId: 1, locataireId: 'u1', nom: 'Anne', exactChambre: true),
      CandidateSuggestion(demandeId: 2, locataireId: 'u2', nom: 'Bob', exactChambre: true),
    ];
    await t.pumpWidget(wrap(EdlCandidateSuggestions(
      immeubleId: 1, chambreId: 5, selectedIds: const {'u2'},
      loader: loader, onPick: (u) => picked = u.id)));
    await t.pumpAndSettle();
    expect(find.text('Candidat pour cette chambre'), findsOneWidget);
    expect(find.text('Bob'), findsNothing);
    await t.tap(find.text('Anne'));
    expect(picked, 'u1');
  });
}
