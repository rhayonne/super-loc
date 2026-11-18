import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_close_policy.dart';

void main() {
  group('shouldConfirmClose', () {
    test('fiche finalisée (verrouillée) : jamais de question', () {
      expect(shouldConfirmClose(finalise: true, dirty: false), isFalse);
      // Même « sale » : un EDL verrouillé n'a rien à enregistrer.
      expect(shouldConfirmClose(finalise: true, dirty: true), isFalse);
    });

    test('non finalisée sans modification : fermeture directe', () {
      expect(shouldConfirmClose(finalise: false, dirty: false), isFalse);
    });

    test('non finalisée avec modification : on demande', () {
      expect(shouldConfirmClose(finalise: false, dirty: true), isTrue);
    });

    test('création vide en attente : on demande tant que non finalisée', () {
      expect(
        shouldConfirmClose(
          finalise: false,
          dirty: false,
          pendingEmptyCreation: true,
        ),
        isTrue,
      );
      expect(
        shouldConfirmClose(
          finalise: true,
          dirty: false,
          pendingEmptyCreation: true,
        ),
        isFalse,
      );
    });
  });

  group('shouldDeleteOnDiscard (« Quitter sans sauvegarder »)', () {
    bool f({
      bool created = true,
      bool saved = false,
      bool finalise = false,
      bool content = false,
    }) => shouldDeleteOnDiscard(
      createdThisSession: created,
      explicitlySaved: saved,
      finalise: finalise,
      hasContent: content,
    );

    test('nouvel EDL jamais enregistré, vide : supprimé', () {
      expect(f(), isTrue);
    });
    test('EDL qui existait avant la session : jamais supprimé', () {
      expect(f(created: false), isFalse);
    });
    test('« Enregistrer » cliqué une fois : conservé', () {
      expect(f(saved: true), isFalse);
    });
    test('finalisé : jamais supprimé', () {
      expect(f(finalise: true), isFalse);
    });
    test('contenu saisi (observations, config…) : conservé, pas de perte', () {
      expect(f(content: true), isFalse);
    });
    test('les textes disent la vérité sur le sort de la fiche', () {
      expect(kEdlDraftDiscardMessage, contains('supprimé'));
      expect(kEdlDraftKeptLabel, contains('reste dans la liste'));
      expect(kEdlDraftKeptMessage, contains('reste dans la liste'));
    });
  });

  test('infobulle de verrouillage', () {
    expect(kEdlLockedTooltip, 'État des lieux verrouillé');
  });
}
