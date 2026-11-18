import 'package:habitafrance/utils/search_match.dart';
import 'package:habitafrance/data/models/recette.dart';

// Logique **pure** (ni widget ni Supabase) de la liste des recettes : tri,
// sélection (recherche + locataire + chambre + période), totaux des cartes de
// synthèse. Pensée pour être réutilisée telle quelle côté locataire
// (« Mes Finances »). Testée dans test/presentation/recettes_paiement_test.dart.

// ─────────────────────────────────────────────────────────────────────────────
// Tri
// ─────────────────────────────────────────────────────────────────────────────

enum RecetteSortField {
  echeance,
  nature,
  bien,
  locataire,
  montant,
  statut,
  paiement,
}

int _natureRank(RecetteNature n) => switch (n) {
      RecetteNature.depot => 0,
      RecetteNature.loyer => 1,
      RecetteNature.remboursement => 2,
      RecetteNature.autre => 3,
    };

int _statutRank(String s) => switch (s) {
      'en_retard' => 0,
      'a_recevoir' => 1,
      _ => 2,
    };

/// Ordre par défaut : échéance croissante, puis **dépôt avant loyer** (puis
/// remboursement, autre), puis `id` — total et déterministe, donc stable.
int compareRecettesDefault(RecetteModel a, RecetteModel b) {
  final d = a.dateEcheance.compareTo(b.dateEcheance);
  if (d != 0) return d;
  final n = _natureRank(a.nature).compareTo(_natureRank(b.nature));
  if (n != 0) return n;
  return a.id.compareTo(b.id);
}

/// Trie une copie de [list]. Le critère [field] prime (inversé si
/// [ascending] est faux) ; l'égalité retombe toujours sur
/// [compareRecettesDefault] (dépôt avant loyer, quel que soit le sens).
List<RecetteModel> sortRecettes(
  Iterable<RecetteModel> list, {
  RecetteSortField field = RecetteSortField.echeance,
  bool ascending = true,
}) {
  int primary(RecetteModel a, RecetteModel b) => switch (field) {
        RecetteSortField.echeance => a.dateEcheance.compareTo(b.dateEcheance),
        RecetteSortField.nature =>
          _natureRank(a.nature).compareTo(_natureRank(b.nature)),
        RecetteSortField.bien =>
          a.lieuLabel.toLowerCase().compareTo(b.lieuLabel.toLowerCase()),
        RecetteSortField.locataire => (a.locataireNom ?? '')
            .toLowerCase()
            .compareTo((b.locataireNom ?? '').toLowerCase()),
        RecetteSortField.montant => a.montant.compareTo(b.montant),
        RecetteSortField.statut =>
          _statutRank(a.statut).compareTo(_statutRank(b.statut)),
        // Pas encore payé (null) = en dernier en ordre croissant.
        RecetteSortField.paiement => switch ((a.datePaiement, b.datePaiement)) {
            (null, null) => 0,
            (null, _) => 1,
            (_, null) => -1,
            (final x?, final y?) => x.compareTo(y),
          },
      };
  final out = [...list];
  out.sort((a, b) {
    final c = primary(a, b);
    if (c != 0) return ascending ? c : -c;
    return compareRecettesDefault(a, b);
  });
  return out;
}

// ─────────────────────────────────────────────────────────────────────────────
// Sélection (filtres)
// ─────────────────────────────────────────────────────────────────────────────

enum RecettePeriode {
  toutes('Toutes les périodes'),
  ceMois('Ce mois-ci'),
  aVenir('À venir'),
  echues('Échues');

  final String label;
  const RecettePeriode(this.label);

  bool matches(DateTime echeance, DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    final e = DateTime(echeance.year, echeance.month, echeance.day);
    return switch (this) {
      RecettePeriode.toutes => true,
      RecettePeriode.ceMois => e.year == t.year && e.month == t.month,
      RecettePeriode.aVenir => e.isAfter(t),
      RecettePeriode.echues => !e.isAfter(t),
    };
  }
}

/// Filtres de la liste. `matchesSelection` ignore volontairement [statut] :
/// les cartes de synthèse (qui servent aussi de filtres de statut) se calculent
/// sur la **sélection** — recherche, locataire, chambre, période — sinon
/// cliquer « À recevoir » mettrait « Reçu » à zéro.
class RecetteFilter {
  /// Saisie de recherche (les mots sont comparés sans casse ni accent).
  final String query;
  final String? locataireId;
  final int? chambreId;
  final RecettePeriode periode;
  final String? statut;

