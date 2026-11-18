import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';

/// Ouvre le dialogue depuis un bouton et expose le résultat dans [out].
Future<void> _open(
  WidgetTester t,
  List<bool> out, {
  bool destructive = false,
}) async {
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            out.add(await showConfirmDialog(
              context,
              title: 'Supprimer ce document ?',
              message: '« rib.pdf » sera supprimé définitivement.',
              confirmLabel: 'Supprimer',
              destructive: destructive,
              confirmKey: const ValueKey('confirmer'),
            ));
          },
          child: const Text('ouvrir'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('ouvrir'));
  await t.pumpAndSettle();
}

void main() {
  group('showConfirmDialog', () {
    testWidgets('affiche titre, message et les deux boutons', (t) async {
      final out = <bool>[];
      await _open(t, out, destructive: true);
      expect(find.text('Supprimer ce document ?'), findsOneWidget);
      expect(find.textContaining('rib.pdf'), findsOneWidget);
      expect(find.text('Annuler'), findsOneWidget);
      expect(find.byKey(const ValueKey('confirmer')), findsOneWidget);
      expect(out, isEmpty, reason: 'rien avant le choix');
    });

    testWidgets('confirmer retourne true', (t) async {
      final out = <bool>[];
      await _open(t, out, destructive: true);
      await t.tap(find.byKey(const ValueKey('confirmer')));
      await t.pumpAndSettle();
      expect(out, [true]);
    });

    testWidgets('annuler retourne false', (t) async {
      final out = <bool>[];
      await _open(t, out);
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(out, [false]);
    });

    testWidgets('fermer à côté du dialogue retourne false (jamais null)',
        (t) async {
      final out = <bool>[];
      await _open(t, out, destructive: true);
      await t.tapAt(const Offset(5, 5)); // barrière
      await t.pumpAndSettle();
      expect(out, [false]);
    });
  });
}
