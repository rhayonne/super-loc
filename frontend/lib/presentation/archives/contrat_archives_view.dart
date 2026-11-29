import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/contrat_archives.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/models/contrat_archive.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_preview_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_pdf_preview_page.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';

/// Liste **en lecture seule** des contrats archivés (F11), pour les deux
/// profils : le locataire voit ses contrats passés, le propriétaire ceux de
/// ses locataires (la RLS décide — cette vue n'ajoute aucun droit).
///
/// Les PDF sont régénérés à la demande depuis des EDL **gelés en base** : le
/// contenu est donc identique à l'archive. Chaque aperçu porte le bandeau
/// « Archive — document figé ».
class ContratArchivesView extends StatefulWidget {
  /// Source des archives (injectable pour les tests).
  final Future<List<ContratArchive>> Function()? loader;

  /// Id de l'utilisateur courant (injectable pour les tests).
  final String? currentUserId;

  const ContratArchivesView({super.key, this.loader, this.currentUserId});

  @override
  State<ContratArchivesView> createState() => _ContratArchivesViewState();
}

class _ContratArchivesViewState extends State<ContratArchivesView> {
  late Future<List<ContratArchive>> _future;

  String? get _uid => widget.currentUserId ?? AuthService.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _future = (widget.loader ?? ContratArchivesDatasource.listMine)();
  }

  void _reload() {
    final f = (widget.loader ?? ContratArchivesDatasource.listMine)();
    setState(() {
      _future = f;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ContratArchive>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return AppErrorState(error: snap.error!, onRetry: _reload);
        }
        final list = snap.data ?? const <ContratArchive>[];
        if (list.isEmpty) return const _EmptyArchives();
        return ListView.separated(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
          itemBuilder: (_, i) =>
              ArchiveCard(archive: list[i], isProprietaire: list[i].proprietaireId == _uid),
        );
      },
    );
  }
}

class _EmptyArchives extends StatelessWidget {
  const _EmptyArchives();

  @override
  Widget build(BuildContext context) {
    return const AppEmptyState(
      icon: Icons.inventory_2_outlined,
      title: 'Aucun contrat archivé',
      message: 'Un contrat est archivé, en lecture seule, dès que l\'état des '
          'lieux de sortie est finalisé.',
    );
  }
}

/// Carte d'un contrat archivé : résumé + boutons « Document ».
class ArchiveCard extends StatelessWidget {
  final ContratArchive archive;
  final bool isProprietaire;

  /// Remplacé dans les tests pour ne pas ouvrir de PDF.
  final void Function(ArchiveDocument doc)? onOpen;

  const ArchiveCard({
    super.key,
    required this.archive,
    required this.isProprietaire,
    this.onOpen,
  });

  static final _fmt = DateFormat('dd/MM/yyyy');
  String _d(DateTime? d) => d == null ? '—' : _fmt.format(d);

  Future<void> _open(BuildContext context, ArchiveDocument doc) async {
    if (onOpen != null) return onOpen!(doc);
    final role = isProprietaire ? 'proprietaire' : 'locataire';
    try {
      final Widget page;
      switch (doc) {
        case ArchiveDocument.bail:
          final edl = await EtatDesLieuxDatasource.findById(archive.edlEntreeId!);
          if (edl == null) throw Exception('Bail introuvable');
          page = BailPdfPreviewPage(edl: edl, role: role, readOnly: true);
        case ArchiveDocument.edlEntree:
          page = _edlPage(archive.edlEntreeId!, archive.collectifEntreeId);
        case ArchiveDocument.edlSortie:
          page = _edlPage(archive.edlSortieId, archive.collectifSortieId);
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ArchiveDocumentFrame(child: page)),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible d\'ouvrir le document. ${userMessage(e)}')),
      );
    }
  }

  Widget _edlPage(int privatifOuCommun, int? collectif) => archive.isIndividuel &&
          collectif != null
      ? EdlPdfPreviewPage.individuel(
          collectifId: collectif, privatifId: privatifOuCommun)
      : EdlPdfPreviewPage.collectif(edlId: privatifOuCommun);

  @override
  Widget build(BuildContext context) {
    final autres = isProprietaire
        ? archive.preneursNoms
        : [if (archive.proprietaireNom != null) archive.proprietaireNom!];
    final loyer = archive.loyer;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(archive.lieuLabel, style: AppTypography.titleLs),
                const ArchiveBadge(),
              ],
            ),
            if (archive.adresse != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(archive.adresse!,
                  style: AppTypography.labelMd
                      .copyWith(color: AppColors.onSurfaceVariant)),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Du ${_d(archive.debutBail ?? archive.dateEntree)} au '
              '${_d(archive.dateSortie)}'
              '${loyer != null ? ' · Loyer ${loyer.toStringAsFixed(2)} €' : ''}'
              '${archive.depotGarantieMois != null ? ' · Dépôt ${archive.depotGarantieMois} mois' : ''}',
              style: AppTypography.bodyMd,
            ),
            if (autres.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  '${isProprietaire ? 'Locataire' : 'Bailleur'} : ${autres.join(', ')}'
                  '${archive.garantsCount > 0 ? ' · ${archive.garantsCount} garant(s)' : ''}',
                  style: AppTypography.labelMd
                      .copyWith(color: AppColors.onSurfaceVariant),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text('Archivé le ${_d(archive.archivedAt.toLocal())}',
                  style: AppTypography.labelSm
                      .copyWith(color: AppColors.onSurfaceVariant)),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (archive.edlEntreeId != null && archive.bailSigne)
                  DocumentPdfButton(
                    label: 'Bail',
                    onPressed: () => _open(context, ArchiveDocument.bail),
                  ),
                if (archive.edlEntreeId != null)
                  DocumentPdfButton(
                    label: 'EDL d\'entrée',
                    onPressed: () => _open(context, ArchiveDocument.edlEntree),
                  ),
                DocumentPdfButton(
                  label: 'EDL de sortie',
                  onPressed: () => _open(context, ArchiveDocument.edlSortie),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum ArchiveDocument { bail, edlEntree, edlSortie }

/// Selo « Archive — non modifiable ».
class ArchiveBadge extends StatelessWidget {
  const ArchiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline,
              size: 14, color: AppColors.onSecondaryContainer),
          const SizedBox(width: AppSpacing.xs),
          Text('Archive — non modifiable',
              style: AppTypography.labelSm
                  .copyWith(color: AppColors.onSecondaryContainer)),
        ],
      ),
    );
  }
}

/// Enveloppe un aperçu PDF avec le bandeau « Archive — document figé ».
class ArchiveDocumentFrame extends StatelessWidget {
  final Widget child;
  const ArchiveDocumentFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: AppColors.secondaryContainer,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(Icons.lock_outline,
                      size: 16, color: AppColors.onSecondaryContainer),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Archive — document figé (contrat archivé, lecture seule)',
                      style: AppTypography.labelMd
                          .copyWith(color: AppColors.onSecondaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
