import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:habitafrance/utils/phone_field.dart';

/// Garde de sortie du mode édition de « Mon Profil » (les deux profils).
///
/// « Annuler » jetait les saisies sans prévenir. Ici : s'il y a des
/// modifications ([profileEditIsDirty]) on demande (Continuer / Quitter sans
/// sauvegarder / Sauvegarder et quitter) ; sinon on quitte directement, sans
/// boîte inutile.

/// Numéro normalisé comme le fait le champ (`PhoneField.normalize`) : un
/// numéro hérité « 06 12 34 56 78 » vaut « +33612345678 », sinon l'édition
/// serait « modifiée » sans que personne n'ait rien touché.
String _phoneKey(String? v) => PhoneField.normalize(v) ?? '';

/// Les valeurs saisies diffèrent-elles de celles enregistrées ? Nom : espaces
/// de bord ignorés ; téléphone : séparateurs ignorés, vide = null ; date de
/// naissance : comparée au jour près (`null` = non renseignée).
bool profileEditIsDirty({
  required String name,
  required String savedName,
  String? phone,
  String? savedPhone,
  DateTime? dob,
  DateTime? savedDob,
}) {
  if (name.trim() != savedName.trim()) return true;
  if (_phoneKey(phone) != _phoneKey(savedPhone)) return true;
  if ((dob == null) != (savedDob == null)) return true;
  if (dob != null &&
      savedDob != null &&
      (dob.year != savedDob.year ||
          dob.month != savedDob.month ||
          dob.day != savedDob.day)) {
    return true;
  }
  return false;
}

/// Demande quoi faire d'une édition abandonnée. Sans modification
/// ([dirty] faux) renvoie [UnsavedChoice.discard] **sans afficher** la boîte.
Future<UnsavedChoice> askBeforeLeavingProfileEdit(
  BuildContext context, {
  required bool dirty,
}) async {
  if (!dirty) return UnsavedChoice.discard;
  return showUnsavedChangesDialog(context);
}
