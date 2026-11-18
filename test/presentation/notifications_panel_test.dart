import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/data/models/bail_notifications.dart';
import 'package:habitafrance/data/models/notification_model.dart';
import 'package:habitafrance/presentation/widgets/notification_card.dart';
import 'package:habitafrance/presentation/widgets/notifications_panel.dart';

/// Notification de test. Sans `body` : le corps passe par `flutter_markdown`
/// (thème legacy), hors sujet ici.
NotificationModel _n(
  int id, {
  bool read = false,
  String type = 'bail_signe',
  String? title,
}) => NotificationModel(
  id: id,
  proprietaireId: 'p',
  recipientId: 'p',
  type: type,
  title: title ?? 'Notif $id',
  isRead: read,
  // Plus l'id est grand, plus la notification est ancienne (ordre du
  // datasource : la plus récente d'abord).
  createdAt: DateTime(2026, 11, 16, 12).subtract(Duration(minutes: id)),
);

Future<void> _pump(
  WidgetTester tester, {
  required List<NotificationModel> notifs,
  ValueChanged<NotificationModel>? onTap,
  VoidCallback? onMarkAllRead,
  int historyLimit = 50,
  double width = 900,
}) async {
  tester.view.physicalSize = Size(width, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: NotificationsPanel(
            notifications: notifs,
            onTap: onTap ?? (_) {},
            onMarkAllRead: onMarkAllRead ?? () {},
            historyLimit: historyLimit,
          ),
        ),
      ),
    ),
  );
}

Finder get _toggle => find.byKey(const ValueKey('notif-history-toggle'));

