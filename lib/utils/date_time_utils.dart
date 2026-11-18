/// Helpers purs pour les colonnes Postgres `timestamptz`.
///
/// **Règle** : un `timestamptz` est un instant absolu.
/// - À l'**écriture**, on envoie toujours de l'UTC explicite (suffixe `Z`) :
///   `DateTime.now().toIso8601String()` (heure locale, SANS offset) serait
///   interprété comme de l'UTC par le serveur → un navigateur à Paris
///   (UTC+1/+2) écrirait une heure trop tard (parfois dans le futur).
/// - À la **lecture**, PostgREST renvoie un instant avec offset ; `DateTime.parse`
///   le rend en UTC (`isUtc == true`) → on le convertit en heure locale avant
///   tout affichage.
///
/// Ne PAS utiliser ces helpers pour les colonnes `date` (calendaires :
/// `date_etat_lieux`, `date_finalisation`, `date_echeance`, `date_debut_bail`…) :
/// ce sont des dates locales sans fuseau, formatées en `yyyy-MM-dd`.
library;

/// Instant courant en ISO 8601 UTC (se termine par `Z`), pour écrire dans une
/// colonne `timestamptz`.
String nowUtcIso() => DateTime.now().toUtc().toIso8601String();

/// Convertit un [DateTime] quelconque en ISO 8601 UTC pour une colonne
/// `timestamptz`.
String toUtcIso(DateTime d) => d.toUtc().toIso8601String();

/// Parse un `timestamptz` renvoyé par PostgREST et le rend en heure locale.
DateTime parseTimestamptz(String s) => DateTime.parse(s).toLocal();

/// Variante tolérante : `null`/vide/illisible → `null`.
DateTime? parseTimestamptzOrNull(Object? s) {
  if (s is! String || s.isEmpty) return null;
  return DateTime.tryParse(s)?.toLocal();
}
