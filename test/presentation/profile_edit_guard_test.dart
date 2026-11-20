import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/profile_edit_guard.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('profileEditIsDirty', () {
    test('rien ne change : pas de modification', () {
      expect(
        profileEditIsDirty(
          name: 'Paul Bailleur',
          savedName: 'Paul Bailleur',
          phone: '+33612345678',
          savedPhone: '+33612345678',
          dob: DateTime(1990, 5, 3),
          savedDob: DateTime(1990, 5, 3, 12),
        ),
        isFalse,
      );
    });

    test('espaces de bord, séparateurs, vide = null : ignorés', () {
      expect(
        profileEditIsDirty(
          name: '  Paul  ',
          savedName: 'Paul',
          phone: null,
          savedPhone: '',
        ),
        isFalse,
      );
      expect(
        profileEditIsDirty(
          name: 'Paul',
          savedName: 'Paul',
          phone: '+33612345678',
          savedPhone: '+33 6 12 34 56 78',
        ),
        isFalse,
      );
    });

    test('numéro hérité (06…) = même numéro normalisé par le champ', () {
      expect(
        profileEditIsDirty(
          name: 'Paul',
          savedName: 'Paul',
          phone: '+33612345678',
          savedPhone: '0612345678',
        ),
        isFalse,
      );
    });

    test('nom, téléphone ou date de naissance modifiés : modifications', () {
      expect(
        profileEditIsDirty(name: 'Paula', savedName: 'Paul'),
        isTrue,
      );
      expect(
        profileEditIsDirty(
            name: 'Paul', savedName: 'Paul', phone: '+33611111111'),
        isTrue,
      );
      expect(
        profileEditIsDirty(
            name: 'Paul', savedName: 'Paul', savedPhone: '+33611111111'),
        isTrue,
        reason: 'numéro effacé',
      );
      expect(
        profileEditIsDirty(
            name: 'Paul',
            savedName: 'Paul',
            dob: DateTime(1990, 5, 4),
            savedDob: DateTime(1990, 5, 3)),
        isTrue,
      );
      expect(
        profileEditIsDirty(
            name: 'Paul', savedName: 'Paul', dob: DateTime(1990, 5, 3)),
        isTrue,
        reason: 'date ajoutée',
      );
    });
  });

  group('askBeforeLeavingProfileEdit', () {
    testWidgets('sans modification : quitte direct, aucune boîte',
        (t) async {
      UnsavedChoice? result;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result =
                  await askBeforeLeavingProfileEdit(context, dirty: false),
              child: const Text('Annuler édition'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Annuler édition'));
      await t.pumpAndSettle();
      expect(find.text('Modifications non sauvegardées'), findsNothing);
      expect(result, UnsavedChoice.discard);
    });

    testWidgets('avec modifications : la boîte s\'ouvre et « Continuer » reste',
        (t) async {
      UnsavedChoice? result;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result =
                  await askBeforeLeavingProfileEdit(context, dirty: true),
              child: const Text('Annuler édition'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Annuler édition'));
      await t.pumpAndSettle();
      expect(find.text('Modifications non sauvegardées'), findsOneWidget);
      await t.tap(find.text('Continuer'));
      await t.pumpAndSettle();
      expect(result, UnsavedChoice.cancel);
    });

    testWidgets('« Quitter sans sauvegarder » → discard', (t) async {
      UnsavedChoice? result;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result =
                  await askBeforeLeavingProfileEdit(context, dirty: true),
              child: const Text('Annuler édition'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Annuler édition'));
      await t.pumpAndSettle();
      await t.tap(find.text('Quitter sans sauvegarder'));
      await t.pumpAndSettle();
      expect(result, UnsavedChoice.discard);
    });
  });
}