  const RecetteFilter({
    this.query = '',
    this.locataireId,
    this.chambreId,
    this.periode = RecettePeriode.toutes,
    this.statut,
  });

  bool get isActive =>
      query.isNotEmpty ||
      locataireId != null ||
      chambreId != null ||
      periode != RecettePeriode.toutes ||
      statut != null;

  RecetteFilter copyWith({
    String? query,
    Object? locataireId = _keep,
    Object? chambreId = _keep,
    RecettePeriode? periode,
    Object? statut = _keep,
  }) =>
      RecetteFilter(
        query: query ?? this.query,
        locataireId:
            identical(locataireId, _keep) ? this.locataireId : locataireId as String?,
        chambreId:
            identical(chambreId, _keep) ? this.chambreId : chambreId as int?,
        periode: periode ?? this.periode,
        statut: identical(statut, _keep) ? this.statut : statut as String?,
      );

  static const Object _keep = Object();

  bool matchesSelection(RecetteModel r, DateTime today) {
    if (locataireId != null && r.locataireId != locataireId) return false;
    if (chambreId != null && r.chambreId != chambreId) return false;
    if (!periode.matches(r.dateEcheance, today)) return false;
    // Recherche par mots (tous doivent figurer, ordre libre, sans accent ni
    // casse) : « Lucas décembre 2026 » croise le locataire et le libellé.
    if (query.isNotEmpty &&
        !matchesSearchTokens(query, [
          r.lieuLabel,
          r.locataireNom,
          r.notes,
          r.libelle,
          r.nature.label,
        ])) {
      return false;
    }
    return true;
  }

  /// Sélection (sans statut), non triée.
  List<RecetteModel> selection(Iterable<RecetteModel> all, DateTime today) =>
      all.where((r) => matchesSelection(r, today)).toList();

  /// Sélection + filtre de statut = lignes du tableau.
  List<RecetteModel> apply(Iterable<RecetteModel> all, DateTime today) =>
      selection(all, today)
          .where((r) => statut == null || r.statut == statut)
          .toList();
}

/// Options d'un menu déroulant « Locataire » (id → nom), triées par nom.
List<({String id, String label})> locataireOptions(
    Iterable<RecetteModel> all) {
  final m = <String, String>{};
  for (final r in all) {
    final id = r.locataireId;
    if (id != null) m[id] = (r.locataireNom ?? 'Locataire');
  }
  final l = [for (final e in m.entries) (id: e.key, label: e.value)];
  l.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  return l;
}

/// Options d'un menu déroulant « Chambre » (id → « Immeuble · Chambre »).
List<({int id, String label})> chambreOptions(Iterable<RecetteModel> all) {
  final m = <int, String>{};
  for (final r in all) {
    final id = r.chambreId;
    if (id != null) m[id] = r.lieuLabel.isEmpty ? 'Chambre $id' : r.lieuLabel;
  }
  final l = [for (final e in m.entries) (id: e.key, label: e.value)];
  l.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  return l;
}

// ─────────────────────────────────────────────────────────────────────────────
// Totaux des cartes de synthèse
// ─────────────────────────────────────────────────────────────────────────────

class RecetteTotals {
  /// Total à recevoir sur **toute la durée du bail** (statut `a_recevoir`,
  /// reste dû = solde), dépôt de garantie inclus…
  final double aRecevoir;
  final int aRecevoirCount;

  /// … dont la part du dépôt de garantie (pour ne pas le fondre dans les loyers).
  final double aRecevoirDepot;

  /// Reste dû dont l'échéance tombe dans le mois courant (toute ligne non
  /// soldée à recevoir : `a_recevoir` ou `en_retard`).
  final double echeanceMois;
  final int echeanceMoisCount;

  /// Déjà encaissé (soldé ou acompte), `sens = recevoir`.
  final double recu;
  final int recuCount;

  /// Reste dû des lignes marquées « en retard » (`sens = recevoir`).
  final double enRetard;
  final int enRetardCount;

  /// Remboursements dus par le propriétaire et pas encore payés.
  final double aPayer;
  final int aPayerCount;

