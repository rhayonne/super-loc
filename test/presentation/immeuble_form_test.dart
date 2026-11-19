import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/creer_chambre_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/nouveau_immeuble_page.dart';
import 'package:habitafrance/utils/address_number.dart';

void main() {
  group('dépôt de garantie (W4-7 / P-04)', () {
    test('plafond légal : 2 mois meublé, 1 mois non meublé', () {
      expect(depotMaxMois(true), 2);
      expect(depotMaxMois(false), 1);
    });

    test('3 mois en meublé est refusé, avec un message français', () {
      final err = depotMoisError('3', meuble: true);
      expect(err, isNotNull);
      expect(err, contains('2 mois'));
      expect(err, contains('meublée'));
    });

    test('2 mois en non meublé est refusé (max 1)', () {
      final err = depotMoisError('2', meuble: false);
      expect(err, contains('1 mois'));
      expect(err, contains('non meublée'));
    });

    test('valeurs acceptables : plafond inclus, virgule, vide', () {
      expect(depotMoisError('2', meuble: true), isNull);
      expect(depotMoisError('1', meuble: true), isNull);
      expect(depotMoisError('1', meuble: false), isNull);
      expect(depotMoisError('0', meuble: false), isNull);
      expect(depotMoisError('1,5', meuble: true), isNull);
      expect(depotMoisError('', meuble: true), isNull);
      expect(depotMoisError(null, meuble: false), isNull);
    });

    test('meublé non choisi : champ verrouillé, rien à valider', () {
      expect(depotMoisError('9', meuble: null), isNull);
    });

    test('valeur illisible refusée', () {
      expect(depotMoisError('abc', meuble: true), isNotNull);
    });

    test('pré-rempli à 1 mois, jamais au plafond', () {
      expect(kDepotMoisParDefaut, '1');
    });

    test('formatMois n\'ajoute pas de « .0 »', () {
      expect(formatMois(1.0), '1');
      expect(formatMois(2), '2');
      expect(formatMois(1.5), '1.5');
    });
  });

  group('durée du bail (W4-7 / P-05)', () {
    test('minimum légal : 12 meublé, 36 nu (36 tant que non choisi)', () {
      expect(defaultDureeBailMois(true), 12);
      expect(defaultDureeBailMois(false), 36);
      expect(defaultDureeBailMois(null), 36);
    });

    test('durée non modifiée à la main : suit le défaut du nouveau choix', () {
      // Affichage initial 36 (choix non fait) → meublé = Oui → 12.
      expect(
        dureeAfterMeubleChange(
          current: '36',
          previousMeuble: null,
          newMeuble: true,
        ),
        '12',
      );
      // Et dans l'autre sens : 12 → Non → 36.
      expect(
        dureeAfterMeubleChange(
          current: '12',
          previousMeuble: true,
          newMeuble: false,
        ),
        '36',
      );
    });

    test('durée saisie à la main : conservée', () {
      expect(
        dureeAfterMeubleChange(
          current: '24',
          previousMeuble: null,
          newMeuble: true,
        ),
        '24',
      );
      // 12 en NU est une saisie volontaire (≠ défaut nu 36) → conservée.
      expect(
        dureeAfterMeubleChange(
          current: '12',
          previousMeuble: false,
          newMeuble: true,
        ),
        '12',
      );
    });

    test('champ vide : reprend le défaut', () {
      expect(
        dureeAfterMeubleChange(
          current: '',
          previousMeuble: null,
          newMeuble: true,
        ),
        '12',
      );
      expect(
        dureeAfterMeubleChange(
          current: null,
          previousMeuble: true,
          newMeuble: false,
        ),
        '36',
      );
    });
  });

  group('durée du bail : rien d\'affiché avant le choix meublé / non', () {
    test('vide tant que « Location meublée ? » n\'est pas choisi', () {
      expect(dureeInitialeAffichee(meuble: null), '');
      expect(dureeHelperText(null), "Choisissez d'abord meublé ou non");
    });

    test('après le choix : minimum légal (ou durée enregistrée)', () {
      expect(dureeInitialeAffichee(meuble: true), '12');
      expect(dureeInitialeAffichee(meuble: false), '36');
      expect(dureeInitialeAffichee(enregistree: 24, meuble: true), '24');
      // Édition d'un immeuble sans « meublé » mais avec une durée : on l'affiche.
      expect(dureeInitialeAffichee(enregistree: 24, meuble: null), '24');
      expect(dureeHelperText(true), contains('Minimum légal'));
      expect(dureeHelperText(false), contains('Minimum légal'));
    });

    test('règle de gravation inchangée : meublé 12, nu 36, repli 36', () {
      // Choix fait → le champ était pré-rempli (12 / 36) : on enregistre ce texte.
      expect(dureeBailAEnregistrer('12', true), 12);
      expect(dureeBailAEnregistrer('36', false), 36);
      expect(dureeBailAEnregistrer('24', true), 24);
      // Jamais choisi + champ laissé vide : repli historique 36 (comme avant).
      expect(dureeBailAEnregistrer('', null), 36);
      expect(dureeBailAEnregistrer(null, null), 36);
      // Choisi puis vidé volontairement : pas de valeur inventée.
      expect(dureeBailAEnregistrer('', true), isNull);
    });

    test('choisir meublé sur un champ vide remplit 12 (36 pour non meublé)', () {
      expect(
        dureeAfterMeubleChange(current: '', previousMeuble: null, newMeuble: true),
        '12',
      );
      expect(
        dureeAfterMeubleChange(current: '', previousMeuble: null, newMeuble: false),
        '36',
      );
    });
  });

  group('code postal (W4-7 / P-07)', () {
    test('5 chiffres acceptés ; vide accepté (facultatif)', () {
      expect(codePostalError('14000'), isNull);
      expect(codePostalError('  75002 '), isNull);
      expect(codePostalError(''), isNull);
      expect(codePostalError(null), isNull);
    });

    test('longueur ou caractères invalides refusés, en français', () {
      expect(codePostalError('1400'), 'Code postal invalide (5 chiffres)');
      expect(codePostalError('140000'), isNotNull);
      expect(codePostalError('14A00'), isNotNull);
      expect(codePostalError('14 000'), isNotNull);
    });
  });

  group('numéro de voie / coordonnées périmées (W4-7 / P-06)', () {
    test('typedHouseNumber : numéro normalisé, jamais un code postal', () {
      expect(typedHouseNumber('24 rue Saint-Pierre'), '24');
      expect(typedHouseNumber('12 bis rue de la Paix'), '12bis');
      expect(typedHouseNumber('7B avenue Foch'), '7b');
      expect(typedHouseNumber('14000 Caen'), isNull);
      expect(typedHouseNumber('rue Saint-Pierre 14000 Caen'), isNull);
      expect(typedHouseNumber('24'), isNull);
    });

    test('houseNumberChanged', () {
      expect(
        houseNumberChanged('Rue Saint-Pierre 14000 Caen',
            '24 Rue Saint-Pierre 14000 Caen'),
        isTrue,
      );
      expect(
        houseNumberChanged('24 Rue X 14000 Caen', '26 Rue X 14000 Caen'),
        isTrue,
      );
      expect(
        houseNumberChanged('24 Rue X 14000 Caen', '24 Rue X 14000 Caen'),
        isFalse,
      );
    });

    test('numéro ajouté à la main après la sélection → re-géocoder', () {
      expect(
        addressCoordinatesStale(
          geocodedAddress: 'Rue Saint-Pierre 14000 Caen',
          currentAddress: '24 Rue Saint-Pierre 14000 Caen',
        ),
        isTrue,
      );
    });

    test('numéro modifié → re-géocoder', () {
      expect(
        addressCoordinatesStale(
          geocodedAddress: '24 Rue Saint-Pierre 14000 Caen',
          currentAddress: '26 Rue Saint-Pierre 14000 Caen',
        ),
        isTrue,
      );
    });

    test('adresse inchangée (casse / espaces près) → coordonnées valables', () {
      expect(
        addressCoordinatesStale(
          geocodedAddress: '24 Rue Saint-Pierre 14000 Caen',
          currentAddress: ' 24  rue saint-pierre 14000 caen ',
        ),
        isFalse,
      );
    });

    test('aucune coordonnée mémorisée : rien à comparer', () {
      expect(
        addressCoordinatesStale(
          geocodedAddress: null,
          currentAddress: '24 Rue X',
        ),
        isFalse,
      );
    });
  });

  group('création de chambre (W4-6 / P-03)', () {
    test('un parent qui fournit onSaved reprend la main après création', () {
      expect(
        chambrePostSaveAction(
          isEditing: false,
          fromBack: false,
          hasOnSaved: true,
        ),
        ChambrePostSave.notifyParent,
      );
    });

    test('édition ou « sauvegarder et quitter » : toujours le parent', () {
      expect(
        chambrePostSaveAction(
          isEditing: true,
          fromBack: false,
          hasOnSaved: false,
        ),
        ChambrePostSave.notifyParent,
      );
      expect(
        chambrePostSaveAction(
          isEditing: false,
          fromBack: true,
          hasOnSaved: false,
        ),
        ChambrePostSave.notifyParent,
      );
    });

    test('page seule : formulaire vierge, immeuble conservé', () {
      expect(
        chambrePostSaveAction(
          isEditing: false,
          fromBack: false,
          hasOnSaved: false,
        ),
        ChambrePostSave.resetKeepingImmeuble,
      );
    });
  });

  group('message après enregistrement (prochain pas)', () {
    test('création avec écran hôte : dit d\'ajouter une chambre', () {
      expect(immeubleSavedMessage(isEditing: false, hasNextStep: true),
          'Immeuble créé. Ensuite : ajoutez une chambre.');
    });
    test('création sans prochain pas (formulaire imbriqué) : confirmation simple',
        () {
      expect(immeubleSavedMessage(isEditing: false, hasNextStep: false),
          'Immeuble créé avec succès');
    });
    test('modification : jamais de « Ensuite »', () {
      expect(immeubleSavedMessage(isEditing: true, hasNextStep: true),
          'Immeuble modifié avec succès');
    });
  });
}
