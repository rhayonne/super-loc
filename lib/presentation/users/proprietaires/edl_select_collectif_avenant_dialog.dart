import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Dialogue de sélection du contrat à amender (avenant).
///
/// Reçoit la liste des [AmendableCollectif] (contrats bail individuel finalisés
/// ayant encore des chambres libres). Pour chacun, affiche l'immeuble, les
/// **locataires actuels** (EDLs individuels) et le nombre de chambres libres.
/// Retourne l'option choisie (ou null si annulé).
Future<AmendableCollectif?> showSelectCollectifAvenantDialog(
  BuildContext context,
  List<AmendableCollectif> options,
) {
  final dateFmt = DateFormat('dd/MM/yyyy');
  return showDialog<AmendableCollectif>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Text('Avenant — choisir le contrat',
                  style: AppTypography.titleLg),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: options.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final o = options[i];
                  final c = o.collectif;

                  // Nomes dos locataires actuels (EDLs privatifs).
                  final noms = o.privatifs
                      .map((p) =>
                          p.locataireNom ??
                          p.chambreNom ??
                          'Locataire')
                      .toList();
                  final locatairesLabel = noms.isEmpty
                      ? 'Aucun locataire'
                      : noms.join(' · ');

                  final firstSigned = o.firstSignedDate != null
                      ? '1er contrat : ${dateFmt.format(o.firstSignedDate!)}'
                      : null;

                  return InkWell(
                    onTap: () => Navigator.pop(ctx, o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.apartment_outlined,
                              color: AppColors.onSurfaceVariant),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.immeubleNom ?? 'Immeuble',
                                  style: AppTypography.bodyMd
                                      .copyWith(fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  locatairesLabel,
                                  style: AppTypography.labelSm.copyWith(
                                    color: AppColors.onSurfaceVariant,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (firstSigned != null) ...[
                                  const SizedBox(height: 1),
                                  Text(
                                    firstSigned,
                                    style: AppTypography.labelSm.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primaryFixed,
                              borderRadius: AppRadius.borderFull,
                            ),
                            child: Text(
                              c.typeBail == 'location'
                                  ? 'Location'
                                  : '${o.freeChambres.length} libre'
                                      '${o.freeChambres.length > 1 ? 's' : ''}',
                              style: AppTypography.labelSm.copyWith(
                                color: AppColors.onPrimaryFixedVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right,
                              color: AppColors.onSurfaceVariant),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annuler'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
