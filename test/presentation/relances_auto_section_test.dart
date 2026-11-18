import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/proprietaire_settings.dart';
import 'package:habitafrance/presentation/widgets/relances_auto_section.dart';

Future<void> _pump(WidgetTester tester, Widget section) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: section)),
    ),
  );
}

Switch _switch(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch));

void main() {
  group('ProprietaireSettings', () {
    test('ligne absente → relances activées (défaut)', () {
      expect(ProprietaireSettings.fromMap(null).relancesAuto, isTrue);
      expect(ProprietaireSettings.defaults.relancesAuto, isTrue);
    });

    test('seul un false explicite coupe les relances', () {
      expect(
        ProprietaireSettings.fromMap({'relances_auto': false}).relancesAuto,
        isFalse,
      );
      expect(
        ProprietaireSettings.fromMap({'relances_auto': true}).relancesAuto,
        isTrue,
      );
      expect(
        ProprietaireSettings.fromMap(<String, dynamic>{}).relancesAuto,
        isTrue,
      );
      expect(
        ProprietaireSettings.fromMap({'relances_auto': null}).relancesAuto,
        isTrue,
      );
      expect(
        ProprietaireSettings.fromMap({'relances_auto': 'false'}).relancesAuto,
        isTrue,
      );
    });

    test('toUpsert écrit owner_id + relances_auto, rien d\'autre', () {
      expect(
        const ProprietaireSettings(relancesAuto: false).toUpsert('uid-1'),
        {'owner_id': 'uid-1', 'relances_auto': false},
      );
    });
  });

  group('RelancesAutoSection', () {
    testWidgets('activé par défaut, avec l\'explication de ce qui est envoyé',
        (tester) async {
      await _pump(
        tester,
        RelancesAutoSection(
          load: () async => ProprietaireSettings.defaults,
          save: (v) async => ProprietaireSettings(relancesAuto: v),
        ),
      );
      await tester.pump();

      expect(find.text('Relances automatiques'), findsOneWidget);
      expect(_switch(tester).value, isTrue);
      expect(find.text('Activé'), findsOneWidget);
      expect(find.textContaining('3 jours avant une échéance'), findsOneWidget);
      expect(find.textContaining('une fois tous les 7 jours'), findsOneWidget);
      expect(find.textContaining('désactiver ce suivi'), findsOneWidget);
    });

    testWidgets('interrupteur figé tant que le réglage n\'est pas lu',
        (tester) async {
      final c = Completer<ProprietaireSettings>();
      await _pump(tester, RelancesAutoSection(load: () => c.future));

      expect(_switch(tester).onChanged, isNull);
      expect(find.text('Chargement…'), findsOneWidget);

      c.complete(const ProprietaireSettings(relancesAuto: false));
      await tester.pump();
      expect(_switch(tester).value, isFalse);
      expect(_switch(tester).onChanged, isNotNull);
    });

    testWidgets('désactiver enregistre immédiatement', (tester) async {
      final saved = <bool>[];
      await _pump(
        tester,
        RelancesAutoSection(
          load: () async => ProprietaireSettings.defaults,
          save: (v) async {
            saved.add(v);
            return ProprietaireSettings(relancesAuto: v);
          },
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(saved, [false]);
      expect(_switch(tester).value, isFalse);
      expect(find.text('Désactivé — rien n\'est envoyé'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('échec d\'enregistrement → retour à l\'état réel + message',
        (tester) async {
      await _pump(
        tester,
        RelancesAutoSection(
          load: () async => ProprietaireSettings.defaults,
          save: (v) async => throw Exception('réseau'),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(_switch(tester).value, isTrue);
      expect(
        find.textContaining('Impossible d\'enregistrer ce réglage'),
        findsOneWidget,
      );
      // Le détail technique de l'erreur n'est pas affiché.
      expect(find.textContaining('réseau'), findsNothing);
    });

    testWidgets('échec de lecture → pas d\'interrupteur trompeur, « Réessayer »',
        (tester) async {
      var calls = 0;
      await _pump(
        tester,
        RelancesAutoSection(
          load: () async {
            calls++;
            if (calls == 1) throw Exception('hors ligne');
            return const ProprietaireSettings(relancesAuto: false);
          },
        ),
      );
      await tester.pump();

      expect(find.byType(Switch), findsNothing);
      expect(find.text('Réglage indisponible pour le moment.'), findsOneWidget);

      await tester.tap(find.text('Réessayer'));
      await tester.pump();
      await tester.pump();

      expect(_switch(tester).value, isFalse);
    });
  });
}
