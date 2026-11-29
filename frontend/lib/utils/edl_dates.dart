// Règles de dates des états des lieux (EDL) et du bail — Dart pur, sans Flutter,
// donc testables sans widget ni Supabase (voir test/presentation/edl_dates_test.dart).
//
// Toutes les fonctions travaillent sur des **dates calendaires** : l'heure est
// ignorée (`DateTime.now()` arrive souvent avec heures/minutes).

/// Durée de bail par défaut (mois) quand ni la chambre ni l'immeuble n'en
/// définissent une.
const int kDefaultBailDureeMois = 12;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Date de fin d'un bail : **début + [dureeMois] mois − 1 jour**.
///
/// Règle de fin de mois : le « même jour » du mois d'arrivée est l'anniversaire ;
/// s'il n'existe pas (31 → février, 29/02 → année non bissextile), l'anniversaire
/// est **ramené au dernier jour** du mois d'arrivée, puis on retranche un jour.
/// Exemples :
///  - 01/12/2026 + 12 → 30/11/2027
///  - 15/03/2026 + 12 → 14/03/2027
///  - 31/01/2026 + 1  → anniversaire 28/02/2026 → **27/02/2026**
///  - 29/02/2028 + 12 → anniversaire 28/02/2029 → **27/02/2029**
/// Conséquence assumée : deux débuts différents (ex. 30/01 et 31/01 + 1 mois)
/// peuvent donner la même fin (27/02).
///
/// [dureeMois] ≤ 0 → renvoie le début (jamais une fin antérieure).
DateTime bailEndDate(DateTime debut, int dureeMois) {
  final d = _day(debut);
  if (dureeMois <= 0) return d;
  final totalMonths = d.month - 1 + dureeMois;
  final year = d.year + totalMonths ~/ 12;
  final month = totalMonths % 12 + 1;
  // Dernier jour du mois d'arrivée (jour 0 du mois suivant).
  final lastDay = DateTime(year, month + 1, 0).day;
  final day = d.day > lastDay ? lastDay : d.day;
  // `day - 1` : Dart normalise le jour 0 vers le dernier jour du mois précédent
  // (sans passer par une Duration, donc sans dérive liée à l'heure d'été).
  return DateTime(year, month, day - 1);
}

/// Début de bail proposé par défaut : date de l'EDL d'**entrée** si elle existe,
/// sinon la date d'effet (immeuble/chambre) si connue, sinon aujourd'hui.
DateTime defaultBailStart({
  DateTime? edlEntreeDate,
  DateTime? dateEffet,
  DateTime? today,
}) {
  final d = edlEntreeDate ?? dateEffet ?? today ?? DateTime.now();
  return _day(d);
}

/// Durée de bail proposée : celle de la chambre, sinon celle de l'immeuble
/// (première valeur strictement positive), sinon [kDefaultBailDureeMois].
int defaultBailDuree({int? chambre, int? immeuble}) {
  if (chambre != null && chambre > 0) return chambre;
  if (immeuble != null && immeuble > 0) return immeuble;
  return kDefaultBailDureeMois;
}

/// Date proposée pour un **nouvel** EDL : la date d'effet (immeuble/chambre) si
/// elle est connue, sinon aujourd'hui. Aucune date n'est inventée (pas de « 1er
/// du mois suivant »). NB : aujourd'hui, ni `Immeubles` ni `Chambres` ne portent
/// de date d'effet → le résultat est toujours « aujourd'hui » ; le helper
/// centralise la règle pour le jour où ce champ existera.
DateTime defaultEdlDate({DateTime? dateEffet, DateTime? today}) =>
    _day(dateEffet ?? today ?? DateTime.now());

/// Date de remise d'une clé par défaut (et pour « Remise ce jour ») : la date de
/// l'EDL, à défaut aujourd'hui.
DateTime defaultCleDate({DateTime? edlDate, DateTime? today}) =>
    _day(edlDate ?? today ?? DateTime.now());

/// Avertissements **non bloquants** (français) sur l'incohérence des dates à la
/// finalisation. Liste vide = rien à signaler.
///  - finalisation antérieure à la date de l'EDL → l'EDL n'a peut-être pas encore eu lieu ;
///  - (EDL d'entrée uniquement) début de bail antérieur à la date de l'EDL.
List<String> bailDateWarnings({
  required DateTime? edlDate,
  required DateTime dateFinalisation,
  required DateTime dateDebut,
  required bool isEntree,
}) {
  if (edlDate == null) return const [];
  final edl = _day(edlDate);
  final fin = _day(dateFinalisation);
  final debut = _day(dateDebut);
  final out = <String>[];
  if (fin.isBefore(edl)) {
    out.add(
      "La date de finalisation (${_fmt(fin)}) est antérieure à la date de "
      "l'état des lieux (${_fmt(edl)}) : vérifiez que l'état des lieux a bien eu lieu.",
    );
  }
  if (isEntree && debut.isBefore(edl)) {
    out.add(
      'La date de début du bail (${_fmt(debut)}) est antérieure à la date de '
      "l'état des lieux d'entrée (${_fmt(edl)}).",
    );
  }
  return out;
}

String _fmt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
