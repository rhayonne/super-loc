import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/data/models/users_client.dart' show UserType;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final t0 = DateTime(2026, 11, 18, 10);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('save puis take : rend l\'intention, une seule fois', () async {
    await ContactIntentStore.save(
      const ContactIntent(chambreId: 7, label: 'Chambre 7'),
      now: t0,
    );
    final first = await ContactIntentStore.take(now: t0);
    expect(first, const ContactIntent(chambreId: 7, label: 'Chambre 7'));
    expect(await ContactIntentStore.take(now: t0), isNull,
        reason: 'consommation unique');
  });

  test('peek ne consomme pas', () async {
    await ContactIntentStore.save(const ContactIntent(immeubleId: 3), now: t0);
    expect(await ContactIntentStore.peek(now: t0), isNotNull);
    expect(await ContactIntentStore.peek(now: t0), isNotNull);
    expect(await ContactIntentStore.take(now: t0), isNotNull);
  });

  test('TTL : valide juste avant, ignorée et effacée juste après', () async {
    await ContactIntentStore.save(const ContactIntent(chambreId: 1), now: t0);
    final presque = t0.add(ContactIntentStore.ttl - const Duration(seconds: 1));
    expect(await ContactIntentStore.peek(now: presque), isNotNull);

    final apres = t0.add(ContactIntentStore.ttl + const Duration(seconds: 1));
    expect(await ContactIntentStore.take(now: apres), isNull);
    // Effacée : même « revenue dans les temps », elle ne ressuscite pas.
    expect(await ContactIntentStore.peek(now: t0), isNull);
  });

  test('horloge reculée (âge négatif) : refusée', () async {
    await ContactIntentStore.save(const ContactIntent(chambreId: 1), now: t0);
    expect(
      await ContactIntentStore.take(now: t0.subtract(const Duration(hours: 1))),
      isNull,
    );
  });

  test('valeur corrompue ou incomplète : null, sans exception', () async {
    SharedPreferences.setMockInitialValues({'contact_intent_v1': '{pas du json'});
    expect(await ContactIntentStore.take(now: t0), isNull);
    SharedPreferences.setMockInitialValues({
      'contact_intent_v1': '{"at":"${t0.toIso8601String()}"}',
    });
    expect(await ContactIntentStore.take(now: t0), isNull);
  });

  test('save écrase l\'intention précédente', () async {
    await ContactIntentStore.save(const ContactIntent(chambreId: 1), now: t0);
    await ContactIntentStore.save(const ContactIntent(chambreId: 2), now: t0);
    expect((await ContactIntentStore.take(now: t0))!.chambreId, 2);
  });

  test('clear efface', () async {
    await ContactIntentStore.save(const ContactIntent(chambreId: 1), now: t0);
    await ContactIntentStore.clear();
    expect(await ContactIntentStore.peek(now: t0), isNull);
  });

  group('shouldResumeContact', () {
    bool go({
      bool requested = true,
      bool handled = false,
      UserType? type = UserType.locataire,
      int? demande,
    }) =>
        shouldResumeContact(
          resumeRequested: requested,
          alreadyHandled: handled,
          userType: type,
          demandeId: demande,
        );

    test('locataire sans discussion, reprise demandée : oui', () {
      expect(go(), isTrue);
    });
    test('reprise non demandée : non', () => expect(go(requested: false), isFalse));
    test('déjà traitée (une seule fois) : non', () => expect(go(handled: true), isFalse));
    test('discussion déjà ouverte : non (« Discuter » prend le relais)', () {
      expect(go(demande: 12), isFalse);
    });
    test('propriétaire, admin ou visiteur : non', () {
      expect(go(type: UserType.proprietaire), isFalse);
      expect(go(type: UserType.superAdmin), isFalse);
      expect(go(type: null), isFalse);
    });
  });

  group('ChambreRouteArgs.from', () {
    test('int (ancien format) → sans reprise', () {
      final a = ChambreRouteArgs.from(5)!;
      expect(a.chambreId, 5);
      expect(a.resumeContact, isFalse);
    });
    test('ChambreRouteArgs conservé tel quel', () {
      const src = ChambreRouteArgs(8, resumeContact: true);
      expect(ChambreRouteArgs.from(src), same(src));
    });
    test('autre type : null', () {
      expect(ChambreRouteArgs.from('x'), isNull);
      expect(ChambreRouteArgs.from(null), isNull);
    });
  });
}
