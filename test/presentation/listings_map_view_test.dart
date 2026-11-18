import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/presentation/home/listings_map_card.dart';
import 'package:habitafrance/presentation/home/listings_map_hero_card.dart';
import 'package:habitafrance/presentation/home/listings_map_view.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';

ChambreListing _chambre(int id, {double? lat = 49.17, double? lon = -0.35}) =>
    ChambreListing(
      ChambreModel(
        id: id,
        immeubleId: 1,
        roomName: 'Chambre $id',
        immeubleName: 'Résidence',
        immeubleCity: 'Caen',
        immeubleRegion: 'Normandie',
        prixLoyer: 480,
        immeubleLatitude: lat,
        immeubleLongitude: lon,
        immeubleBailIndividuel: true,
      ),
    );

ImmeubleListing _immeuble(int id) => ImmeubleListing(
  ImmeublesModel(
    id: id,
    name: 'Immeuble $id',
    city: 'Lyon',
    latitude: 45.75,
    longitude: 4.85,
    bailLocation: true,
  ),
);

/// Un immeuble posé où l'on veut — pour les scénarios qui ont besoin de deux
/// biens *voisins* (après un zoom sur l'un, l'autre doit rester à l'écran).
ImmeubleListing _immeubleAt(int id, {required double lat, required double lon}) =>
    ImmeubleListing(
      ImmeublesModel(
        id: id,
        name: 'Immeuble $id',
        city: 'Caen',
        latitude: lat,
        longitude: lon,
        bailLocation: true,
      ),
    );

Future<void> _pump(
  WidgetTester tester,
  List<ListingItem> items, {
  Size taille = const Size(1200, 800),
  String query = '',
  String? focusMapKey,
}) async {
  tester.view.physicalSize = taille;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListingsMapView(
          items: items,
          filter: ChambreFilter.empty,
          searchQuery: query,
          focusMapKey: focusMapKey,
        ),
      ),
    ),
  );
  // `pump` seul, en plusieurs passes : la carte lance des requêtes de tuiles
  // qui n'aboutissent pas en test (le client HTTP de flutter_test répond
  // 400), donc `pumpAndSettle` attendrait indéfiniment. Le cadrage initial
  // (`_onMapReady` → `_scheduleFrame` → `_fitTo`) traverse deux phases de
  // post-frame callbacks — une seule passe de `pump` ne suffit pas à
  // atteindre la position stabilisée du marqueur.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

/// La caméra réellement appliquée à la carte (position + zoom), lue depuis un
/// descendant de `FlutterMap` — c'est le seul point d'observation : l'état du
/// `MapController` n'est pas exposé par le widget.
MapCamera _camera(WidgetTester tester) =>
    MapCamera.of(tester.element(find.byType(MarkerClusterLayerWidget)));