void main() {
  group('NotificationsPanel — non lues en avant, lues consultables', () {
    testWidgets('aucune notification → rien n’est rendu', (tester) async {
      await _pump(tester, notifs: const []);
      expect(find.text('Notifications'), findsNothing);
      expect(find.byType(NotificationCard), findsNothing);
      expect(_toggle, findsNothing);
    });

    testWidgets('les non lues sont visibles, les lues repliées par défaut', (
      tester,
    ) async {
      await _pump(
        tester,
        notifs: [_n(1), _n(2), _n(3, read: true), _n(4, read: true)],
      );
      expect(find.text('Notif 1'), findsOneWidget);
      expect(find.text('Notif 2'), findsOneWidget);
      expect(find.text('Notif 3'), findsNothing);
      expect(find.text('Notif 4'), findsNothing);
      // Compteur = non lues seulement.
      expect(find.widgetWithText(Chip, '2'), findsOneWidget);
      expect(find.text('Tout marquer comme lu'), findsOneWidget);
      expect(find.text('Voir les notifications lues (2)'), findsOneWidget);
    });

    testWidgets('« Voir les notifications lues » déplie puis replie '
        'l’historique, en teinte secondaire', (tester) async {
      await _pump(tester, notifs: [_n(1), _n(3, read: true)]);

      await tester.tap(_toggle);
      await tester.pump();
      expect(find.text('Notif 3'), findsOneWidget);
      expect(find.text('Masquer les notifications lues'), findsOneWidget);
      // Lue = teinte secondaire (onSurfaceVariant), SANS Opacity (contraste AA).
      expect(find.byKey(const ValueKey('notif-read-3')), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      Color? titreColor(String t) =>
          tester.widget<Text>(find.text(t)).style?.color;
      expect(titreColor('Notif 3'), AppColors.onSurfaceVariant);
      // Non lue : texte plein, pas la teinte secondaire.
      expect(titreColor('Notif 1'), isNot(AppColors.onSurfaceVariant));

      await tester.tap(_toggle);
      await tester.pump();
      expect(find.text('Notif 3'), findsNothing);
    });

    testWidgets('tout est lu → le bloc reste, avec l’accès à l’historique '
        'mais sans « Tout marquer comme lu »', (tester) async {
      // Régression W4-13 : le bloc disparaissait dès que tout était lu, et
      // avec lui tout moyen de relire une notification.
      await _pump(tester, notifs: [_n(1, read: true), _n(2, read: true)]);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Aucune nouvelle notification.'), findsOneWidget);
      expect(find.text('Tout marquer comme lu'), findsNothing);
      expect(find.byType(Chip), findsNothing);
      expect(find.text('Voir les notifications lues (2)'), findsOneWidget);
    });

    testWidgets('que des non lues → pas de lien d’historique', (tester) async {
      await _pump(tester, notifs: [_n(1), _n(2)]);
      expect(_toggle, findsNothing);
    });

    testWidgets('l’historique est plafonné aux N plus récentes, et le dit', (
      tester,
    ) async {
      final notifs = [for (var i = 1; i <= 8; i++) _n(i, read: true)];
      await _pump(tester, notifs: notifs, historyLimit: 5);
      expect(find.text('Voir les notifications lues (5)'), findsOneWidget);

      await tester.tap(_toggle);
      await tester.pump();
      expect(find.byType(NotificationCard), findsNWidgets(5));
      // Les plus récentes (tête de liste) sont gardées, les plus anciennes non.
      expect(find.text('Notif 1'), findsOneWidget);
      expect(find.text('Notif 5'), findsOneWidget);
      expect(find.text('Notif 6'), findsNothing);
      expect(
        find.text('Seules les 5 dernières notifications lues sont affichées.'),
        findsOneWidget,
      );
    });

    testWidgets('sous le plafond → aucune mention de troncature', (
      tester,
    ) async {
      await _pump(tester, notifs: [_n(1, read: true)], historyLimit: 5);
      await tester.tap(_toggle);
      await tester.pump();
      expect(find.textContaining('Seules les'), findsNothing);
    });

    testWidgets('le plafond ne s’applique pas aux non lues', (tester) async {
      final notifs = [for (var i = 1; i <= 6; i++) _n(i)];
      await _pump(tester, notifs: notifs, historyLimit: 2);
      expect(find.byType(NotificationCard), findsNWidgets(6));
    });

    testWidgets('clic sur une non lue ET sur une lue → onTap reçoit la '
        'notification (la lue reste donc navigable)', (tester) async {
      final taps = <NotificationModel>[];
      await _pump(
        tester,
        notifs: [
          _n(1, type: 'bail_a_signer'),
          _n(2, read: true, type: 'echeances_creees'),
        ],
        onTap: taps.add,
      );

      await tester.tap(find.text('Notif 1'));
      await tester.tap(_toggle);
      await tester.pump();
      await tester.tap(find.text('Notif 2'));

      expect(taps.map((n) => n.id), [1, 2]);
      expect(taps[1].isRead, isTrue);
      // L'appelant route avec `bailNotifTarget` : une notification lue mène
      // toujours à la bonne page.
      expect(bailNotifTarget(taps[0].type), BailNotifTarget.edl);
      expect(bailNotifTarget(taps[1].type), BailNotifTarget.finances);
    });

    testWidgets('« Tout marquer comme lu » appelle le callback', (
      tester,
    ) async {
      var appels = 0;
      await _pump(tester, notifs: [_n(1)], onMarkAllRead: () => appels++);
      await tester.tap(find.text('Tout marquer comme lu'));
      expect(appels, 1);
    });

    testWidgets('l’historique reste déplié quand la liste est rechargée', (
      tester,
    ) async {
      // Un clic sur une notification recharge le tableau de bord : replier
      // l'historique à chaque fois obligerait à le rouvrir pour la suivante.
      await _pump(tester, notifs: [_n(1), _n(2, read: true)]);
      await tester.tap(_toggle);
      await tester.pump();
      await _pump(tester, notifs: [_n(1, read: true), _n(2, read: true)]);
      expect(find.text('Notif 1'), findsOneWidget);
      expect(find.text('Notif 2'), findsOneWidget);
    });

    testWidgets('écran étroit (320 px) → aucun débordement', (tester) async {
      await _pump(
        tester,
        width: 320,
        notifs: [
          _n(1, title: 'Un titre de notification particulièrement long'),
          _n(2, read: true),
        ],
      );
      await tester.tap(_toggle);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
