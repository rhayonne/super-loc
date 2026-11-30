import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart'
    show PgStorageException;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Message **lisible en français** pour une erreur technique quelconque
/// (Postgrest, stockage, réseau, délai dépassé…).
///
/// Règle du projet (docs/PATTERNS.md §6) : l'utilisateur ne voit jamais une
/// exception brute (« Erreur : PostgrestException(…) »). Le détail technique
/// part dans `debugPrint` ; l'écran affiche une phrase qui dit quoi faire.
///
/// Pour les erreurs d'authentification, préférer `authErrorMessage`
/// (lib/utils/auth_error.dart), plus précis.
String userMessage(Object error, {String? contexte}) {
  debugPrint('[userMessage] ${contexte ?? ''} $error');

  if (error is TimeoutException) {
    return 'La connexion est trop lente. Réessayez dans un instant.';
  }

  if (error is PostgrestException) {
    final code = error.code ?? '';
    // 42501 = RLS / droits ; PGRST301/JWT = session invalide.
    if (code == '42501' || code == 'PGRST301') {
      return "Vous n'avez pas le droit d'effectuer cette action.";
    }
    if (code == '23505') {
      return 'Cet élément existe déjà.';
    }
    if (code == '23503') {
      return "Cet élément est lié à d'autres données : opération impossible.";
    }
    if (code == '23514' || code == '23502' || code == '22P02') {
      return 'Une des valeurs saisies est invalide. Vérifiez le formulaire.';
    }
    // Messages métier levés par nos triggers (en français, `raise exception`).
    final msg = error.message;
    if (_estMessageMetierFrancais(msg)) return msg;
    return 'Le service est momentanément indisponible. Réessayez.';
  }

  // Fonction de bord (invitation, e-mail…) : 5xx = service indisponible,
  // 401/403 = droit refusé. Jamais le détail brut « status: 500 ».
  if (error is FunctionException) {
    final st = error.status;
    if (st == 401 || st == 403) {
      return "Vous n'avez pas le droit d'effectuer cette action. Reconnectez-vous puis réessayez.";
    }
    if (st >= 500) {
      return "Le service est momentanément indisponible (envoi d'e-mail ou invitation). Réessayez dans quelques minutes.";
    }
    return "L'opération n'a pas pu aboutir. Vérifiez les informations saisies et réessayez.";
  }

  // Fichiers du nouveau backend (pg) : la phrase française est déjà rédigée
  // (taille max, format, session, 429 avec délai, service indisponible…).
  if (error is PgStorageException) return error.message;

  if (error is StorageException) {
    final sc = error.statusCode ?? '';
    if (sc == '413') return 'Le fichier est trop volumineux.';
    if (sc == '403' || sc == '401') {
      return "Vous n'avez pas le droit d'accéder à ce fichier.";
    }
    return "Le fichier n'a pas pu être traité. Réessayez.";
  }

  if (error is AuthException) {
    return 'Votre session a peut-être expiré. Reconnectez-vous.';
  }

  final texte = error.toString().toLowerCase();
  if (texte.contains('socketexception') ||
      texte.contains('clientexception') ||
      texte.contains('failed host lookup') ||
      texte.contains('xmlhttprequest') ||
      texte.contains('connection')) {
    return 'Connexion impossible. Vérifiez votre connexion internet et réessayez.';
  }

  // `Exception('Cet état des lieux est finalisé…')` levée par nos datasources :
  // la phrase est déjà rédigée en français pour l'utilisateur (règle métier).
  // Seules les `Exception` simples passent ici (jamais un `StateError`, un
  // `TypeError`… dont le texte est technique).
  if (error is Exception) {
    final brut = error.toString();
    final msg = brut.startsWith('Exception: ')
        ? brut.substring('Exception: '.length).trim()
        : null;
    if (msg != null && _estMessageMetierFrancais(msg)) return msg;
  }

  return "Une erreur est survenue. Réessayez ; si le problème continue, contactez l'assistance.";
}

/// Les `raise exception` de nos migrations sont déjà rédigées pour l'utilisateur
/// (français, sans jargon SQL). On les laisse passer ; tout le reste est masqué.
bool _estMessageMetierFrancais(String msg) {
  if (msg.isEmpty || msg.length > 240) return false;
  final m = msg.toLowerCase();
  if (m.contains('violates') ||
      m.contains('relation ') ||
      m.contains('column ') ||
      m.contains('syntax') ||
      m.contains('function ') ||
      m.contains('permission denied') ||
      m.contains('row-level security') ||
      m.contains('jwt')) {
    return false;
  }
  // Heuristique : présence de lettres accentuées ou de mots français usuels.
  return RegExp(r'[éèêàùçôî]|\b(le|la|les|un|une|ne|pas|doit|impossible|déjà)\b')
      .hasMatch(m);
}
