import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/edl_prefill_logic.dart';
import 'package:habitafrance/data/models/edl_details.dart';

CandidateInput c(int id, String loc,
        {int? ch, int? imm = 1, String st = 'nouveau', int day = 1, String? nom}) =>
    CandidateInput(
      demandeId: id,
      locataireId: loc,
      chambreId: ch,
      immeubleId: imm,
      statut: st,
      createdAt: DateTime(2026, 11, day),
      nom: nom,
    );

void main() {
  group('adresse', () {
    test('saisie manuelle jamais écrasée', () {
      final d = decidePreneurAddress(
        existing: ' 1 rue A ',
        profile: const AddressParts(adresse: '2 rue B'),
      );
      expect(d.value, '1 rue A');
      expect(d.fromProfile, isFalse);
    });
    test('profil lisible repris et marqué', () {
      final d = decidePreneurAddress(
        existing: null,
        profile: const AddressParts(adresse: '2 rue B 75001 Paris', codePostal: '75001', ville: 'Paris'),
      );
      expect(d.value, '2 rue B 75001 Paris');
      expect(d.fromProfile, isTrue);
    });
    test('CP/ville ajoutés seulement s\'ils manquent', () {
      expect(composeAddress(const AddressParts(adresse: '2 rue B', codePostal: '75001', ville: 'Paris')),
          '2 rue B, 75001 Paris');
    });
    test('profil non lisible/masqué → rien, jamais deviné', () {
      final d = decidePreneurAddress(existing: '', profile: null);
      expect(d.value, isNull);
      expect(d.fromProfile, isFalse);
      final f = preneurFields([const EdlPreneur(id: 1, etatDesLieuxId: 1, nom: 'A')]);
      expect(f.single.isFilled, isFalse);
      expect(f.single.hint, kPrefillMasked);
      expect(prefilledCount(f), 0);
    });
    test('compteur : seuls les champs auto comptent', () {
      const p = EdlPreneur(id: 1, etatDesLieuxId: 1, locataireId: 'u', nom: 'A', adresse: 'x');
      expect(prefilledCount(preneurFields([p], prefilledIds: {'u'})), 1);
      expect(prefilledCount(preneurFields([p])), 0);
      expect(prefillSummary(1), '1 champ pré-rempli');
      expect(prefillSummary(3), '3 champs pré-remplis');
    });
  });

  group('candidats', () {
    test('chambre exacte avant immeuble, ignore et déjà choisis écartés', () {
      final r = suggestCandidates([
        c(1, 'a', ch: 5, day: 1, nom: 'Anne'),
        c(2, 'b', ch: null, day: 9, nom: 'Bob'),
        c(3, 'c', ch: 7, day: 9, nom: 'Cléo'),
        c(4, 'd', ch: 5, st: 'ignore', nom: 'Dan'),
        c(5, 'e', ch: 5, nom: 'Eve'),
        c(6, 'f', ch: 9, imm: 2, nom: 'Fab'),
      ], immeubleId: 1, chambreId: 5, excludeLocataireIds: {'e'});
      expect(r.map((e) => e.nom), ['Anne', 'Bob']);
      expect(r.first.exactChambre, isTrue);
    });
    test('un seul par locataire, le plus récent', () {
      final r = suggestCandidates([
        c(1, 'a', ch: 5, day: 1, nom: 'A'),
        c(2, 'a', ch: 5, day: 8, nom: 'A'),
      ], immeubleId: 1, chambreId: 5);
      expect(r.single.demandeId, 2);
    });
    test('bail location : toute demande de l\'immeuble', () {
      final r = suggestCandidates([c(1, 'a', ch: 3), c(2, 'b')], immeubleId: 1);
      expect(r.length, 2);
    });
  });

  group('dossier + compteurs', () {
    test('indicateur', () {
      expect(dossierIndicator(0), 'Dossier : aucun document partagé');
      expect(dossierIndicator(2), 'Dossier : 2 documents partagés');
      expect(dossierIndicator(2, total: 5), 'Dossier : 2/5 documents partagés');
    });
    test('suggestion du dernier index', () {
      final s = suggestMeters(const [
        EdlReleve(etatDesLieuxId: 1, categorie: ReleveCategorie.electrique, valeurIndex: 1234, unite: 'KW'),
        EdlReleve(etatDesLieuxId: 1, categorie: ReleveCategorie.eauGaz),
      ], sourceDate: DateTime(2026, 3, 12));
      expect(s.length, 1);
      expect(meterFor(s, ReleveCategorie.eauGaz), isNull);
      expect(meterHint(meterFor(s, ReleveCategorie.electrique)!),
          'Dernier index connu : 1234 KW (EDL du 12/03/2026)');
    });
  });
}
