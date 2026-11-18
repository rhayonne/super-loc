import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:habitafrance/utils/user_message.dart';

void main() {
  group('userMessage', () {
    test('timeout → phrase de lenteur', () {
      expect(userMessage(TimeoutException('x')), contains('trop lente'));
    });

    test('RLS (42501) → pas de droit', () {
      final e = const PostgrestException(message: 'new row violates row-level security', code: '42501');
      final m = userMessage(e);
      expect(m, contains("pas le droit"));
      expect(m, isNot(contains('row-level')));
    });

    test('doublon (23505) → existe déjà', () {
      final e = const PostgrestException(message: 'duplicate key value', code: '23505');
      expect(userMessage(e), 'Cet élément existe déjà.');
    });

    test('message métier français d’un trigger est conservé', () {
      final e = const PostgrestException(
          message: 'Ce numéro de téléphone est déjà utilisé par un autre locataire.',
          code: 'P0001');
      expect(userMessage(e), contains('déjà utilisé'));
    });

    test('jargon SQL anglais est masqué', () {
      final e = const PostgrestException(
          message: 'column "foo" of relation "Chambres" does not exist', code: '42703');
      final m = userMessage(e);
      expect(m, isNot(contains('column')));
      expect(m, contains('momentanément'));
    });

    test('réseau → connexion impossible', () {
      expect(userMessage(Exception('SocketException: Failed host lookup')),
          contains('Connexion impossible'));
    });

    test('Exception métier française d\'un datasource est conservée', () {
      final e = Exception(
          'Cet état des lieux est finalisé et ne peut pas être supprimé.');
      expect(userMessage(e),
          'Cet état des lieux est finalisé et ne peut pas être supprimé.');
    });

    test('Exception technique anglaise reste masquée', () {
      final m = userMessage(Exception('type _Map is not a subtype of List'));
      expect(m, contains('erreur est survenue'));
      expect(m, isNot(contains('subtype')));
    });

    test('fonction de bord 500 → service indisponible, sans « status: 500 »', () {
      final m = userMessage(FunctionException(status: 500, details: 'x'));
      expect(m, contains('momentanément indisponible'));
      expect(m, isNot(contains('500')));
    });

    test('fonction de bord 401 → droit refusé', () {
      expect(userMessage(FunctionException(status: 401)), contains('pas le droit'));
    });

    test('inconnu → phrase générique sans le détail', () {
      final m = userMessage(StateError('boom interne'));
      expect(m, isNot(contains('boom')));
      expect(m, contains('erreur est survenue'));
    });
  });
}
