import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/nav/app_nav_sidebar.dart';

void main() {
  group('NavChild — icône du sous-menu', () {
    test('l’icône fournie est respectée', () {
      final c = NavChild(
        label: 'Thèmes',
        onTap: () {},
        icon: Icons.star,
      );
      expect(c.effectiveIcon, Icons.star);
    });

    test('à défaut, elle est déduite du libellé', () {
      // Barre repliée, on ne voit que l'icône : un repli approximatif vaut
      // mieux qu'une icône neutre partout.
      expect(NavChild(label: 'Thèmes', onTap: () {}).effectiveIcon,
          Icons.palette_outlined);
      expect(NavChild(label: 'Emails administration', onTap: () {}).effectiveIcon,
          Icons.mail_outlined);
      expect(NavChild(label: 'Groupes', onTap: () {}).effectiveIcon,
          Icons.groups_outlined);
      expect(NavChild(label: 'Mes discussions', onTap: () {}).effectiveIcon,
          Icons.chat_bubble_outline);
    });

    test('un libellé inconnu retombe sur une icône neutre, pas au hasard', () {
      expect(NavChild(label: 'Zzz inconnu', onTap: () {}).effectiveIcon,
          Icons.subdirectory_arrow_right);
    });

    test('la déduction ignore la casse et les accents du libellé', () {
      expect(NavChild(label: 'THÈMES', onTap: () {}).effectiveIcon,
          Icons.palette_outlined);
    });
  });

  group('NavEntryTile — accessibilité (M6)', () {
    NavEntry groupe({required bool ouvert}) => NavEntry(
          label: 'Finances',
          icon: Icons.euro,
          selected: ouvert,
          onTap: () {},
          children: [
            NavChild(label: 'Recettes', selected: true, onTap: () {}),
            NavChild(label: 'Factures', onTap: () {}),
          ],
        );

    Future<void> pump(WidgetTester t, List<NavEntry> entries) async {
      t.view.physicalSize = const Size(600, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: Column(children: [
              for (final e in entries)
                NavEntryTile(entry: e, extended: true, onExpandSidebar: () {}),
            ]),
          ),
        ),
      ));
      await t.pump();
    }

    Semantics sem(String label) => (find
            .byWidgetPredicate(
                (w) => w is Semantics && w.properties.label == label)
            .evaluate()
            .first
            .widget as Semantics);

    testWidgets('page courante « sélectionnée », groupe ouvert « déplié »',
        (t) async {
      await pump(t, [groupe(ouvert: true)]);
      expect(sem('Recettes').properties.selected, isTrue);
      expect(sem('Factures').properties.selected, isFalse);
      expect(sem('Recettes').properties.button, isTrue);
      expect(sem('Finances').properties.expanded, isTrue);
    });

    testWidgets('groupe replié : expanded = false, non sélectionné',
        (t) async {
      await pump(t, [groupe(ouvert: false)]);
      expect(sem('Finances').properties.expanded, isFalse);
      expect(sem('Finances').properties.selected, isFalse);
    });

    testWidgets('lignes de menu et de sous-menu ≥ 44 px de haut', (t) async {
      await pump(t, [
        NavEntry(
            label: 'Tableau de bord',
            icon: Icons.dashboard_outlined,
            onTap: () {}),
        groupe(ouvert: true),
      ]);
      for (final label in ['Recettes', 'Factures', 'Tableau de bord']) {
        final h = t
            .getSize(find
                .ancestor(of: find.text(label), matching: find.byType(InkWell))
                .first)
            .height;
        expect(h, greaterThanOrEqualTo(44), reason: label);
      }
    });
  });
}
