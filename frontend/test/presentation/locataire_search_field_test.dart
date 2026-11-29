import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/locataire_search_field.dart';
import 'package:material_ui/material_ui.dart';

// Recherche de locataire (EDL, agenda) : selo « invité, compte non activé » et
// message vide qui explique pourquoi on ne trouve pas (la recherche par nom ne
// couvre que les locataires déjà liés au bailleur — migration
// 20261118000100_search_locataires_invites).
void main() {
  UsersClient user(String nom, String email, {bool pending = false}) =>
      UsersClient.fromJson({
        'id': email,
        'created_at': '2026-11-18T00:00:00Z',
        'email': email,
        'full_name': nom,
        'invitation_en_attente': pending,
      });

  Future<void> pumpField(
    WidgetTester t,
    Future<List<UsersClient>> Function(String) search, {
    VoidCallback? onCreateNew,
  }) async {
    t.view.physicalSize = const Size(900, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocataireSearchField(
            onSelect: (_) {},
            onCreateNew: onCreateNew,
            search: search,
          ),
        ),
      ),
    );
  }

  Future<void> type(WidgetTester t, String q) async {
    await t.enterText(find.byType(TextField), q);
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
  }

  test(
    'fromJson : invitation_en_attente absent → false ; vrai seulement si true',
    () {
      expect(user('A', 'a@x.fr').invitationEnAttente, isFalse);
      expect(user('B', 'b@x.fr', pending: true).invitationEnAttente, isTrue);
      expect(
        UsersClient.fromJson({
          'id': 'c',
          'created_at': '2026-11-18T00:00:00Z',
          'email': 'c@x.fr',
        }).invitationEnAttente,
        isFalse,
      );
    },
  );

  testWidgets('un invité non activé porte le selo, un autre non', (t) async {
    await pumpField(
      t,
      (_) async => [
        user('Théo Test', 'theo@x.fr', pending: true),
        user('Lucas Martin', 'lucas@x.fr'),
      ],
    );
    await type(t, 'Theo');
    expect(find.textContaining(kLocataireInvitePendingLabel), findsOneWidget);
    expect(find.textContaining('theo@x.fr'), findsOneWidget);
    expect(find.text('lucas@x.fr'), findsOneWidget);
  });

  testWidgets('aucun résultat : message explicatif + option d\'invitation', (
    t,
  ) async {
    await pumpField(t, (_) async => [], onCreateNew: () {});
    await type(t, 'Inconnu');
    expect(find.text(kLocataireSearchEmptyMessage), findsOneWidget);
    expect(kLocataireSearchEmptyMessage, contains('Inviter un locataire'));
    expect(find.text('Enregistrer un nouveau locataire'), findsOneWidget);
  });
}
