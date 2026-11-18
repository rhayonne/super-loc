import 'package:material_ui/material_ui.dart';

import 'package:habitafrance/data/models/notification_model.dart';
import 'package:habitafrance/presentation/widgets/notification_card.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bloc « Notifications » des tableaux de bord — **le même pour les trois
/// profils** (propriétaire, locataire, super admin).
///
/// Deux étages :
/// 1. les notifications **non lues**, en avant, avec « Tout marquer comme lu » ;
/// 2. un accès discret **« Voir les notifications lues »** qui déplie
///    l'historique (les [historyLimit] plus récentes, en style atténué).
///
/// Avant ce widget, une notification lue disparaissait de l'écran pour de
/// bon : impossible de retrouver un avis sur lequel on avait cliqué trop vite.
/// L'historique reste cliquable — [onTap] est appelé pour une notification lue
/// exactement comme pour une non lue, à l'appelant de mener à la bonne page.
///
/// Le widget ne lit rien lui-même : il reçoit [notifications] (lues **et** non
/// lues, de la plus récente à la plus ancienne — l'ordre de
/// `NotificationsDatasource.listForRecipient`). S'il n'y a rien du tout, il ne
/// rend rien (pas de titre au-dessus du vide).
class NotificationsPanel extends StatefulWidget {
  /// Toutes les notifications du destinataire (lues et non lues).
  final List<NotificationModel> notifications;

  /// Tap sur une notification, lue ou non.
  final ValueChanged<NotificationModel> onTap;

  final VoidCallback onMarkAllRead;

  /// Nombre maximal de notifications lues montrées dans l'historique.
  final int historyLimit;

  /// Historique déplié d'emblée (tests, ou écran qui veut le montrer ouvert).
  final bool initiallyExpanded;

  const NotificationsPanel({
    super.key,
    required this.notifications,
    required this.onTap,
    required this.onMarkAllRead,
    this.historyLimit = 50,
    this.initiallyExpanded = false,
  });

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final unread = widget.notifications.where((n) => !n.isRead).toList();
    final allRead = widget.notifications.where((n) => n.isRead).toList();
    if (unread.isEmpty && allRead.isEmpty) return const SizedBox.shrink();

    final read = allRead.take(widget.historyLimit).toList();
    final tronque = allRead.length > read.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              unread.isEmpty
                  ? Icons.notifications_none_outlined
                  : Icons.notifications_active_outlined,
              size: 20,
              color: unread.isEmpty
                  ? AppColors.onSurfaceVariant
                  : AppColors.primary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                'Notifications',
                style: AppTypography.titleLg,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (unread.isNotEmpty) ...[
              Chip(
                label: Text('${unread.length}'),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: TextButton.icon(
                  onPressed: widget.onMarkAllRead,
                  icon: const Icon(Icons.done_all, size: 18),
                  label: const Text(
                    'Tout marquer comme lu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (unread.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              'Aucune nouvelle notification.',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final n in unread)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: NotificationCard(
                key: ValueKey('notif-unread-${n.id}'),
                notification: n,
                onTap: () => widget.onTap(n),
              ),
            ),
        if (read.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('notif-history-toggle'),
              onPressed: () => setState(() => _expanded = !_expanded),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.onSurfaceVariant,
              ),
              icon: Icon(
                _expanded ? Icons.expand_less : Icons.history,
                size: 18,
              ),
              label: Text(
                _expanded
                    ? 'Masquer les notifications lues'
                    : 'Voir les notifications lues (${read.length})',
              ),
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: AppSpacing.xs),
            for (final n in read)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                // Déjà traitée : se distingue par une teinte secondaire
                // (`onSurfaceVariant`, contraste AA garanti par les paliers du
                // thème) et non par une `Opacity` qui faisait passer le texte
                // sous 4,5:1. Reste cliquable.
                child: NotificationCard(
                  key: ValueKey('notif-read-${n.id}'),
                  notification: n,
                  onTap: () => widget.onTap(n),
                ),
              ),
            if (tronque)
              Text(
                'Seules les ${widget.historyLimit} dernières notifications '
                'lues sont affichées.',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
          ],
        ],
      ],
    );
  }
}
