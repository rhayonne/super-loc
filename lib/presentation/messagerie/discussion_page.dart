import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/models/demande_contact.dart';
import 'package:habitafrance/data/models/profile_card_data.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/widgets/conversation_view.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Fil de discussion **en page autonome** — simple coquille (`Scaffold`) autour
/// de [DiscussionView], pour les seuls contextes qui n'ont **aucun cadre** où
/// l'afficher (route `/chambre` ouverte directement).
///
/// Partout où un cadre existe (accueil, espace locataire, espace propriétaire),
/// le fil s'ouvre DANS le cadre : `MessagerieView.initialDemandeId` dans les
/// espaces connectés, [DiscussionView] sur l'accueil — règle du projet : une
/// fiche ne remplace jamais la navigation latérale.
///
/// Pas d'`AppBar` Material : la barre de titre est l'[AppTopBar] de la vue, et
/// **l'unique flèche de retour** est celle de l'en-tête du fil (une `AppBar`
/// en ajoutait une seconde, juste au-dessus).
class DiscussionPage extends StatelessWidget {
  final int demandeId;
  const DiscussionPage({super.key, required this.demandeId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: DiscussionView(
          demandeId: demandeId,
          onClose: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

/// Le fil d'UNE demande, en **vue intégrable** (ni `Scaffold` ni `AppBar`) :
/// barre de titre standard + [ConversationView]. Se pose dans n'importe quel
/// cadre ; [onClose] est la seule flèche de retour (celle de l'en-tête du fil).
class DiscussionView extends StatefulWidget {
  final int demandeId;

  /// Retour à l'écran d'où l'on vient (fiche d'annonce, page précédente…).
  final VoidCallback onClose;

  const DiscussionView({
    super.key,
    required this.demandeId,
    required this.onClose,
  });

  @override
  State<DiscussionView> createState() => _DiscussionViewState();
}

/// Ce que la page a besoin de charger : la demande **et** la fiche de son
/// interlocuteur (deux appels, car l'identité de l'autre partie passe par une
/// RPC filtrante et non plus par un embed).
typedef _Fil = ({DemandeContactModel? demande, ProfileCardData? interlocuteur});

class _DiscussionViewState extends State<DiscussionView> {
  late Future<_Fil> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Fil> _load() async {
    final demande = await DemandesContactDatasource.byId(widget.demandeId);
    if (demande == null) return (demande: null, interlocuteur: null);
    final profils = await DemandesContactDatasource.counterpartProfiles(
      [widget.demandeId],
      refresh: true,
    );
    return (demande: demande, interlocuteur: profils[widget.demandeId]);
  }

  void _reload() {
    final f = _load();
    setState(() {
      _future = f;
    });
  }

  @override
  void didUpdateWidget(DiscussionView old) {
    super.didUpdateWidget(old);
    if (old.demandeId != widget.demandeId) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppTopBar(title: 'Discussion'),
        Expanded(
          child: FutureBuilder<_Fil>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError || snap.data?.demande == null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snap.hasError
                              ? userMessage(snap.error!)
                              : 'Cette discussion est introuvable.',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMd.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppButton.primary(
                          icon: Icons.refresh,
                          label: 'Réessayer',
                          onPressed: _reload,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        // Sans fil affiché, l'en-tête (et sa flèche) n'existe
                        // pas : il faut une autre sortie.
                        AppButton.cancel(
                          icon: Icons.arrow_back,
                          label: 'Retour',
                          onPressed: widget.onClose,
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ConversationView(
                demande: snap.data!.demande!,
                interlocuteur: snap.data!.interlocuteur,
                onClose: widget.onClose,
              );
            },
          ),
        ),
      ],
    );
  }
}
