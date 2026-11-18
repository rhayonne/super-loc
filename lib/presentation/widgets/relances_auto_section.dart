import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/proprietaire_settings.dart';
import 'package:habitafrance/data/models/proprietaire_settings.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Section **« Relances automatiques »** de « Mon Profil » (propriétaire).
///
/// Un seul interrupteur, **activé par défaut** : l'application rappelle les
/// échéances au locataire et passe « en retard » celles qui sont dépassées.
/// Le propriétaire peut le couper — dans ce cas rien n'est envoyé ni marqué
/// automatiquement (le marquage manuel reste possible dans Finances).
///
/// Le changement est enregistré **immédiatement** ; en cas d'échec
/// l'interrupteur revient à sa position réelle et l'erreur est affichée — un
/// réglage ne doit jamais paraître appliqué alors qu'il ne l'est pas.
///
/// [load] / [save] sont injectables pour les tests (défaut : la base).
class RelancesAutoSection extends StatefulWidget {
  final Future<ProprietaireSettings> Function()? load;
  final Future<ProprietaireSettings> Function(bool value)? save;

  const RelancesAutoSection({super.key, this.load, this.save});

  @override
  State<RelancesAutoSection> createState() => _RelancesAutoSectionState();
}

class _RelancesAutoSectionState extends State<RelancesAutoSection> {
  /// `null` tant que le réglage n'est pas lu (interrupteur figé).
  bool? _value;
  bool _saving = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadFailed = false);
    try {
      final s = await (widget.load ?? ProprietaireSettingsDatasource.getMine)();
      if (!mounted) return;
      setState(() => _value = s.relancesAuto);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadFailed = true);
    }
  }

  Future<void> _toggle(bool value) async {
    final previous = _value;
    setState(() {
      _value = value;
      _saving = true;
    });
    try {
      final saved = await (widget.save ??
          ProprietaireSettingsDatasource.setRelancesAuto)(value);
      if (!mounted) return;
      setState(() => _value = saved.relancesAuto);
    } catch (_) {
      if (!mounted) return;
      setState(() => _value = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Impossible d\'enregistrer ce réglage. Vérifiez votre connexion '
            'et réessayez.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _value ?? true;
    final muted =
        AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Relances automatiques', style: AppTypography.titleLg),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'L\'application suit vos échéances à votre place. Vous pouvez '
          'désactiver ce suivi à tout moment.',
          style: muted,
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLowest,
            borderRadius: AppRadius.borderMd,
            border: Border.all(color: AppColors.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(
                on
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                size: 18,
                color: on ? AppColors.primary : AppColors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Relancer automatiquement mes locataires',
                      style: AppTypography.bodyMd,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _loadFailed
                          ? 'Réglage indisponible pour le moment.'
                          : _value == null
                              ? 'Chargement…'
                              : on
                                  ? 'Activé'
                                  : 'Désactivé — rien n\'est envoyé',
                      style: AppTypography.labelSm
                          .copyWith(color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (_loadFailed)
                TextButton(onPressed: _load, child: const Text('Réessayer'))
              else if (_saving)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Semantics(
                  label: 'Relances automatiques des loyers en retard',
                  toggled: on,
                  child: Switch(
                    value: on,
                    onChanged: _value == null ? null : _toggle,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow,
            borderRadius: AppRadius.borderMd,
            border: Border(
              left: BorderSide(color: AppColors.primary, width: 3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Quand ce réglage est activé :',
                  style: AppTypography.labelMd),
              const SizedBox(height: AppSpacing.xs),
              for (final line in const [
                '3 jours avant une échéance, votre locataire reçoit un rappel.',
                'Une échéance dépassée et non soldée passe « en retard » : '
                    'votre locataire et vous êtes prévenus.',
                'Tant qu\'elle reste impayée, votre locataire est relancé au '
                    'plus une fois tous les 7 jours.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text('•  $line',
                      style: AppTypography.labelSm
                          .copyWith(color: AppColors.onSurfaceVariant)),
                ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Ces messages sont des notifications dans l\'application. '
                'Désactivé, plus rien n\'est envoyé ni marqué automatiquement : '
                'vous pouvez toujours marquer une échéance « en retard » '
                'vous-même dans Finances.',
                style: AppTypography.labelSm
                    .copyWith(color: AppColors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
