import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_builder.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart';
import 'package:habitafrance/presentation/users/proprietaires/signature_proof.dart';

// Helpers purs du PDF de bail (tickets W2-1 / W2-6) : aucun réseau, aucun
// Supabase, aucune police Google.
void main() {
  group('joinAddress — dédoublonnage CP/ville', () {
    test('libellé BAN complet + CP + ville : rien n\'est répété', () {
      expect(
        joinAddress('24 Rue Saint-Pierre 14000 Caen', '14000', 'Caen'),
        '24 Rue Saint-Pierre 14000 Caen',
      );
      expect(
        joinAddress('12 Rue des Carmes 76000 Rouen', '76000', 'Rouen'),
        '12 Rue des Carmes 76000 Rouen',
      );
    });

    test('insensible à la casse et aux accents', () {
      expect(
        joinAddress('3 rue du Port 27000 EVREUX', '27000', 'Évreux'),
        '3 rue du Port 27000 EVREUX',
      );
      expect(
        joinAddress('3 rue du Port 27000 Évreux', '27000', 'evreux'),
        '3 rue du Port 27000 Évreux',
      );
      // Accent décomposé (NFD) : e + U+0301.
      expect(
        joinAddress('3 rue du Port 27000 Évreux', '27000', 'Évreux'),
        '3 rue du Port 27000 Évreux',
      );
    });

    test('adresse seule (sans CP ni ville) : complétée', () {
      expect(
        joinAddress('24 Rue Saint-Pierre', '14000', 'Caen'),
        '24 Rue Saint-Pierre, 14000 Caen',
      );
    });

    test('CP déjà présent mais ville manquante dans l\'adresse', () {
      expect(
        joinAddress('24 Rue Saint-Pierre 14000', '14000', 'Caen'),
        '24 Rue Saint-Pierre 14000, Caen',
      );
    });

    test('ville dans le nom de la rue : on garde la vraie ville', () {
      expect(
        joinAddress('12 rue de Caen', '14000', 'Caen'),
        '12 rue de Caen, 14000 Caen',
      );
      expect(
        joinAddress('12 rue de Caen', null, 'Caen'),
        '12 rue de Caen, Caen',
      );
    });

    test('valeurs nulles / vides', () {
      expect(joinAddress(null, null, null), '');
      expect(joinAddress('  ', '', ' '), '');
      expect(joinAddress(null, '14000', 'Caen'), '14000 Caen');
      expect(joinAddress('24 Rue Saint-Pierre', null, null),
          '24 Rue Saint-Pierre');
    });

    test('un numéro de rue ne se confond pas avec le CP', () {
      expect(joinAddress('140000 Rue X', '14000', 'Caen'),
          '140000 Rue X, 14000 Caen');
    });
  });

  group('anLabel / cleanSpaces', () {
    test('pluriel français : 0 et 1 au singulier', () {
      expect(anLabel(0), '0 an');
      expect(anLabel(1), '1 an');
      expect(anLabel(2), '2 ans');
      expect(anLabel(10), '10 ans');
    });

    test('espaces normalisés', () {
      expect(cleanSpaces('Électricité '), 'Électricité');
      expect(cleanSpaces('  Eau   chaude '), 'Eau chaude');
      expect('${cleanSpaces('Électricité ')} : incluse dans le loyer',
          'Électricité : incluse dans le loyer');
    });
  });

  group('numberArticles — numérotation sans trou', () {
    test('tous présents', () {
      expect(numberArticles(4, [true, true, true, true, true]),
          ['4.1', '4.2', '4.3', '4.4', '4.5']);
    });

    test('un article absent ne laisse pas de trou (4.1 → 4.2, pas 4.3)', () {
      expect(numberArticles(4, [true, false, true, true, false]),
          ['4.1', null, '4.2', '4.3', null]);
    });

    test('aucun article', () {
      expect(numberArticles(7, [false, false]), [null, null]);
    });
  });

  group('bailDureeSentence — art. 3.1', () {
    test('dates de début et de fin présentes', () {
      expect(
        bailDureeSentence(
          months: 12,
          debut: DateTime(2026, 12, 1),
          fin: DateTime(2027, 11, 30),
        ),
        "Le présent bail est conclu pour une durée de 12 mois, "
        "du 01/12/2026 (prise d'effet) au 30/11/2027 (fin).",
      );
    });

    test('fin absente : prise d\'effet seule (repli sur l\'ancien comportement)',
        () {
      final t = bailDureeSentence(months: 12, debut: DateTime(2026, 12, 1));
      expect(t, contains('à compter du 01/12/2026'));
      expect(t, isNot(contains('(fin)')));
    });

    test('début absent, fin présente', () {
      expect(
        bailDureeSentence(months: 9, fin: DateTime(2027, 8, 31)),
        "Le présent bail est conclu pour une durée de 9 mois, "
        "jusqu'au 31/08/2027 (fin).",
      );
    });

    test('aucune date', () {
      expect(bailDureeSentence(months: 36),
          'Le présent bail est conclu pour une durée de 36 mois.');
    });

    test('formatBailDate complète les zéros', () {
      expect(formatBailDate(DateTime(2026, 1, 5)), '05/01/2026');
    });
  });

  group('« Fait à » / exemplaires', () {
    test('date de la dernière signature, ville du bien', () {
      expect(bailFaitLine(city: 'Caen', date: '14/11/2026'),
          'Fait à Caen, le 14/11/2026');
    });

    test('sans signature : lignes à compléter', () {
      expect(bailFaitLine(), 'Fait à ___________, le _______________');
      expect(bailFaitLine(city: '  '), startsWith('Fait à ___________'));
    });

    test('exemplaires : pas d\'« originaux » sur un document signé', () {
      expect(bailExemplairesLine(anySigned: false),
          'En deux exemplaires originaux.');
      final t = bailExemplairesLine(anySigned: true);
      expect(t, contains('sous forme électronique'));
      expect(t, isNot(contains('originaux')));
    });
  });

  group('cachet de signature — texte selon les signatures présentes', () {
    const bailleur = ProofSigner(
        role: 'Le bailleur',
        name: 'Alice',
        email: 'a@x.fr',
        signedAt: '10/11/2026');
    const locataire = ProofSigner(
        role: 'Le locataire',
        name: 'Lucas',
        email: 'l@x.fr',
        signedAt: '12/11/2026');
    const locAttente = ProofSigner(role: 'Le locataire', name: 'Lucas');
    const bailAttente = ProofSigner(role: 'Le bailleur', name: 'Alice');

    test('0 signature : jamais « a été signé », pas de date', () {
      final t = signatureProofIntro(signed: 0, total: 2);
      expect(t, contains("n'a pas encore été signé"));
      expect(t, isNot(contains('a été signé')));
      final lines = signatureProofLines([bailAttente, locAttente]);
      expect(lines, hasLength(2));
      expect(lines.every((l) => l.contains('signature en attente')), isTrue);
      expect(lines.any((l) => l.contains('signé le')), isFalse);
    });

    test('1 signature sur 2 : partiel, une ligne signée + une en attente', () {
      final t = signatureProofIntro(signed: 1, total: 2);
      expect(t, contains('par 1 partie sur 2'));
      expect(t, isNot(contains('toutes les parties')));
      final lines = signatureProofLines([bailleur, locAttente]);
      expect(lines[0], contains('signé le 10/11/2026'));
      expect(lines[0], contains('compte : a@x.fr'));
      expect(lines[1], contains('signature en attente'));
    });

    test('2 signatures sur 2 : complet, aucune ligne en attente', () {
      final t = signatureProofIntro(signed: 2, total: 2);
      expect(t, contains('par toutes les parties'));
      final lines = signatureProofLines([bailleur, locataire]);
      expect(lines.every((l) => l.contains('signé le')), isTrue);
      expect(lines.any((l) => l.contains('en attente')), isFalse);
    });

    test('pluriel de « partie »', () {
      expect(signatureProofIntro(signed: 2, total: 3), contains('2 parties sur 3'));
    });

    test('l\'empreinte reste indépendante du texte du cachet', () {
      expect(integrityFingerprint(['BAIL', 1]),
          integrityFingerprint(['BAIL', 1]));
    });
  });
}
