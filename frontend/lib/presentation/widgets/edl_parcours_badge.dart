import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Famille visuelle d'une pastille de parcours (la couleur dépend d'elle).
enum EdlParcoursKind {
  situation,
  aSigner,

  /// Le spectateur a déjà signé le bail ; il reste à attendre l'autre partie.
  enAttente,
  resilie,
  signe,
}

/// Contenu textuel d'une pastille de parcours — pur Dart, testable.
class EdlParcoursInfo {
  final EdlParcoursKind kind;

  /// Libellé court de la pastille (null pour [EdlParcoursKind.situation] :
  /// le libellé vient alors de `SituationEdl.label`).
  final String? label;

  /// Précision (2 lignes max) : QUI doit encore signer.
  final String? subLabel;

  /// Infobulle : libellé COMPLET + précision, jamais tronqués.
  final String? tooltip;

  const EdlParcoursInfo(this.kind, {this.label, this.subLabel, this.tooltip});
}

/// Libellé de la pastille « état des lieux finalisé, pas encore accepté ».
/// Constante partagée : les tests la comparent (un libellé retapé en dur dans
/// un `if` de test rendrait la vérification muette au premier renommage).
const String kLabelEdlASigner = 'État des lieux à signer';

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/'
    '${d.year}';

/// Qui doit encore signer le bail, en toutes lettres (ex. « le bailleur et le
/// locataire »). Null si les deux ont signé.
String? bailSignatairesManquants(EtatDesLieuxModel edl) {
  final proprio = !edl.bailSignedBy('proprietaire');
  final locataire = !edl.bailSignedBy('locataire');
  if (proprio && locataire) return 'le bailleur et le locataire';
  if (proprio) return 'le bailleur';
  if (locataire) return 'le locataire';
  return null;
}

/// Calcule libellé / précision / infobulle de la pastille SITUATION d'un EDL
/// (étapes décrites sur [EdlParcoursBadge]). Séparé du widget pour être testé.
///
/// [viewerRole] (`'locataire'` / `'proprietaire'`, null = vue neutre) : quand le
/// spectateur a DÉJÀ signé le bail et que seule l'autre partie manque, la
/// pastille n'est plus « Bail à signer » (rien à faire pour lui) mais
/// « En attente de la signature du propriétaire / du locataire ».
EdlParcoursInfo edlParcoursInfo(EtatDesLieuxModel edl, {String? viewerRole}) {
  if (edl.situation != SituationEdl.finalise) {
    return const EdlParcoursInfo(EdlParcoursKind.situation);
  }
  if (!edl.locataireAccepte) {
    return const EdlParcoursInfo(
      EdlParcoursKind.aSigner,
      label: kLabelEdlASigner,
      tooltip:
          "État des lieux finalisé — en attente de « Accepter et signer "
          "l'état des lieux » par le locataire",
    );
  }
  if (edl.isBailEligible) {
    if (edl.bailResilie) {
      final fin = edl.bailFinEffective;
      return EdlParcoursInfo(
        EdlParcoursKind.resilie,
        label: 'Bail résilié',
        tooltip: fin != null
            ? 'Bail résilié — fin effective le ${_fmtDate(fin)}'
            : 'Bail résilié',
      );
    }
    final qui = bailSignatairesManquants(edl);
    if (qui != null && viewerRole != null) {
      final jaiSigne = edl.bailSignedBy(viewerRole);
      final autre = viewerRole == 'locataire' ? 'proprietaire' : 'locataire';
      if (jaiSigne && !edl.bailSignedBy(autre)) {
        final partie = viewerRole == 'locataire' ? 'propriétaire' : 'locataire';
        return EdlParcoursInfo(
          EdlParcoursKind.enAttente,
          label: 'En attente de la signature du $partie',
          tooltip: 'Vous avez signé le bail — en attente de la signature '
              'du $partie',
        );
      }
    }
    if (qui != null) {
      return EdlParcoursInfo(
        EdlParcoursKind.aSigner,
        label: 'Bail à signer',
        subLabel: 'par $qui',
        tooltip: 'Bail à signer — état des lieux signé, en attente de la signature de '
            '$qui',
      );
    }
    return const EdlParcoursInfo(
      EdlParcoursKind.signe,
      label: 'Bail signé',
      tooltip: 'Bail signé par les deux parties',
    );
  }
  return const EdlParcoursInfo(EdlParcoursKind.situation);
}

/// Libellé du bouton principal d'une ligne d'EDL **entrée** finalisée, signée
/// par le locataire et éligible au bail (le flux « Générer bail » n'existe plus
/// sous ce nom : l'action est « signer » ou « voir »).
///  - le bailleur n'a pas signé le bail → « Signer le bail » ;
///  - le bailleur a signé (le locataire peut encore manquer) → « Consulter le bail ».
String edlBailActionLabel(EtatDesLieuxModel edl) =>
    bailActionLabelFor(edl, viewerRole: 'proprietaire');

