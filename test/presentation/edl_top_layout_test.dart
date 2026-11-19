import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/widgets/edl_top_cards_layout.dart';
import 'package:habitafrance/presentation/widgets/form_page_header.dart';

// Fiche d'EDL individuelle (2e test d'usabilité) : à ~1050 px la colonne
// « Locataire » était écrasée et « Finaliser et signer » coupé. Ici : la
// décision de disposition (pure) + le rendu aux trois largeurs de référence.

Widget _card(String label, {double height = 120}) => Container(
  key: ValueKey(label),
  height: height,
  color: const Color(0xFFCCCCCC),
  child: Text(label),
);

Future<void> _pumpAt(WidgetTester tester, double width, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  group('edlTopLayoutFor', () {
    test(
      'individuel : 3 colonnes si large, 2+1 si moyen, empilé si étroit',
      () {
        expect(
          edlTopLayoutFor(1100, hasLocataire: true),
          EdlTopLayout.threeColumns,
        );
        expect(
          edlTopLayoutFor(1049, hasLocataire: true),
          EdlTopLayout.twoPlusOne,
        );
        expect(
          edlTopLayoutFor(750, hasLocataire: true),
          EdlTopLayout.twoPlusOne,
        );
        expect(edlTopLayoutFor(719, hasLocataire: true), EdlTopLayout.stacked);
      },
    );

    test('collectif (sans locataire) : jamais 3 colonnes', () {
      expect(
        edlTopLayoutFor(1600, hasLocataire: false),
        EdlTopLayout.twoPlusOne,
      );
      expect(edlTopLayoutFor(500, hasLocataire: false), EdlTopLayout.stacked);
    });
  });

  group('EdlTopCardsLayout', () {
    for (final w in [700.0, 750.0, 1100.0, 1400.0]) {
      testWidgets('sans overflow à $w px, chaque carte lisible', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          w,
          Padding(
            padding: const EdgeInsets.all(24),
            child: EdlTopCardsLayout(
              bien: _card('bien'),
              locataire: _card('locataire'),
              dates: _card('dates'),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final loc = tester.getSize(find.byKey(const ValueKey('locataire')));
        // La carte Locataire ne doit jamais être écrasée (le bug : ~170 px).
        expect(loc.width, greaterThanOrEqualTo(300), reason: 'w=$w');
      });
    }

    testWidgets('700 px : cartes empilées (même abscisse)', (tester) async {
      await _pumpAt(
        tester,
        700,
        EdlTopCardsLayout(
          bien: _card('bien'),
          locataire: _card('locataire'),
          dates: _card('dates'),
        ),
      );
      final b = tester.getTopLeft(find.byKey(const ValueKey('bien')));
      final l = tester.getTopLeft(find.byKey(const ValueKey('locataire')));
      final d = tester.getTopLeft(find.byKey(const ValueKey('dates')));
      expect(l.dx, b.dx);
      expect(d.dx, b.dx);
      expect(l.dy, greaterThan(b.dy));
      expect(d.dy, greaterThan(l.dy));
    });

    testWidgets('1400 px : 3 colonnes sur une ligne', (tester) async {
      await _pumpAt(
        tester,
        1400,
        EdlTopCardsLayout(
          bien: _card('bien'),
          locataire: _card('locataire'),
          dates: _card('dates'),
        ),
      );
      final b = tester.getTopLeft(find.byKey(const ValueKey('bien')));
      final l = tester.getTopLeft(find.byKey(const ValueKey('locataire')));
      final d = tester.getTopLeft(find.byKey(const ValueKey('dates')));
      expect(l.dy, b.dy);
      expect(d.dy, b.dy);
    });

    testWidgets('900 px : BIEN | LOCATAIRE puis DATES pleine largeur', (
      tester,
    ) async {
      await _pumpAt(
        tester,
        900,
        EdlTopCardsLayout(
          bien: _card('bien'),
          locataire: _card('locataire'),
          dates: _card('dates'),
        ),
      );
      final b = tester.getTopLeft(find.byKey(const ValueKey('bien')));
      final l = tester.getTopLeft(find.byKey(const ValueKey('locataire')));
      final d = tester.getTopLeft(find.byKey(const ValueKey('dates')));
      expect(l.dy, b.dy);
      expect(d.dy, greaterThan(b.dy));
      expect(tester.getSize(find.byKey(const ValueKey('dates'))).width, 900);
    });
  });

  group('Barre d\'actions de la fiche (wrapTrailing)', () {
    Widget bar() => FormPageHeader(
      title: 'EDL — Immeuble test · Chambre 1',
      wrapTrailing: true,
      trailing: FormHeaderActions(
        onSave: () {},
        onClose: () {},
        extraActions: [
          OutlinedButton(onPressed: () {}, child: const Text('Vue détaillée')),
          OutlinedButton(onPressed: () {}, child: const Text('Document')),
          OutlinedButton(
            onPressed: () {},
            child: const Text('Dossier du locataire'),
          ),
          FilledButton(
            onPressed: () {},
            child: const Text('Finaliser et signer'),
          ),
        ],
      ),
    );

    for (final w in [700.0, 1054.0, 1400.0]) {
      testWidgets('à $w px : aucun overflow, « Finaliser et signer » visible', (
        tester,
      ) async {
        await _pumpAt(tester, w, bar());
        expect(tester.takeException(), isNull);
        final r = tester.getRect(find.text('Finaliser et signer'));
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(w), reason: 'bouton coupé à $w');
        // Toutes les actions restent à l'écran.
        for (final label in ['Enregistrer', 'Fermer', 'Document']) {
          expect(tester.getRect(find.text(label)).right, lessThanOrEqualTo(w));
        }
      });
    }

    testWidgets('la barre garde au moins la hauteur d\'un bouton standard', (
      tester,
    ) async {
      await _pumpAt(
        tester,
        1400,
        const AppTopBar(
          title: 'Titre',
          trailing: SizedBox(),
          wrapTrailing: true,
        ),
      );
      expect(
        tester.getSize(find.byType(AppTopBar)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });
}
