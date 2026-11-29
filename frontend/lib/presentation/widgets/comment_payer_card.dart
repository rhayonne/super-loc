import 'package:flutter/services.dart';
import 'package:habitafrance/data/models/bail_paiement.dart';
import 'package:habitafrance/data/models/payment_methods.dart';
import 'package:habitafrance/theme/app_accordion.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Copie [value] dans le presse-papiers ; si la plateforme le refuse (contexte
/// non sécurisé sur le web, permission…), **repli** : une boîte de dialogue avec
/// le texte sélectionnable, pour que l'utilisateur puisse le copier à la main.
Future<void> copyWithFallback(
  BuildContext context,
  String label,
  String value,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await Clipboard.setData(ClipboardData(text: value));
    messenger?.showSnackBar(SnackBar(content: Text('$label copié')));
  } catch (_) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: SelectableText(value),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}

/// Carte « Comment payer ? » de l'espace Finances du locataire : à qui et
/// comment payer (titulaire, IBAN, BIC, Wero/PayPal), une **référence de
/// virement** suggérée (loyer et dépôt de garantie) et l'échéance du dépôt.
///
/// Un bloc par bail ([infos]). Les coordonnées viennent de la RPC
/// `bailleur_payment_methods` (la table reste propriétaire seul) ; `methods`
/// nul = le bailleur n'a rien renseigné → message clair, jamais d'écran vide.
/// [onCopy] est injectable (tests) ; par défaut [copyWithFallback].
class CommentPayerCard extends StatelessWidget {
  final List<BailPaiementInfo> infos;
  final Future<void> Function(BuildContext context, String label, String value)?
  onCopy;

  const CommentPayerCard({super.key, required this.infos, this.onCopy});

  @override
  Widget build(BuildContext context) {
    if (infos.isEmpty) return const SizedBox.shrink();
    return AppAccordion(
      title: 'Comment payer ?',
      subtitle: 'Coordonnées de votre bailleur et référence de virement',
      icon: Icons.account_balance_outlined,
      initiallyExpanded: true,
      children: [
        for (var i = 0; i < infos.length; i++) ...[
          if (i > 0) const Divider(height: AppSpacing.xl),
          _BailBlock(info: infos[i], onCopy: onCopy ?? copyWithFallback),
        ],
      ],
    );
  }
}

class _BailBlock extends StatelessWidget {
  final BailPaiementInfo info;
  final Future<void> Function(BuildContext, String, String) onCopy;

  const _BailBlock({required this.info, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final pm = info.methods;
    final iban = pm?.iban?.trim();
    final bic = pm?.bic?.trim();
    final titulaire = pm?.titulaireCompte?.trim();
    final wero = (pm?.weroActif ?? false) ? pm?.telephoneWero?.trim() : null;
    final paypal = (pm?.paypalActif ?? false) ? pm?.emailPaypal?.trim() : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                info.bien.isEmpty ? 'Votre bail' : info.bien,
                style: AppTypography.bodyLg.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              info.signe
                  ? 'Bail signé'
                  : (info.locataireASigne
                      ? 'En attente de la signature du propriétaire'
                      : 'Bail à signer'),
              style: AppTypography.labelSm.copyWith(
                color: info.signe ? AppColors.success : AppColors.secondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (pm == null || pm.estVide)
          Text(
            "Votre bailleur n'a pas encore renseigné ses coordonnées de "
            'paiement : contactez-le.',
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          )
        else ...[
          if (titulaire != null && titulaire.isNotEmpty)
            _CopyRow(
              label: 'Titulaire',
              value: titulaire,
              onCopy: onCopy,
            ),
          if (iban != null && iban.isNotEmpty)
            _CopyRow(
              label: 'IBAN',
              value: PaymentMethods.formaterIban(iban),
              copyValue: PaymentMethods.normaliserIban(iban),
              onCopy: onCopy,
            ),
          if (bic != null && bic.isNotEmpty)
            _CopyRow(label: 'BIC', value: bic.toUpperCase(), onCopy: onCopy),
          if (wero != null && wero.isNotEmpty)
            _CopyRow(label: 'Wero', value: wero, onCopy: onCopy),
          if (paypal != null && paypal.isNotEmpty)
            _CopyRow(label: 'PayPal', value: paypal, onCopy: onCopy),
          if (iban != null && iban.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _CopyRow(
              label: 'Référence du loyer',
              value: info.refLoyer,
              onCopy: onCopy,
            ),
            _CopyRow(
              label: 'Référence du dépôt',
              value: info.refDepot,
              onCopy: onCopy,
            ),
          ],
        ],
        const SizedBox(height: AppSpacing.sm),
        Text(
          info.echeanceDepot,
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _CopyRow extends StatelessWidget {
  final String label;
  final String value;

  /// Valeur réellement copiée (ex. IBAN sans espaces) ; par défaut [value].
  final String? copyValue;
  final Future<void> Function(BuildContext, String, String) onCopy;

  const _CopyRow({
    required this.label,
    required this.value,
    required this.onCopy,
    this.copyValue,
  });

  @override
  Widget build(BuildContext context) {
    final labelText = Text(
      label,
      style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant),
    );
    final valueText = Expanded(
      child: SelectableText(value, style: AppTypography.bodyMd),
    );
    final copyButton = TextButton.icon(
      onPressed: () => onCopy(context, label, copyValue ?? value),
      icon: const Icon(Icons.copy_outlined, size: 16),
      label: const Text('Copier'),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      // Décision sur la largeur réelle : étroit → libellé au-dessus de la valeur.
      child: LayoutBuilder(
        builder: (ctx, c) => c.maxWidth < 440
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelText,
                  Row(children: [valueText, copyButton]),
                ],
              )
            : Row(
                children: [
                  SizedBox(width: 140, child: labelText),
                  valueText,
                  copyButton,
                ],
              ),
      ),
    );
  }
}
