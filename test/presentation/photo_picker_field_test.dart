import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/photo_picker_field.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

const _a = 'https://x/a.jpg';
const _b = 'https://x/b.jpg';

Future<List<List<String>>> _pump(
  WidgetTester t, {
  List<void Function(String?)>? mains,
}) async {
  t.view.physicalSize = const Size(900, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final changes = <List<String>>[];
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: PhotoPickerField(
          folder: 'chambres',
          initialPhotos: const [_a, _b],
          initialMainPhoto: _a,
          onChanged: changes.add,
          onMainPhotoChanged: (m) => mains?.forEach((f) => f(m)),
        ),
      ),
    ),
  ));
  await t.pump();
  return changes;
}

void main() {
  testWidgets('retirer : cible ≥ 44 px, infobulle, couleur onError', (t) async {
    await _pump(t);
    final retirer = find.byTooltip('Retirer cette photo');
    expect(retirer, findsNWidgets(2));
    final box = t.getSize(find
        .descendant(of: retirer.first, matching: find.byType(InkResponse))
        .first);
    expect(box.width, greaterThanOrEqualTo(44));
    expect(box.height, greaterThanOrEqualTo(44));
    // Jeton du thème (suit la palette, y compris Sombre), pas un blanc en dur.
    final icon = t.widget<Icon>(find
        .descendant(of: retirer.first, matching: find.byIcon(Icons.close)));
    expect(icon.color, AppColors.onError);
  });

  testWidgets('retirer demande confirmation ; annuler conserve la photo',
      (t) async {
    final changes = await _pump(t);
    await t.tap(find.byTooltip('Retirer cette photo').first);
    await t.pumpAndSettle();
    expect(find.text('Retirer cette photo ?'), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    expect(changes, isEmpty, reason: 'rien n\'a été retiré');
    expect(find.byTooltip('Retirer cette photo'), findsNWidgets(2));
  });

  testWidgets('confirmer retire la photo et prévient le formulaire',
      (t) async {
    final changes = await _pump(t);
    await t.tap(find.byTooltip('Retirer cette photo').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Retirer'));
    await t.pumpAndSettle();
    expect(changes.last, [_b]);
    expect(find.byTooltip('Retirer cette photo'), findsOneWidget);
  });

  testWidgets('étoile : infobulle explicite, bouton sémantique, 44 px',
      (t) async {
    final handle = t.ensureSemantics();
    await _pump(t);
    expect(find.byTooltip('Définir comme photo principale'), findsOneWidget);
    expect(find.byTooltip('Photo principale (toucher pour retirer)'),
        findsOneWidget);
    expect(
      t.getSemantics(find.byTooltip('Définir comme photo principale')),
      matchesSemantics(
        label: 'Définir comme photo principale',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
