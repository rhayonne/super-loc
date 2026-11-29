import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Le manuel (`docs/manual`) est la fonte ; `web/manual` en est la copie
/// servie (script `scripts/sync_manual.sh`). Ces tests évitent qu'un guide
/// annoncé « À venir » soit en réalité publié, ou l'inverse.
void main() {
  final index = File('../docs/manual/index.html').readAsStringSync();

  test('« Générer & signer le bail » est publié et lié depuis l\'index', () {
    expect(File('../docs/manual/generer-signer-bail.html').existsSync(), isTrue);
    expect(index, contains('href="generer-signer-bail.html"'));
  });

  test('le guide du bail décrit le vrai parcours', () {
    final g = File('../docs/manual/generer-signer-bail.html').readAsStringSync();
    for (final t in [
      'Signer le bail',
      'Confirmer ma signature',
      'Avec garant',
      'Sans garant',
      'Acte de caution',
      'échéances',
    ]) {
      expect(g, contains(t), reason: t);
    }
  });

  test('aucun guide listé n\'est une cible inexistante', () {
    final liens = RegExp(r'href="([a-z0-9-]+\.html)"')
        .allMatches(index)
        .map((m) => m.group(1)!)
        .toSet();
    for (final l in liens) {
      expect(File('../docs/manual/$l').existsSync(), isTrue, reason: l);
    }
  });

  test('les guides de quittance citent « Voir la quittance » / « Voir le reçu »',
      () {
    for (final f in ['locataire-echeances.html', 'finances-recettes.html']) {
      final g = File('../docs/manual/$f').readAsStringSync();
      expect(g, contains('Voir la quittance'), reason: f);
      expect(g, contains('Voir le reçu'), reason: f);
    }
  });

  test('web/manual est synchronisé avec docs/manual', () {
    for (final f in Directory('../docs/manual')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.html'))) {
      final name = f.uri.pathSegments.last;
      final copie = File('web/manual/$name');
      expect(copie.existsSync(), isTrue, reason: '$name absent de web/manual');
      expect(copie.readAsStringSync(), f.readAsStringSync(),
          reason: '$name désynchronisé — lancer scripts/sync_manual.sh');
    }
  });
}
