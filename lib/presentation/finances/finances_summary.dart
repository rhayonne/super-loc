/// Totaux de l'onglet « Vue générale » de Finances (ticket W4-5) — **pur**
/// (aucun widget ni Supabase) : testé dans
/// `test/presentation/finances_vue_generale_test.dart`.
///
/// Toutes les sommes de « à recevoir » utilisent le **solde** (`montant` −
/// encaissé) : une échéance de 450 € dont 200 € sont déjà reçus pèse 250 €,
/// pas 450 €.
library;

import 'package:habitafrance/data/models/recette.dart';

/// Horizon de la carte « Prochaines échéances ».
const int kProchainesEcheancesJours = 30;

class FinancesSummary {
  /// Soldes dus dans les [kProchainesEcheancesJours] jours (aujourd'hui inclus),
  /// hors retard (une échéance échue est comptée en retard, jamais deux fois).
  final double prochaines;
  final int prochainesCount;
  final double prochainesDepot;

  /// Soldes restant à recevoir sur tout le bail (retards compris).
  final double total;
  final int totalCount;
  final double totalDepot;

  /// Soldes échus non réglés (`en_retard`, ou échéance antérieure à aujourd'hui).
  final double enRetard;
  final int enRetardCount;
  final double enRetardDepot;

  /// Encaissé dont la **date de paiement** tombe dans le mois courant.
  /// Approximation assumée : `montant_recu` est un CUMUL et `date_paiement` ne
  /// garde que le DERNIER encaissement — un acompte de novembre complété en
  /// décembre sera compté en décembre pour sa totalité.
  final double recuCeMois;
  final int recuCeMoisCount;

  /// Remboursements dus par le propriétaire (`sens = 'payer'`, non payés).
  final double aPayer;
  final int aPayerCount;

  /// Dernier jour (inclus) de l'horizon des prochaines échéances.
  final DateTime horizon;

  const FinancesSummary({
    required this.prochaines,
    required this.prochainesCount,
    required this.prochainesDepot,
    required this.total,
    required this.totalCount,
    required this.totalDepot,
    required this.enRetard,
    required this.enRetardCount,
    required this.enRetardDepot,
    required this.recuCeMois,
    required this.recuCeMoisCount,
    required this.aPayer,
    required this.aPayerCount,
    required this.horizon,
  });

  static double _r2(double v) => (v * 100).roundToDouble() / 100;

  static FinancesSummary compute(List<RecetteModel> recettes,
      {required DateTime today}) {
    final jour = DateTime(today.year, today.month, today.day);
    // `DateTime(y, m, d + 30)` plutôt que `add(Duration)` : insensible au
    // changement d'heure (23/25 h).
    final horizon =
        DateTime(jour.year, jour.month, jour.day + kProchainesEcheancesJours);

    double pro = 0, proDepot = 0, tot = 0, totDepot = 0;
    double ret = 0, retDepot = 0, recu = 0, pay = 0;
    int proN = 0, totN = 0, retN = 0, recuN = 0, payN = 0;

    for (final r in recettes) {
      final ech =
          DateTime(r.dateEcheance.year, r.dateEcheance.month, r.dateEcheance.day);
      final isDepot = r.nature == RecetteNature.depot;

      if (r.isRemboursement) {
        if (!r.isPaid && r.solde > 0) {
          pay += r.solde;
          payN++;
        }
        continue;
      }

      // Encaissé ce mois-ci (ligne soldée ou acompte).
      final montantRecu = r.montantRecuEffectif;
      final dp = r.datePaiement;
      if (montantRecu > 0 &&
          dp != null &&
          dp.year == jour.year &&
          dp.month == jour.month) {
        recu += montantRecu;
        recuN++;
      }

      if (r.isPaid || r.solde <= 0) continue;
      final solde = r.solde;
      tot += solde;
      totN++;
      if (isDepot) totDepot += solde;

      final enRetard = r.statut == 'en_retard' || ech.isBefore(jour);
      if (enRetard) {
        ret += solde;
        retN++;
        if (isDepot) retDepot += solde;
      } else if (!ech.isAfter(horizon)) {
        pro += solde;
        proN++;
        if (isDepot) proDepot += solde;
      }
    }

    return FinancesSummary(
      prochaines: _r2(pro),
      prochainesCount: proN,
      prochainesDepot: _r2(proDepot),
      total: _r2(tot),
      totalCount: totN,
      totalDepot: _r2(totDepot),
      enRetard: _r2(ret),
      enRetardCount: retN,
      enRetardDepot: _r2(retDepot),
      recuCeMois: _r2(recu),
      recuCeMoisCount: recuN,
      aPayer: _r2(pay),
      aPayerCount: payN,
      horizon: horizon,
    );
  }
}

/// Solde encore à recevoir **d'ici la fin du mois en cours** (aujourd'hui
/// inclus), hors retard : une échéance déjà échue est comptée dans
/// [FinancesSummary.enRetard], jamais deux fois. Remboursements (`sens =
/// 'payer'`) exclus — ce sont des sorties d'argent. Alimente le cartouche
/// « À recevoir ce mois-ci » de la Vue générale du propriétaire.
({double montant, int count}) aRecevoirCeMois(
  List<RecetteModel> recettes, {
  required DateTime today,
}) {
  final jour = DateTime(today.year, today.month, today.day);
  var total = 0.0;
  var n = 0;
  for (final r in recettes) {
    if (r.isRemboursement || r.isPaid || r.solde <= 0) continue;
    final ech = DateTime(
      r.dateEcheance.year,
      r.dateEcheance.month,
      r.dateEcheance.day,
    );
    // Même règle que « En retard » de [FinancesSummary.compute].
    if (r.statut == 'en_retard' || ech.isBefore(jour)) continue;
    if (ech.year == jour.year && ech.month == jour.month) {
      total += r.solde;
      n++;
    }
  }
  return (montant: (total * 100).roundToDouble() / 100, count: n);
}