  const RecetteTotals({
    this.aRecevoir = 0,
    this.aRecevoirCount = 0,
    this.aRecevoirDepot = 0,
    this.echeanceMois = 0,
    this.echeanceMoisCount = 0,
    this.recu = 0,
    this.recuCount = 0,
    this.enRetard = 0,
    this.enRetardCount = 0,
    this.aPayer = 0,
    this.aPayerCount = 0,
  });
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

/// Calcule les totaux sur [selection] (déjà filtrée — jamais sur la liste
/// complète). Fonction pure.
RecetteTotals computeRecetteTotals(
    Iterable<RecetteModel> selection, DateTime today) {
  var aRec = 0.0, aRecDepot = 0.0, mois = 0.0, recu = 0.0, retard = 0.0, payer = 0.0;
  var nARec = 0, nMois = 0, nRecu = 0, nRetard = 0, nPayer = 0;
  for (final r in selection) {
    if (r.sens == 'payer') {
      if (!r.isPaid) {
        payer += r.solde;
        nPayer++;
      }
      continue;
    }
    if (r.montantRecuEffectif > 0.004) {
      recu += r.montantRecuEffectif;
      nRecu++;
    }
    if (r.isPaid) continue;
    if (r.statut == 'en_retard') {
      retard += r.solde;
      nRetard++;
    } else {
      aRec += r.solde;
      nARec++;
      if (r.nature == RecetteNature.depot) aRecDepot += r.solde;
    }
    if (RecettePeriode.ceMois.matches(r.dateEcheance, today)) {
      mois += r.solde;
      nMois++;
    }
  }
  return RecetteTotals(
    aRecevoir: _r2(aRec),
    aRecevoirCount: nARec,
    aRecevoirDepot: _r2(aRecDepot),
    echeanceMois: _r2(mois),
    echeanceMoisCount: nMois,
    recu: _r2(recu),
    recuCount: nRecu,
    enRetard: _r2(retard),
    enRetardCount: nRetard,
    aPayer: _r2(payer),
    aPayerCount: nPayer,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Côté locataire (« Mes Finances ») — mêmes données, vues à l'envers
// ─────────────────────────────────────────────────────────────────────────────

/// Totaux des 4 cartes de « Mes Finances ». Tous calculés par **solde**
/// (`montant − montant_recu`), jamais par statut entier : un acompte de 150 €
/// sur un dépôt de 400 € fait « payé 150 / à payer 250 », pas « à payer 400 ».
class LocataireRecetteTotals {
  /// Reste à payer des loyers/dépôt non « en retard » (`sens = recevoir`).
  final double aPayer;

  /// Remboursements (ex. caution) que le locataire doit recevoir : reste dû.
  final double aRecevoir;

  /// Déjà payé par le locataire (soldé **ou** acompte), `sens = recevoir`.
  final double paye;

  /// Reste à payer des lignes « en retard » (`sens = recevoir`).
  final double enRetard;

  const LocataireRecetteTotals({
    this.aPayer = 0,
    this.aRecevoir = 0,
    this.paye = 0,
    this.enRetard = 0,
  });
}

LocataireRecetteTotals computeLocataireRecetteTotals(
    Iterable<RecetteModel> all) {
  var aPayer = 0.0, aRecevoir = 0.0, paye = 0.0, retard = 0.0;
  for (final r in all) {
    if (r.isRemboursement) {
      if (!r.isPaid) aRecevoir += r.solde;
      continue;
    }
    paye += r.montantRecuEffectif;
    if (r.isPaid) continue;
    if (r.statut == 'en_retard') {
      retard += r.solde;
    } else {
      aPayer += r.solde;
    }
  }
  return LocataireRecetteTotals(
    aPayer: _r2(aPayer),
    aRecevoir: _r2(aRecevoir),
    paye: _r2(paye),
    enRetard: _r2(retard),
  );
}

/// Filtre d'une carte de « Mes Finances » (`a_payer` | `a_recevoir` | `recu`
/// | `en_retard`) — cohérent avec [computeLocataireRecetteTotals] : « Payé »
/// liste aussi les lignes à acompte, puisque la carte les compte.
bool locataireRecetteMatchesChip(RecetteModel r, String chip) => switch (chip) {
      'a_payer' => r.statut == 'a_recevoir' && !r.isRemboursement,
      'a_recevoir' => r.statut == 'a_recevoir' && r.isRemboursement,
      'recu' => !r.isRemboursement && r.montantRecuEffectif > 0.004,
      'en_retard' => r.statut == 'en_retard' && !r.isRemboursement,
      _ => true,
    };
