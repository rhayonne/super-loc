import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/photo_carousel.dart';
import 'package:material_ui/material_ui.dart';

const _photos = ['https://x/a.jpg', 'https://x/b.jpg', 'https://x/c.jpg'];

Future<void> _pump(
  WidgetTester t, {
  bool reduceMotion = false,
  List<String> photos = _photos,
}) async {
  t.view.physicalSize = const Size(900, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(900, 700),
        disableAnimations: reduceMotion,
      ),
      child: Scaffold(body: PhotoCarousel(photos: photos, height: 300)),
    ),
  ));
  await t.pump();
}

Finder get _barre => find.byType(LinearProgressIndicator);

void main() {
  testWidgets('flèches : infobulle + cible ≥ 44 px', (t) async {
    await _pump(t);
    for (final tip in ['Photo précédente', 'Photo suivante']) {
      final f = find.byTooltip(tip);
      expect(f, findsOneWidget, reason: tip);
      final size = t.getSize(find.ancestor(
          of: f, matching: find.byType(IconButton)).first);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
  });

  testWidgets('défilement auto actif : barre de progression + bouton pause',
      (t) async {
    await _pump(t);
    expect(_barre, findsOneWidget);
    expect(find.byTooltip('Mettre en pause le défilement des photos'),
        findsOneWidget);
  });

  testWidgets('pause : la barre disparaît ; lecture : elle revient', (t) async {
    await _pump(t);
    await t.tap(find.byTooltip('Mettre en pause le défilement des photos'));
    await t.pump();
    expect(_barre, findsNothing);
    expect(find.byTooltip('Reprendre le défilement des photos'),
        findsOneWidget);
    await t.tap(find.byTooltip('Reprendre le défilement des photos'));
    await t.pump();
    expect(_barre, findsOneWidget);
  });

  testWidgets('pause : 6 s plus tard la photo n\'a PAS changé', (t) async {
    await _pump(t);
    await t.tap(find.byTooltip('Mettre en pause le défilement des photos'));
    await t.pump();
    await t.pump(const Duration(seconds: 6));
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('auto : 5 s plus tard on passe à la photo suivante', (t) async {
    await _pump(t);
    await t.pump(const Duration(seconds: 5, milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('animations réduites : aucun défilement ni barre ni pause',
      (t) async {
    await _pump(t, reduceMotion: true);
    expect(_barre, findsNothing);
    expect(find.byTooltip('Mettre en pause le défilement des photos'),
        findsNothing);
    await t.pump(const Duration(seconds: 7));
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('une seule photo : ni flèches, ni pause, ni barre', (t) async {
    await _pump(t, photos: const ['https://x/a.jpg']);
    expect(find.byTooltip('Photo suivante'), findsNothing);
    expect(_barre, findsNothing);
  });

  testWidgets('plein écran : → / ← changent de photo, Échap ferme', (t) async {
    await _pump(t, reduceMotion: true);
    await t.tapAt(const Offset(450, 150));
    await t.pumpAndSettle();
    expect(find.byTooltip('Fermer la photo en plein écran'), findsOneWidget);
    expect(find.text('1 / 3'), findsWidgets);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.text('2 / 3'), findsWidgets);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(find.text('1 / 3'), findsWidgets);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byTooltip('Fermer la photo en plein écran'), findsNothing);
  });
}