/// Tape un widget puis laisse le popup (fondu + repositionnement) se stabiliser.
Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder, warnIfMissed: false);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('ListingsMapView — les points et leur regroupement', () {
    testWidgets('monte sans erreur et pose une couche de regroupement',
        (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2), _immeuble(3)]);
      expect(tester.takeException(), isNull);
      // C'est cette couche qui fond plusieurs biens proches en une pastille
      // cliquable, et qui zoome au clic (`zoomToBoundsOnClick`).
      expect(find.byType(MarkerClusterLayerWidget), findsOneWidget);
    });

    testWidgets('compte les biens réellement placés', (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2)]);
      expect(find.text('2 biens sur la carte'), findsOneWidget);
    });

    testWidgets('annonce sans détour les biens non localisables',
        (tester) async {
      // Une adresse non géocodée ne peut pas être placée. Le dire évite de
      // laisser croire que la carte montre tout.
      await _pump(tester, [
        _chambre(1),
        _chambre(2, lat: null, lon: null),
      ]);
      expect(
        find.text('1 bien sur la carte · 1 sans adresse localisée'),
        findsOneWidget,
      );
    });

    testWidgets('aucune annonce → message, pas une carte muette',
        (tester) async {
      await _pump(tester, const []);
      expect(find.textContaining('Aucune annonce'), findsOneWidget);
    });
  });

  group('ListingsMapView — contrôles', () {
    testWidgets('zoom + / − et sélecteur de fond de carte sont présents',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.remove), findsOneWidget);
      // Sélecteur de fond de carte : icône du style courant (« Plan » par
      // défaut) derrière l'infobulle « Fond de carte ».
      expect(find.byTooltip('Fond de carte'), findsOneWidget);
      expect(find.byIcon(Icons.map_outlined), findsOneWidget);
    });

    testWidgets('ouvrir le sélecteur propose Plan / Satellite / Relief',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      await _tapAndSettle(tester, find.byTooltip('Fond de carte'));
      expect(find.text('Plan'), findsOneWidget);
      expect(find.text('Satellite'), findsOneWidget);
      expect(find.text('Relief'), findsOneWidget);
    });

    testWidgets('taper « Satellite » change le fond sans exception',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      await _tapAndSettle(tester, find.byTooltip('Fond de carte'));
      await _tapAndSettle(tester, find.text('Satellite'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('les boutons de zoom ne lèvent pas d’exception',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      await _tapAndSettle(tester, find.byIcon(Icons.add));
      await _tapAndSettle(tester, find.byIcon(Icons.remove));
      expect(tester.takeException(), isNull);
    });
  });

  group('ListingsMapView — popup (fiche au-dessus du marqueur)', () {
    testWidgets('cliquer un marqueur ouvre sa fiche sans exception',
        (tester) async {
      // C'est exactement le scénario qui plante sans `PopupScope` autour de
      // la carte (voir la doc de `ListingsMapView`) : un marqueur seul,
      // simple tap, aucun geste additionnel.
      await _pump(tester, [_chambre(1)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      expect(tester.takeException(), isNull);
      expect(find.byType(ListingMapCard), findsOneWidget);
      expect(find.text('Chambre 1'), findsOneWidget);
    });

    testWidgets('« Voir sur la carte » centre et ouvre la fiche du bien visé',
        (tester) async {
      var ouvert = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingsMapView(
              items: [_chambre(1), _chambre(2)],
              filter: ChambreFilter.empty,
              focusMapKey: ListingKeys.chambre(2),
              onTapChambre: (_) => ouvert++,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      // La fiche de la chambre visée doit être ouverte d'elle-même.
      expect(find.text('Chambre 2'), findsOneWidget);

      await tester.tap(find.text('Voir détails'));
      expect(ouvert, 1);
    });

    testWidgets('une clé de focus introuvable ne fait rien planter',
        (tester) async {
      await _pump(
        tester,
        [_chambre(1)],
        focusMapKey: ListingKeys.chambre(999),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ListingMapCard), findsNothing);
    });
  });

  group('ListingsMapView — hero-carrousel (plusieurs chambres du même immeuble)', () {
    // `_chambre` (voir le haut du fichier) fixe `immeubleId: 1` pour toutes
    // les instances — deux appels partagent donc le même immeuble par
    // construction, exactement le scénario du regroupement.

    testWidgets('un seul marqueur pour deux chambres du même immeuble',
        (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2)]);
      expect(tester.takeException(), isNull);
      // Une seule épingle « Colocation » — pas deux superposées au même point.
      expect(find.byTooltip('Colocation (2 chambres)'), findsOneWidget);
    });

    testWidgets('cliquer ce marqueur ouvre le hero, pas la fiche simple',
        (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation (2 chambres)'));
      expect(tester.takeException(), isNull);
      expect(find.byType(ListingMapHeroCard), findsOneWidget);
      // La 1ère page du carrousel est affichée d'entrée.
      expect(find.text('Chambre 1'), findsOneWidget);
    });

    testWidgets('un immeuble à une seule annonce garde la fiche simple',
        (tester) async {
      await _pump(tester, [_immeuble(9)]);
      await _tapAndSettle(tester, find.byTooltip('Location'));
      expect(find.byType(ListingMapHeroCard), findsNothing);
      expect(find.byType(ListingMapCard), findsOneWidget);
    });

    testWidgets('le hero loge puces + prix sans débordement', (tester) async {
      ChambreListing longue(int id) => ChambreListing(
        ChambreModel(
          id: id,
          immeubleId: 1,
          roomName: 'Chambre $id',
          m2: 12,
          prixLoyer: 450.5,
          depotGarantieMois: 1.5,
          dureeBailMois: 12,
          immeubleLocationMeuble: false,
          immeubleName: 'Résidence au nom vraiment très long du centre-ville',
          immeubleCity: 'Saint-Germain-la-Blanche-Herbe',
          immeubleLatitude: 49.17,
          immeubleLongitude: -0.35,
          immeubleBailIndividuel: true,
        ),
      );
      await _pump(tester, [longue(1), longue(2)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation (2 chambres)'));
      expect(tester.takeException(), isNull);
      expect(find.byType(ListingMapHeroCard), findsOneWidget);
      expect(find.text('12 m²'), findsOneWidget);
    });

    testWidgets('un seul bouton fermer pour tout le groupe', (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation (2 chambres)'));
      // Pas un par page (ListingMapCard imbriquée) + un pour le hero : un
      // seul, celui du hero. Recherche scopée au hero — la carte porte aussi
      // un « Fermer » propre à `RichAttributionWidget` (attribution IGN),
      // sans rapport avec cette fiche.
      expect(
        find.descendant(
          of: find.byType(ListingMapHeroCard),
          matching: find.byTooltip('Fermer'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('glisser le carrousel montre l’autre chambre', (tester) async {
      await _pump(tester, [_chambre(1), _chambre(2)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation (2 chambres)'));
      expect(find.text('Chambre 1'), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-400, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Chambre 2'), findsOneWidget);
      expect(find.text('Chambre 1'), findsNothing);
    });
  });

  group('ListingsMapView — Itinéraire', () {
    testWidgets('le bouton « Itinéraire » ouvre le dialogue de départ', (
      tester,
    ) async {
      await _pump(tester, [_chambre(1)]);
      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      expect(find.text('Itinéraire'), findsOneWidget);

      await tester.tap(find.text('Itinéraire'));
      await tester.pumpAndSettle();
      expect(find.text("D'où partez-vous ?"), findsOneWidget);
    });

    testWidgets(
      'apparaît aussi sur chaque page du hero-carrousel (plusieurs chambres)',
      (tester) async {
        await _pump(tester, [_chambre(1), _chambre(2)]);
        await _tapAndSettle(tester, find.byTooltip('Colocation (2 chambres)'));
        expect(find.text('Itinéraire'), findsOneWidget);
      },
    );
  });

  group('ListingsMapView — zoom sur le bien, puis retour', () {
    testWidgets('cliquer un marqueur zoome sur le quartier du bien',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      final avant = _camera(tester).zoom;
      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      expect(_camera(tester).zoom, greaterThan(avant));
    });

    testWidgets('fermer la fiche rend la vue d’avant le zoom', (tester) async {
      await _pump(tester, [_chambre(1)]);
      final avant = _camera(tester);
      final zoomAvant = avant.zoom;
      final centreAvant = avant.center;

      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      expect(_camera(tester).zoom, isNot(zoomAvant));

      await _tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(ListingMapCard),
          matching: find.byTooltip('Fermer'),
        ),
      );
      expect(_camera(tester).zoom, zoomAvant);
      expect(_camera(tester).center.latitude, closeTo(centreAvant.latitude, 1e-6));
      expect(
        _camera(tester).center.longitude,
        closeTo(centreAvant.longitude, 1e-6),
      );
    });

    testWidgets('enchaîner deux fiches ramène à la vue d’ensemble de départ',
        (tester) async {
      // Deux biens voisins (≈ 100 m) : après le zoom sur le premier, le
      // second est toujours à l'écran, donc cliquable.
      await _pump(
        tester,
        [_chambre(1), _immeubleAt(2, lat: 49.1735, lon: -0.3455)],
        // Une recherche cadre sur les deux : ils sont alors assez éloignés
        // à l'écran pour ne pas être regroupés en une seule pastille, et
        // assez proches pour rester tous deux visibles après le zoom sur le
        // premier.
        query: 'Caen',
      );
      final zoomAvant = _camera(tester).zoom;

      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      await _tapAndSettle(tester, find.byTooltip('Location'));
      await _tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(ListingMapCard),
          matching: find.byTooltip('Fermer'),
        ),
      );
      expect(_camera(tester).zoom, zoomAvant);
    });
  });

  group('ListingsMapView — encombrement des pastilles', () {
    testWidgets('les boutons de carte font 40 px (taille cartes.gouv.fr)',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      for (final icone in [Icons.add, Icons.remove]) {
        final boite = find
            .ancestor(of: find.byIcon(icone), matching: find.byType(SizedBox))
            .first;
        expect(tester.getSize(boite).width, 40);
      }
    });

    testWidgets('le compteur épouse son texte, il ne s’étire pas',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      final texte = find.textContaining('sur la carte');
      final pastille = find
          .ancestor(of: texte, matching: find.byType(Container))
          .first;
      final largeurTexte = tester.getSize(texte).width;
      // La pastille = le texte + son padding, pas la largeur plafond (280).
      expect(tester.getSize(pastille).width, lessThan(largeurTexte + 40));
    });

    testWidgets('le message d’aide reste borné en largeur', (tester) async {
      await _pump(tester, [_chambre(1)]);
      final texte = find.textContaining('Recherchez une ville');
      final bandeau = find
          .ancestor(of: texte, matching: find.byType(Container))
          .first;
      expect(tester.getSize(bandeau).width, lessThanOrEqualTo(380));
    });
  });

  group('ListingsMapView — recadrage après un changement de filtre', () {
    Future<void> rebuild(WidgetTester tester, List<ListingItem> items) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingsMapView(items: items, filter: ChambreFilter.empty),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('l’ouverture reste la vue France entière', (tester) async {
      await _pump(tester, [_chambre(1)]);
      expect(_camera(tester).zoom, closeTo(5.4, 0.01));
    });

    testWidgets('un filtre qui vide la carte ne bouge pas la vue ; '
        'le retirer recadre sur les biens revenus', (tester) async {
      await _pump(tester, [_chambre(1)]);
      final avant = _camera(tester);

      // Filtre « Non meublée » : plus aucun bien.
      await rebuild(tester, const []);
      expect(tester.takeException(), isNull);
      expect(_camera(tester).zoom, closeTo(avant.zoom, 0.01));
      expect(_camera(tester).center.latitude,
          closeTo(avant.center.latitude, 0.001));

      // Filtre retiré : la carte revient sur le bien (Caen).
      await rebuild(tester, [_chambre(1)]);
      expect(tester.takeException(), isNull);
      final apres = _camera(tester);
      expect(apres.center.latitude, closeTo(49.17, 0.01));
      expect(apres.center.longitude, closeTo(-0.35, 0.01));
      expect(apres.zoom, greaterThan(10));
    });

    testWidgets('même nombre de biens mais pas les mêmes → recadre aussi',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      await rebuild(tester, [_immeuble(3)]); // Lyon
      final cam = _camera(tester);
      expect(cam.center.latitude, closeTo(45.75, 0.01));
      expect(cam.center.longitude, closeTo(4.85, 0.01));
    });

    testWidgets('une reconstruction sans changement ne bouge rien',
        (tester) async {
      await _pump(tester, [_chambre(1), _immeuble(3)]);
      final avant = _camera(tester);
      await rebuild(tester, [_chambre(1), _immeuble(3)]);
      expect(_camera(tester).zoom, closeTo(avant.zoom, 0.01));
    });
  });

  group('ListingsMapView — message d\'aide', () {
    testWidgets('s’efface tant qu’une fiche est ouverte, puis revient',
        (tester) async {
      await _pump(tester, [_chambre(1)]);
      expect(find.textContaining('Recherchez une ville'), findsOneWidget);
      await _tapAndSettle(tester, find.byTooltip('Colocation'));
      expect(find.byType(ListingMapCard), findsOneWidget);
      expect(find.textContaining('Recherchez une ville'), findsNothing);
      await _tapAndSettle(tester, find.byTooltip('Fermer').first);
      expect(find.textContaining('Recherchez une ville'), findsOneWidget);
    });

    testWidgets('apparaît quand la recherche est vide', (tester) async {
      await _pump(tester, [_chambre(1), _immeuble(2)]);
      expect(
        find.textContaining('Recherchez une ville'),
        findsOneWidget,
      );
    });

    testWidgets('disparaît dès qu\'une recherche est tapée', (tester) async {
      await _pump(tester, [_chambre(1)], query: 'Caen');
      expect(find.textContaining('Recherchez une ville'), findsNothing);
    });
  });

  group('ListingsMapView — responsive', () {
    for (final (nom, taille) in [
      ('téléphone', Size(360, 640)),
      ('tablette', Size(800, 1000)),
      ('bureau', Size(1400, 900)),
    ]) {
      testWidgets('se monte sans débordement — $nom', (tester) async {
        await _pump(tester, [_chambre(1), _immeuble(2)], taille: taille);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('ListingMapCard — l’aperçu au clic sur un point', () {
    testWidgets('montre l’intitulé, le lieu, le prix et un carrousel',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingMapCard(
              item: _chambre(1),
              onClose: () {},
              onOpen: () {},
            ),
          ),
        ),
      );
      expect(find.text('Chambre 1'), findsOneWidget);
      expect(find.text('Résidence · Caen'), findsOneWidget);
      expect(find.textContaining('/ mois'), findsOneWidget);
      expect(find.text('Voir détails'), findsOneWidget);
    });

    testWidgets('prix au format de ChambreCard, puces et disponibilité',
        (tester) async {
      final item = ChambreListing(
        ChambreModel(
          id: 7,
          immeubleId: 1,
          roomName: 'Chambre Rue',
          m2: 14,
          prixLoyer: 450,
          depotGarantieMois: 1,
          dureeBailMois: 12,
          immeubleLocationMeuble: true,
          immeubleName: 'Résidence',
          immeubleCity: 'Caen',
          immeubleLatitude: 49.17,
          immeubleLongitude: -0.35,
          immeubleBailIndividuel: true,
          estLoue: true,
        ),
        disponibilite: ChambreDisponibiliteModel(
          chambreId: 7,
          disponible: false,
          dateDisponible: DateTime(2027, 11, 30),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingMapCard(item: item, onClose: () {}, onOpen: () {}),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // « 450 € / mois », pas « 450,00 € / mois ».
      expect(find.textContaining('450,00'), findsNothing);
      expect(find.textContaining('450'), findsOneWidget);
      expect(find.text('14 m²'), findsOneWidget);
      expect(find.text('Meublée'), findsOneWidget);
      expect(find.text('Libre à partir du 01/12/2027'), findsOneWidget);
      // Une puce épouse son texte (pas étirée à la largeur de la carte).
      expect(tester.getSize(find.text('14 m²')).width, lessThan(80));
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('14 m²'),
                    matching: find.byType(Container),
                  )
                  .first,
            )
            .width,
        lessThan(100),
      );
    });

    testWidgets('sans disponibilité chargée : statut déduit de est_loue',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingMapCard(
              item: _chambre(1),
              onClose: () {},
              onOpen: () {},
            ),
          ),
        ),
      );
      expect(find.text('Disponible'), findsOneWidget);
      // Un immeuble entier n'a pas de badge de disponibilité.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingMapCard(
              item: _immeuble(9),
              onClose: () {},
              onOpen: () {},
            ),
          ),
        ),
      );
      expect(find.text('Disponible'), findsNothing);
      expect(find.textContaining('/ mois'), findsNothing);
    });

    testWidgets('« Voir détails » et « Fermer » notifient', (tester) async {
      var ouvert = false;
      var ferme = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListingMapCard(
              item: _immeuble(9),
              onClose: () => ferme = true,
              onOpen: () => ouvert = true,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Voir détails'));
      await tester.tap(find.byTooltip('Fermer'));
      expect(ouvert, isTrue);
      expect(ferme, isTrue);
    });

    testWidgets('sur téléphone la fiche ne déborde pas', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ListingMapCard(
                item: _chambre(1),
                maxWidth: 300,
                onClose: () {},
                onOpen: () {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(ListingMapCard)).width,
        lessThanOrEqualTo(360),
      );
    });
  });
}
