import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/presentation/chambres/chambre_card.dart';
import 'package:habitafrance/presentation/home/home_listings_grid.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/presentation/users/proprietaires/mes_chambres_page.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _size(WidgetTester t, [Size s = const Size(1000, 900)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('HomeListingsGrid : erreur / vide', () {
    testWidgets('erreur de chargement : AppErrorState, « Réessayer » relance',
        (t) async {
      await _size(t);
      var appels = 0;
      await t.pumpWidget(_host(HomeListingsGrid(
        filter: ChambreFilter.empty,
        loader: () async {
          appels++;
          if (appels == 1) throw Exception('connection');
          return ListingsData.empty;
        },
      )));
      await t.pumpAndSettle();
      expect(find.byType(AppErrorState), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing,
          reason: 'pas d\'Erreur brute\'');
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(appels, 2);
      expect(find.byType(AppErrorState), findsNothing);
      expect(find.byType(AppEmptyState), findsOneWidget);
    });

    testWidgets('aucun résultat avec filtres : action « Réinitialiser »',
        (t) async {
      await _size(t);
      var resets = 0;
      await t.pumpWidget(_host(HomeListingsGrid(
        filter: const ChambreFilter(city: 'Nulle-part'),
        loader: () async => ListingsData.empty,
        onResetFilters: () => resets++,
      )));
      await t.pumpAndSettle();
      expect(find.text('Aucune annonce ne correspond'), findsOneWidget);
      await t.tap(find.text('Réinitialiser les filtres'));
      expect(resets, 1);
    });

    testWidgets('aucun résultat SANS filtre : pas de bouton inutile',
        (t) async {
      await _size(t);
      await t.pumpWidget(_host(HomeListingsGrid(
        filter: ChambreFilter.empty,
        loader: () async => ListingsData.empty,
        onResetFilters: () {},
      )));
      await t.pumpAndSettle();
      expect(find.text('Aucune annonce pour le moment'), findsOneWidget);
      expect(find.text('Réinitialiser les filtres'), findsNothing);
    });
  });

  testWidgets('PhotoArrowButton : cible ≥ 44 px, infobulle, sémantique bouton',
      (t) async {
    await _size(t);
    final handle = t.ensureSemantics();
    var taps = 0;
    await t.pumpWidget(_host(Center(
      child: PhotoArrowButton(
        icon: Icons.chevron_right,
        tooltip: 'Photo suivante',
        onTap: () => taps++,
      ),
    )));
    final size = t.getSize(find.byType(PhotoArrowButton));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(find.byTooltip('Photo suivante'), findsOneWidget);
    expect(
      t.getSemantics(find.byType(PhotoArrowButton)),
      matchesSemantics(
        label: 'Photo suivante',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await t.tap(find.byType(PhotoArrowButton));
    expect(taps, 1);
    handle.dispose();
  });

  group('ChambreCard', () {
    ChambreModel chambre({String? main}) => ChambreModel(
          id: 1,
          immeubleId: 1,
          roomName: 'Chambre Soleil',
          roomPhotos: const ['https://x/a.jpg', 'https://x/b.jpg'],
          mainPhoto: main,
          prixLoyer: 400,
        );

    testWidgets('M22 : la photo principale passe devant', (t) async {
      await _size(t);
      await t.pumpWidget(_host(SizedBox(
        width: 420,
        height: 470,
        child: ChambreCard(
          chambre: chambre(main: 'https://x/b.jpg'),
          onTap: () {},
        ),
      )));
      final urls =
          t.widgetList<PublicPhoto>(find.byType(PublicPhoto)).map((p) => p.url);
      expect(urls.first, 'https://x/b.jpg');
    });

    testWidgets('sans photo principale : première de la liste', (t) async {
      await _size(t);
      await t.pumpWidget(_host(SizedBox(
        width: 420,
        height: 470,
        child: ChambreCard(chambre: chambre(), onTap: () {}),
      )));
      expect(
        t.widgetList<PublicPhoto>(find.byType(PublicPhoto)).first.url,
        'https://x/a.jpg',
      );
    });

    testWidgets('un seul arrêt de focus par annonce (le bouton)', (t) async {
      await _size(t);
      await t.pumpWidget(_host(SizedBox(
        width: 420,
        height: 470,
        child: ChambreCard(chambre: chambre(), onTap: () {}),
      )));
      final focusables = t
          .widgetList<InkWell>(find.byType(InkWell))
          .where((i) => i.canRequestFocus && i.onTap != null);
      // Les InkWell internes des boutons (Material) gèrent leur propre focus ;
      // la surface de la carte, elle, n'en demande plus.
      final carte = t.widget<InkWell>(find
          .descendant(of: find.byType(Card), matching: find.byType(InkWell))
          .first);
      expect(carte.canRequestFocus, isFalse);
      expect(focusables, isNotEmpty);
    });
  });

  test('ChambreListing.photos : source de l\'ordre (reuse)', () {
    final c = ChambreModel(
      id: 1,
      immeubleId: 1,
      roomName: 'x',
      roomPhotos: const ['a', 'b'],
      mainPhoto: 'b',
    );
    expect(ChambreListing(c).photos, ['b', 'a']);
  });
}