/// Libellé du bouton d'action sur le bail **selon qui regarde** : « Signer le
/// bail » tant que [viewerRole] (`'proprietaire'` / `'locataire'`) n'a pas
/// signé, « Consulter le bail » ensuite (lecture/impression, rien à signer).
/// Un seul vocabulaire dans toute l'app — « Voir le bail », « Signer bail »,
/// « Bail » tout court disaient la même chose de trois façons.
String bailActionLabelFor(
  EtatDesLieuxModel edl, {
  required String viewerRole,
}) => edl.bailSignedBy(viewerRole) ? 'Consulter le bail' : 'Signer le bail';

/// Pastille SITUATION **ciente do parcours** du contrat — partagée par la
/// Vision générale du proprietaire ET la table du locataire. Elle ne montre
/// pas seulement `situation` :
///  1. **En cours / À venir** (EDL pas finalisé) ;
///  2. **« État des lieux à signer »** : finalisé, le locataire n'a pas encore fait
///     « Accepter et signer l'EDL » ;
///  3. **« Bail à signer »** : EDL signé des deux parties, mais le BAIL attend
///     encore une/des signature(s) — le sous-libellé précise QUI (« par le
///     bailleur », « par le locataire », « par le bailleur et le locataire »,
///     sur 2 lignes) et l'infobulle redonne le libellé complet ;
///     — sauf si le spectateur ([viewerRole]) a déjà signé : « En attente de
///     la signature du propriétaire / du locataire » ;
///  4. **« Bail signé »** : les deux signatures du bail sont posées ;
///  5. **« Finalisé »** (EDL non éligible à un bail : sortie, etc.).
class EdlParcoursBadge extends StatelessWidget {
  final EtatDesLieuxModel edl;
  const EdlParcoursBadge({super.key, required this.edl, this.viewerRole});

  /// Rôle de celui qui regarde (voir [edlParcoursInfo]) ; null = vue neutre.
  final String? viewerRole;

  @override
  Widget build(BuildContext context) {
    final info = edlParcoursInfo(edl, viewerRole: viewerRole);
    switch (info.kind) {
      case EdlParcoursKind.situation:
        return _pill(situation: edl.situation);
      case EdlParcoursKind.aSigner:
        return _pill(
          label: info.label,
          subLabel: info.subLabel,
          tooltip: info.tooltip,
          fg: AppColors.onTertiaryFixedVariant,
          bg: AppColors.tertiaryFixed.withValues(alpha: 0.5),
          bordered: true,
        );
      case EdlParcoursKind.enAttente:
        return _pill(
          label: info.label,
          tooltip: info.tooltip,
          fg: AppColors.onSecondaryFixedVariant,
          bg: AppColors.secondaryFixed,
          bordered: true,
        );
      case EdlParcoursKind.resilie:
        return _pill(
          label: info.label,
          tooltip: info.tooltip,
          fg: AppColors.onErrorContainer,
          bg: AppColors.errorContainer,
        );
      case EdlParcoursKind.signe:
        return _pill(
          label: info.label,
          tooltip: info.tooltip,
          fg: AppColors.onSuccessContainer,
          bg: AppColors.successContainer,
        );
    }
  }

  /// Pastille « point + libellé » (+ sous-libellé). Tronque au lieu de
  /// déborder : les colonnes SITUATION sont étroites.
  Widget _pill({
    SituationEdl? situation,
    String? label,
    String? tooltip,
    String? subLabel,
    Color? fg,
    Color? bg,
    bool bordered = false,
  }) {
    final (bgc, fgc) = situation != null
        ? switch (situation) {
            SituationEdl.enCours => (
                AppColors.primaryFixed,
                AppColors.onPrimaryFixedVariant,
              ),
            SituationEdl.aVenir => (
                AppColors.tertiaryFixed,
                AppColors.onTertiaryFixedVariant,
              ),
            SituationEdl.finalise => (
                AppColors.secondaryFixed,
                AppColors.onSecondaryFixedVariant,
              ),
          }
        : (bg!, fg!);
    final text = label ?? situation!.label;

    final pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: bgc,
        borderRadius: AppRadius.borderFull,
        border: bordered
            ? Border.all(color: fgc.withValues(alpha: 0.3))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fgc, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            // 2 lignes max : un libellé comme « Bail à signer » ne doit plus
            // être coupé en « Bail à sign… » dans une colonne étroite (le
            // texte complet est de toute façon dans l'infobulle).
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSm.copyWith(
                color: fgc,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    final content = subLabel == null
        ? pill
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              pill,
              const SizedBox(height: 2),
              Text(
                subLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          );

    return tooltip == null
        ? content
        : Tooltip(message: tooltip, child: content);
  }
}
