import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/profile_visibility.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/profile_visibility_section.dart';
import 'package:habitafrance/presentation/widgets/user_profile_card.dart';
import 'package:material_ui/material_ui.dart';

UsersClient _profile({DateTime? dob, String? phone, ProfileVisibility? vis}) =>
    UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'theo@exemple.fr',
      fullName: 'Théo Martin',
      phone: phone,
      dateOfBirth: dob,
      profileVisibility: vis ?? ProfileVisibility.consentiDefaults,
    );

Future<void> _pump(WidgetTester t, UsersClient p) async {
  t.view.physicalSize = const Size(800, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ProfileVisibilitySection(profile: p, audience: 'aux propriétaires'),
      ),
    ),
  ));
  await t.pump();
}

void main() {
  final dob = DateTime(DateTime.now().year - 30, 1, 1);

  testWidgets('aperçu : « Âge » affiché quand l\'interrupteur est ON et la date de naissance connue',
      (t) async {
    await _pump(t, _profile(dob: dob, phone: '+33612345678'));
    // Libellé du réglage + ligne de l'aperçu.
    expect(find.text('30 ans'), findsOneWidget);
    expect(find.text('+33612345678'), findsOneWidget);
  });

  testWidgets('aperçu : date de naissance ajoutée APRÈS (profil rechargé) → l\'âge apparaît',
      (t) async {
    await _pump(t, _profile());
    expect(find.text('30 ans'), findsNothing);
    // Le parent recharge le profil après l'enregistrement de « Mes informations ».
    await _pump(t, _profile(dob: dob));
    expect(find.text('30 ans'), findsOneWidget);
  });

  testWidgets('aperçu : téléphone masqué → absent de l\'aperçu', (t) async {
    await _pump(
        t,
        _profile(
          dob: dob,
          phone: '+33612345678',
          vis: const ProfileVisibility(phone: false),
        ));
    expect(find.text('+33612345678'), findsNothing);
    expect(find.text('30 ans'), findsOneWidget);
  });

  testWidgets('aperçu : la hauteur épouse le contenu (pas de grand vide)',
      (t) async {
    await _pump(
        t,
        _profile(
          dob: DateTime(1998, 3, 4),
          phone: '+33612345678',
          vis: ProfileVisibility.consentiDefaults,
        ));
    final mail = find.text('theo@exemple.fr');
    final card = find.byType(UserProfileCard);
    final vide = t.getRect(card).bottom - t.getRect(mail).bottom;
    // Sous le dernier champ : la marge du corps (AppSpacing.lg) + celle de la
    // ligne, pas les ~200 px de vide de l'ancienne hauteur fixe.
    expect(vide, lessThan(80));
    expect(vide, greaterThanOrEqualTo(0));
    final troisChamps = t.getRect(card).height;

    // Moins de champs montrés : la fiche rétrécit d'autant (arbre neuf, car
    // l'état des interrupteurs survit à un simple changement de profil).
    await t.pumpWidget(const SizedBox());
    await _pump(
        t,
        _profile(
          dob: DateTime(1998, 3, 4),
          phone: '+33612345678',
          vis: const ProfileVisibility(age: false, phone: false, email: false),
        ));
    final h = t.getRect(find.byType(UserProfileCard)).height;
    // Un champ visible en moins = ~ une ligne en moins (> 40 px), sans fixe.
    expect(h, lessThan(troisChamps - 100));
  });

  testWidgets('aperçu : l\'e-mail (dernier champ) n\'est pas coupé par le cadre',
      (t) async {
    await _pump(
        t,
        _profile(
          dob: DateTime(1998, 3, 4),
          phone: '+33612345678',
          vis: ProfileVisibility.consentiDefaults,
        ));
    final mail = find.text('theo@exemple.fr');
    expect(mail, findsOneWidget);
    final frame = find.ancestor(
        of: find.byType(UserProfileCard), matching: find.byType(Container)).first;
    expect(t.getRect(mail).bottom, lessThanOrEqualTo(t.getRect(frame).bottom));
  });
}
