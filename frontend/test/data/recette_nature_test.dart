import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:intl/date_symbol_data_local.dart';

RecetteModel rec({
  int id = 1,
  String? notes,
  String sens = 'recevoir',
  String statut = 'a_recevoir',
  double montant = 450,
  DateTime? echeance,
  double? montantRecu,
}) =>
    RecetteModel(
      id: id,
      ownerId: 'o',
      montant: montant,
      dateEcheance: echeance ?? DateTime(2026, 12, 1),
      statut: statut,
      sens: sens,
      notes: notes,
      montantRecu: montantRecu,
      createdAt: DateTime(2026, 11, 1),
    );

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('RecetteModel.natureOf', () {
    test('« Dépôt de garantie… » → dépôt', () {
      expect(RecetteModel.natureOf(notes: 'Dépôt de garantie (caution)'),
          RecetteNature.depot);
      expect(RecetteModel.natureOf(notes: '  dépôt de garantie'),
          RecetteNature.depot);
    });
    test('notes null ou vide → loyer', () {
      expect(RecetteModel.natureOf(notes: null), RecetteNature.loyer);
      expect(RecetteModel.natureOf(notes: ''), RecetteNature.loyer);
      expect(RecetteModel.natureOf(notes: '   '), RecetteNature.loyer);
    });
    test('sens payer → remboursement, même avec une note de dépôt', () {
      expect(RecetteModel.natureOf(notes: null, sens: 'payer'),
          RecetteNature.remboursement);
      expect(
          RecetteModel.natureOf(
              notes: 'Remboursement de la caution (fin de bail)',
              sens: 'payer'),
          RecetteNature.remboursement);
      expect(
          RecetteModel.natureOf(notes: 'Dépôt de garantie', sens: 'payer'),
          RecetteNature.remboursement);
    });
    test('autre note (décompte de vétusté) → autre', () {
      expect(
          RecetteModel.natureOf(
              notes: 'Décompte de réparations locatives (vétusté)'),
          RecetteNature.autre);
    });
  });

  group('RecetteModel.libelle', () {
    test('dépôt', () {
      expect(rec(notes: 'Dépôt de garantie (caution)').libelle,
          'Dépôt de garantie');
    });
    test('loyer avec le mois', () {
      expect(rec().libelle, 'Loyer — décembre 2026');
    });
    test('remboursement de la caution', () {
      expect(
          rec(sens: 'payer', notes: 'Remboursement de la caution (fin de bail)')
              .libelle,
          'Remboursement de la caution');
      expect(rec(sens: 'payer').libelle, 'Remboursement de la caution');
    });
    test('autre = texte de la note', () {
      expect(rec(notes: 'Décompte de réparations locatives (vétusté)').libelle,
          'Décompte de réparations locatives (vétusté)');
    });
    test('moisLabel inchangé (compatibilité)', () {
      expect(rec().moisLabel, 'décembre 2026');
      expect(rec().echeanceLabel, '01/12/2026');
    });
    test('le dépôt et le 1er loyer du même jour sont distincts', () {
      final d = rec(id: 7, notes: 'Dépôt de garantie (caution)');
      final l = rec(id: 8);
      expect(d.libelle, isNot(l.libelle));
      expect(d.nature, isNot(l.nature));
    });
  });

  group('paiement : solde / partiel', () {
    test('ligne recu historique (montant_recu null) = soldée', () {
      final r = rec(statut: 'recu');
      expect(r.montantRecuEffectif, 450);
      expect(r.solde, 0);
      expect(r.isPartiel, isFalse);
    });
    test('acompte : statut inchangé, solde = dû - reçu', () {
      final r = rec(montantRecu: 200);
      expect(r.isPartiel, isTrue);
      expect(r.solde, 250);
      expect(r.isPaid, isFalse);
    });
    test('rien reçu', () {
      final r = rec();
      expect(r.solde, 450);
      expect(r.isPartiel, isFalse);
    });
    test('paiementLabel uniquement si soldé (le locataire le lit)', () {
      final partiel = rec(montantRecu: 200).copyWith(
          datePaiement: DateTime(2026, 11, 15));
      expect(partiel.paiementLabel, isNull);
      expect(partiel.dernierPaiementLabel, '15/11/2026');
      final soldee = rec(statut: 'recu', montantRecu: 450)
          .copyWith(datePaiement: DateTime(2026, 11, 15));
      expect(soldee.paiementLabel, '15/11/2026');
    });
    test('fromMap lit mode_paiement / montant_recu', () {
      final r = RecetteModel.fromMap({
        'id': 1,
        'owner_id': 'o',
        'montant': 450,
        'date_echeance': '2026-12-01',
        'statut': 'a_recevoir',
        'created_at': '2026-11-01T10:00:00+00:00',
        'mode_paiement': 'virement',
        'montant_recu': 200.5,
      });
      expect(r.modePaiement, 'virement');
      expect(r.modePaiementLabel, 'Virement');
      expect(r.montantRecu, 200.5);
    });
  });
}
