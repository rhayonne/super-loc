import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/help_index.dart';

String? _first(String q, {HelpAudience a = HelpAudience.proprietaire}) {
  final r = searchHelp(q, audience: a);
  return r.isEmpty ? null : r.first.id;
}

void main() {
  test('foldHelp retire casse et accents', () {
    expect(foldHelp('Résilier le Bail À Dépôt'), 'resilier le bail a depot');
    expect(foldHelp('Œuf'), 'ouf');
  });

  test('exemples du cahier des charges', () {
    expect(_first('résilier'), 'rompre-bail');
    expect(_first('rompre le bail'), 'rompre-bail');
    expect(_first('RESILIATION'), 'rompre-bail');
    expect(_first('rappel'), 'relances');
    expect(_first('relance'), 'relances');
    expect(_first('quittance'), 'quittance');
    expect(_first('reçu'), 'quittance');
    expect(_first('inviter'), 'inviter-locataire');
    expect(_first('nouveau locataire'), 'inviter-locataire');
    expect(_first('mot de passe'), 'mot-de-passe');
  });

  test('sans accent ni majuscule ça marche pareil', () {
    expect(_first('conge'), 'rompre-bail');
    expect(_first('PREAVIS'), 'rompre-bail');
    expect(_first('etat des lieux de sortie'), 'edl-sortie');
  });

  test('tolère la terminaison (résilier ↔ résiliation)', () {
    expect(searchHelp('résiliations').map((e) => e.id), contains('rompre-bail'));
    expect(searchHelp('relancer').map((e) => e.id), contains('relances'));
  });

  test('requête vide, courte ou sans rapport : rien', () {
    expect(searchHelp(''), isEmpty);
    expect(searchHelp('  '), isEmpty);
    expect(searchHelp('a'), isEmpty);
    expect(searchHelp('zzzxqj'), isEmpty);
  });

  test('tous les mots doivent correspondre', () {
    expect(searchHelp('résilier banane'), isEmpty);
  });

  test('le titre passe avant les synonymes', () {
    final ids = searchHelp('bail').map((e) => e.id).toList();
    expect(ids, isNotEmpty);
    expect(ids.first, anyOf('rompre-bail', 'bail'));
  });

  test('audience : le locataire ne voit pas les entrées du propriétaire', () {
    expect(_first('résilier', a: HelpAudience.locataire), isNull);
    expect(_first('garant', a: HelpAudience.locataire), 'loc-garant');
    expect(_first('dossier', a: HelpAudience.locataire), 'loc-dossier');
  });

  test('limite respectée', () {
    expect(searchHelp('loyer', limit: 1), hasLength(1));
  });

  test('catalogue : ids uniques, chemins et mots-clés renseignés', () {
    final ids = kHelpEntries.map((e) => e.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final e in kHelpEntries) {
      expect(e.title.trim(), isNotEmpty, reason: e.id);
      expect(e.path.trim(), isNotEmpty, reason: e.id);
      expect(e.keywords, isNotEmpty, reason: e.id);
    }
  });

  test('toute entrée d\'aide propriétaire mène à une destination navigable', () {
    for (final e in kHelpEntries
        .where((e) => e.audience == HelpAudience.proprietaire)) {
      expect(kProprietaireHelpDestinations, contains(e.destination),
          reason: '${e.id} → ${e.destination} sans navigation côté propriétaire');
    }
  });

  test('aucune destination « locataire » dans celles du propriétaire', () {
    for (final d in kProprietaireHelpDestinations) {
      expect(d.name.startsWith('locataire'), isFalse, reason: d.name);
    }
  });

  test('quittance : cite les vrais boutons, plus « Document »', () {
    final e = kHelpEntries.firstWhere((e) => e.id == 'quittance');
    expect(e.path, contains('Voir la quittance'));
    expect(e.path, contains('Voir le reçu'));
    expect(e.path, isNot(contains('bouton Document')));
    // « Reçu » = statut de la ligne ; le document s'appelle « Voir le reçu ».
    expect(e.hint, contains('« Voir la quittance »'));
    expect(e.hint, contains('« Voir le reçu »'));
  });

  test('aucun glyphe « ⋮ » : il sortait « : » (police sans le caractère)', () {
    for (final e in kHelpEntries) {
      for (final t in [e.title, e.path, e.hint]) {
        expect(t.contains('\u22EE'), isFalse, reason: e.id);
      }
    }
    final q = kHelpEntries.firstWhere((e) => e.id == 'quittance');
    expect(q.hint, contains('« trois points »'));
  });
}
