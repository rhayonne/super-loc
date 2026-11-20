import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/data/models/profile_card_data.dart';
import 'package:habitafrance/data/models/profile_visibility.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/contact_dialog.dart';
import 'package:material_ui/material_ui.dart';

UsersClient _profile({
  ProfileVisibility visibility = ProfileVisibility.consentiDefaults,
  String? phone,
  DateTime? dob,
}) =>
    UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'loc@exemple.fr',
      fullName: 'Camille Test',
      phone: phone,
      dateOfBirth: dob,
      profileVisibility: visibility,
    );

/// Ouvre le dialogue réel (public) avec un `send` simulé. Renvoie le résultat
/// du `showDialog` via [outcomes].
Future<void> _open(
  WidgetTester tester, {
  required Future<void> Function(String, List<int>) send,
  required List<ContactOutcome?> outcomes,
  UsersClient? profile,
  Future<List<DocumentLocataire>> Function(String)? loadDocs,
  Future<List<DocumentTypeRef>> Function()? loadTypes,
  Size size = const Size(1000, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              outcomes.add(await showDialog<ContactOutcome>(
                context: context,
                builder: (_) => ContactDialog(
                  profile: profile ?? _profile(),
                  immeubleId: 1,
                  immeubleName: 'Résidence Test',
                  chambreName: 'Chambre 1',
                  send: send,
                  loadProprioNom: (_) async => 'Paul Bailleur',
                  loadTypes: loadTypes ?? () async => const [],
                  loadDocs: loadDocs ?? (_) async => const [],
                ),
              ));
            },
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
}

Finder get _champ => find.byType(TextField);
Finder get _envoyer => find.text('Envoyer');

void main() {
  testWidgets('hauteur 500 px : « Envoyer » et « Annuler » visibles sans défiler',
      (t) async {
    await _open(t,
        send: (_, _) async {},
        outcomes: [],
        size: const Size(1000, 500));
    final h = t.view.physicalSize.height;
    for (final label in ['Envoyer', 'Annuler']) {
      final r = t.getRect(find.text(label));
      expect(r.top, greaterThanOrEqualTo(0), reason: label);
      expect(r.bottom, lessThanOrEqualTo(h), reason: label);
    }
    // Le contenu, lui, défile au-dessus des actions fixes.
    expect(find.byType(SingleChildScrollView), findsWidgets);
    final actions = t.getRect(find.text('Envoyer')).top;
    final zone = find.descendant(
        of: find.byType(ContactDialog),
        matching: find.byType(SingleChildScrollView));
    expect(t.getRect(zone.first).bottom, lessThanOrEqualTo(actions + 1),
        reason: 'la zone défilable ne passe pas sous les actions fixes');
    // Le champ message est atteignable en défilant la zone, pas les actions.
    await t.scrollUntilVisible(_champ, 100, scrollable: find.descendant(of: zone.first, matching: find.byType(Scrollable)).first);
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();
  });

  testWidgets('« Envoyer » désactivé et expliqué tant que le message est vide',
      (t) async {
    await _open(t, send: (_, _) async {}, outcomes: []);
    expect(find.text('Écrivez un message pour activer « Envoyer ».'),
        findsOneWidget);
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    expect(find.text('Écrivez un message pour activer « Envoyer ».'),
        findsNothing);
  });

  testWidgets('échec : le dialogue reste ouvert, texte conservé, erreur en ligne',
      (t) async {
    final outcomes = <ContactOutcome?>[];
    var appels = 0;
    await _open(t, outcomes: outcomes, send: (_, _) async {
      appels++;
      throw Exception('socketexception: connection refused');
    });
    await t.enterText(_champ, 'Je suis intéressé par la chambre');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();

    expect(appels, 1);
    expect(outcomes, isEmpty, reason: 'le dialogue ne doit pas se fermer');
    expect(find.byKey(const ValueKey('contact-error')), findsOneWidget);
    expect(find.textContaining('Connexion impossible'), findsOneWidget);
    // Le jargon technique ne fuit pas.
    expect(find.textContaining('socketexception'), findsNothing);
    final tf = t.widget<TextField>(_champ);
    expect(tf.controller!.text, 'Je suis intéressé par la chambre');
    expect(tf.enabled, isTrue, reason: 'on peut corriger / réessayer');
  });

  testWidgets('échec puis réessai réussi : ferme avec « sent »', (t) async {
    final outcomes = <ContactOutcome?>[];
    var appels = 0;
    await _open(t, outcomes: outcomes, send: (_, _) async {
      appels++;
      if (appels == 1) throw Exception('connection');
    });
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('contact-error')), findsOneWidget);
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(appels, 2);
    expect(outcomes, [ContactOutcome.sent]);
    expect(find.byType(ContactDialog), findsNothing);
  });

  testWidgets('échec de partage du dossier : ferme (le message est parti)',
      (t) async {
    final outcomes = <ContactOutcome?>[];
    await _open(t, outcomes: outcomes, send: (_, _) async {
      throw CandidatureShareException(1, 'x');
    });
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(outcomes, [ContactOutcome.sentWithoutShare]);
  });

  group('P1 — seul ce que la personne accepte de montrer est annoncé', () {
    final dob = DateTime(DateTime.now().year - 30, 1, 1);

    test('contactDisclosure : téléphone masqué → ni listé ni dans la phrase', () {
      final d = contactDisclosure(_profile(
        phone: '+33612345678',
        dob: dob,
        visibility: const ProfileVisibility(age: true, phone: false, email: true),
      ));
      expect(d.fields.keys,
          [ProfileVisibilityField.age, ProfileVisibilityField.email]);
      expect(d.labelsSentence, 'nom complet, âge et adresse e-mail');
      expect(d.consentSentence, isNot(contains('téléphone')));
    });

    test('contactDisclosure : tout masqué → nom seul ; champ vide jamais listé', () {
      final d = contactDisclosure(_profile(
        phone: '+33612345678',
        dob: dob,
        visibility: ProfileVisibility.minimalDefaults,
      ));
      expect(d.fields, isEmpty);
      expect(d.labelsSentence, 'nom complet');
      // Visible mais non renseigné (pas de téléphone) : pas de ligne « — ».
      final vide = contactDisclosure(_profile());
      expect(vide.fields.keys, [ProfileVisibilityField.email]);
    });

    testWidgets('dialogue : « Téléphone » absent quand l\'interrupteur est coupé',
        (t) async {
      await _open(t,
          send: (_, _) async {},
          outcomes: [],
          profile: _profile(
            phone: '+33612345678',
            dob: dob,
            visibility:
                const ProfileVisibility(age: true, phone: false, email: true),
          ));
      expect(find.textContaining('+33612345678'), findsNothing);
      expect(find.text('Téléphone : '), findsNothing);
      expect(find.text('Âge : '), findsOneWidget);
      expect(find.text('30 ans'), findsOneWidget);
      final phrase = t.widget<Text>(find.byKey(const ValueKey('contact-consent')));
      expect(phrase.data, isNot(contains('téléphone')));
    });

    testWidgets('dialogue : tout visible → téléphone listé', (t) async {
      await _open(t,
          send: (_, _) async {},
          outcomes: [],
          profile: _profile(phone: '+33612345678', dob: dob));
      expect(find.text('+33612345678'), findsOneWidget);
      final phrase = t.widget<Text>(find.byKey(const ValueKey('contact-consent')));
      expect(phrase.data, contains('numéro de téléphone'));
    });
  });

  group('P2 — candidature sans dossier', () {
    testWidgets('candidater sans cocher aucun document : envoi possible, aucun id partagé',
        (t) async {
      List<int>? ids;
      final outcomes = <ContactOutcome?>[];
      await _open(t,
          outcomes: outcomes,
          send: (_, i) async => ids = i,
          loadTypes: () async => const [
                DocumentTypeRef(
                    code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 1),
              ],
          loadDocs: (_) async => [
                DocumentLocataire(
                    id: 1,
                    ownerId: 'u1',
                    typeCode: 'rib',
                    nomFichier: 'rib.png',
                    storagePath: 'coffre/u1/1.png',
                    mime: 'image/png',
                    taille: 1),
              ]);
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pumpAndSettle();
      await t.enterText(_champ, 'Bonjour');
      await t.pump();
      expect(find.text('0 document sélectionné'), findsOneWidget);
      await t.tap(find.text('Envoyer ma candidature'));
      await t.pumpAndSettle();
      expect(ids, isEmpty);
      expect(outcomes, [ContactOutcome.sentCandidature]);
    });

    testWidgets('document coché : candidature avec dossier', (t) async {
      List<int>? ids;
      final outcomes = <ContactOutcome?>[];
      await _open(t,
          outcomes: outcomes,
          send: (_, i) async => ids = i,
          loadTypes: () async => const [
                DocumentTypeRef(
                    code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 1),
              ],
          loadDocs: (_) async => [
                DocumentLocataire(
                    id: 1,
                    ownerId: 'u1',
                    typeCode: 'rib',
                    nomFichier: 'rib.png',
                    storagePath: 'coffre/u1/1.png',
                    mime: 'image/png',
                    taille: 1),
              ]);
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('candidature-doc-1')));
      await t.pump();
      await t.enterText(_champ, 'Bonjour');
      await t.pump();
      await t.tap(find.text('Envoyer ma candidature'));
      await t.pumpAndSettle();
      expect(ids, [1]);
      expect(outcomes, [ContactOutcome.sentWithDocuments]);
    });
  });

  group('message de candidature dynamique', () {
    Future<void> openWithDoc(WidgetTester t) => _open(t,
        outcomes: [],
        send: (_, _) async {},
        loadTypes: () async => const [
              DocumentTypeRef(
                  code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 1),
            ],
        loadDocs: (_) async => [
              DocumentLocataire(
                  id: 1,
                  ownerId: 'u1',
                  typeCode: 'rib',
                  nomFichier: 'rib.png',
                  storagePath: 'coffre/u1/1.png',
                  mime: 'image/png',
                  taille: 1),
            ]);
    String texte(WidgetTester t) =>
        t.widget<TextField>(_champ).controller!.text;

    testWidgets('sans document : pas de « pièces jointes » ; avec : oui ; décoché : retire',
        (t) async {
      await openWithDoc(t);
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pumpAndSettle();
      expect(texte(t), contains('candidater pour Chambre 1 (Résidence Test)'));
      expect(texte(t), isNot(contains('jointes')));
      await t.tap(find.byKey(const ValueKey('candidature-doc-1')));
      await t.pump();
      expect(texte(t), contains('pièces de mon dossier jointes'));
      await t.tap(find.byKey(const ValueKey('candidature-doc-1')));
      await t.pump();
      expect(texte(t), isNot(contains('jointes')));
    });

    testWidgets('texte modifié par le locataire : jamais écrasé', (t) async {
      await openWithDoc(t);
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pumpAndSettle();
      await t.enterText(_champ, 'Mon texte à moi');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('candidature-doc-1')));
      await t.pump();
      expect(texte(t), 'Mon texte à moi');
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pumpAndSettle();
      expect(texte(t), 'Mon texte à moi');
    });
  });

  group('P5 — snackbar après envoi', () {
    test('avec fil : action « Ouvrir la discussion », durée explicite', () {
      var ouvert = 0;
      final sb = contactSentSnackBar('Candidature envoyée', onOpen: () => ouvert++);
      expect(sb.action?.label, 'Ouvrir la discussion');
      sb.action!.onPressed();
      expect(ouvert, 1);
      expect(sb.duration, const Duration(seconds: 10));
    });

    test('sans quadro / sans fil : pas d\'action', () {
      expect(contactSentSnackBar('Message envoyé').action, isNull);
    });
  });

  group('P5 — flux complet de showContactDialog', () {
    testWidgets(
        'le widget appelant est démonté par onSent (rechargement) : snackbar + action « Ouvrir la discussion » restent',
        (t) async {
      t.view.physicalSize = const Size(1000, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final ouverts = <int>[];
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: _Host(onOpen: ouverts.add, demandeId: 42)),
      ));
      await t.tap(find.text('Contacter'));
      await t.pumpAndSettle();
      await t.enterText(_champ, 'Bonjour');
      await t.pump();
      await t.tap(_envoyer);
      await t.pumpAndSettle();

      // L'hôte a été « rechargé » : le bouton appelant n'existe plus…
      expect(find.text('Contacter'), findsNothing);
      // …mais le message de succès et l'action sont là.
      expect(find.text('Votre message a été envoyé au propriétaire.'),
          findsOneWidget);
      await t.tap(find.text('Ouvrir la discussion'));
      await t.pump();
      expect(ouverts, [42]);
    });

    testWidgets('sans quadro (pas de callback) : message seul, sans action',
        (t) async {
      t.view.physicalSize = const Size(1000, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: _Host(onOpen: null, demandeId: 42)),
      ));
      await t.tap(find.text('Contacter'));
      await t.pumpAndSettle();
      await t.enterText(_champ, 'Bonjour');
      await t.pump();
      await t.tap(_envoyer);
      await t.pumpAndSettle();
      expect(find.text('Votre message a été envoyé au propriétaire.'),
          findsOneWidget);
      expect(find.text('Ouvrir la discussion'), findsNothing);
    });
  });
}

/// Hôte qui reproduit la fiche de chambre : `onSent` recharge (= démonte) le
/// widget qui a appelé `showContactDialog`.
class _Host extends StatefulWidget {
  final ValueChanged<int>? onOpen;
  final int demandeId;
  const _Host({required this.onOpen, required this.demandeId});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _caller = true;

  @override
  Widget build(BuildContext context) {
    if (!_caller) return const Text('rechargé');
    return Builder(
      builder: (ctx) => ElevatedButton(
        onPressed: () => showContactDialog(
          ctx,
          profile: _profile(),
          immeubleId: 1,
          immeubleName: 'Résidence Test',
          chambreName: 'Chambre 1',
          onSent: () => setState(() => _caller = false),
          onOuvrirDiscussion: widget.onOpen,
          reloadProfile: () async => _profile(),
          sendOverride: (_, _) async {},
          findDemandeIdOverride: () async => widget.demandeId,
        ),
        child: const Text('Contacter'),
      ),
    );
  }
}
