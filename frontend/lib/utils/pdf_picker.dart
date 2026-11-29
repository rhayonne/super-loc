import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

/// Fichier PDF choisi par l'utilisateur.
typedef PickedPdf = ({Uint8List bytes, String name});

/// Sélecteur de **PDF** (le cofre accepte les PDF ; `image_picker` ne sait
/// choisir que des images). Branché sur `file_selector` (paquet officiel
/// flutter.dev : web, Android, iOS, desktop).
///
/// Retourne `null` si l'utilisateur annule. La validation du contenu réel
/// (extension + signature `%PDF`, ≤ 10 Mo) reste faite par l'appelant
/// (`DocumentRules.sniffMime`). Voir docs/infra/DOSSIERFACILE.md.
Future<PickedPdf?> pickPdfFile() async {
  const group = XTypeGroup(
    label: 'PDF',
    extensions: ['pdf'],
    mimeTypes: ['application/pdf'],
    uniformTypeIdentifiers: ['com.adobe.pdf'], // requis sur iOS
  );
  final f = await openFile(acceptedTypeGroups: [group]);
  if (f == null) return null;
  return (bytes: await f.readAsBytes(), name: f.name);
}
