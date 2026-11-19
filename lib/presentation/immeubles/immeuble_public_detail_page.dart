import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/datasources/inventaire.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/chambres/chambre_card.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/presentation/messagerie/discussion_page.dart';
import 'package:habitafrance/presentation/widgets/contact_dialog.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/photo_carousel.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';

/// Adresse d'affichage d'un immeuble : « adresse, ville, région », sans
/// répéter ce que l'adresse contient déjà. L'adresse issue de la BAN porte
/// souvent le code postal et la ville (« 12 rue X 14000 Caen ») : y accoler
/// encore la ville donnait « … 14000 Caen, Caen, Normandie ».
String immeubleAdresseComplete({String? address, String? city, String? region}) {
  final parts = <String>[];
  for (final raw in [address, city, region]) {
    final part = raw?.trim() ?? '';
    if (part.isEmpty) continue;
    // Comparaison par mot entier, insensible à la casse : « Caen » est déjà
    // dans « 14000 Caen », mais « Eu » n'est pas « dans » « Rue Neuve ».
    final dejaLa = RegExp(
      '(^|[^\\p{L}])${RegExp.escape(part)}(\$|[^\\p{L}])',
      caseSensitive: false,
      unicode: true,
    );
    if (parts.any(dejaLa.hasMatch)) continue;
    parts.add(part);
  }
  return parts.join(', ');
}

/// Fiche publique d'un immeuble : informations + chambres disponibles.
/// **Vue intégrable** (pas de Scaffold) : s'affiche dans le cadre principal, à
/// droite du menu (voir [onBack]). Le clic sur une chambre ouvre `/chambre`.
class ImmeublePublicDetailView extends StatefulWidget {
  final int immeubleId;

  /// Retour à la liste (rendu dans le même cadre). Si null → Navigator.pop().
  final VoidCallback? onBack;

  /// Ouvre le fil de discussion existant (reçoit l'id de la demande). Si null,
  /// le fil s'ouvre dans une page dédiée.
  final ValueChanged<int>? onOuvrirDiscussion;

  /// « Voir sur la carte » : si fourni, un bouton à côté de « Retour » ramène
  /// à la recherche par carte, centrée sur cet immeuble avec sa fiche ouverte.
  /// Null (ou immeuble sans coordonnées) → bouton absent, pas un bouton mort.
  final VoidCallback? onVoirSurCarte;

  /// Ouvre la fiche d'une chambre de l'immeuble **dans le cadre de l'hôte**.
  /// Si null, repli historique : route `/chambre` (page autonome, hors cadre).
  final ValueChanged<int>? onVoirChambre;

  const ImmeublePublicDetailView({
    super.key,
    required this.immeubleId,
    this.onBack,
    this.onOuvrirDiscussion,
    this.onVoirSurCarte,
    this.onVoirChambre,
  });

  @override
  State<ImmeublePublicDetailView> createState() =>
      _ImmeublePublicDetailViewState();
}

class _ImmeublePublicDetailViewState extends State<ImmeublePublicDetailView> {
  late Future<_Bundle> _future;

  /// Profil courant (pour le bouton « Entrer en contact » — visible au
  /// locataire ; le visiteur non connecté est redirigé vers la connexion).
  UsersClient? _profile;

  /// Fil déjà ouvert avec le propriétaire **au niveau de l'immeuble** (null =
  /// aucun) : le bouton mène alors à la discussion existante au lieu d'être
  /// désactivé — mêmes règles que la fiche chambre.
  int? _demandeId;

  @override
  void initState() {
    super.initState();
    _future = _load();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    if (!AuthService.isLoggedIn) return;
    try {
      final p = await AuthService.loadCurrentProfile();
      if (!mounted) return;
      setState(() => _profile = p);
      await _refreshPending();
    } catch (_) {/* best-effort */}
  }

  Future<void> _refreshPending() async {
    final p = _profile;
    if (p == null || p.resolvedType != UserType.locataire) return;
    try {
      final id = await DemandesContactDatasource.existingDemandeId(
        locataireId: p.id,
        immeubleId: widget.immeubleId,
      );
      if (mounted) setState(() => _demandeId = id);
    } catch (_) {/* best-effort */}
  }

  /// Ouvre le fil existant : dans le cadre si l'hôte sait le faire, sinon en
  /// page dédiée (accueil public).
  void _ouvrirDiscussion(int demandeId) {
    final handler = widget.onOuvrirDiscussion;
    if (handler != null) {
      handler(demandeId);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiscussionPage(demandeId: demandeId),
      ),
    );
  }

  void _contact(ImmeublesModel imm) {
    // Visiteur sans compte : pop-up de connexion (avec « S'inscrire »), puis
    // retour sur la fiche et ouverture du contact.
    if (!AuthService.isLoggedIn) {
      _connecterPuisContacter(imm);
      return;
    }
    _ouvrirContact(imm);
  }

  void _ouvrirContact(ImmeublesModel imm) {
    // Connecté mais pas locataire (propriétaire, admin…) : le contact leur est
    // fermé — on le dit au lieu de ne rien faire.
    final profile = _profile;
    if (profile?.resolvedType != UserType.locataire) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Seuls les comptes locataire peuvent contacter un '
            'propriétaire.'),
      ));
      return;
    }
    showContactDialog(
      context,
      profile: profile!,
      immeubleId: imm.id,
      immeubleName: imm.name,
      onSent: _refreshPending,
      onOuvrirDiscussion: widget.onOuvrirDiscussion,
    );
  }

  /// Limite : le chemin « S'inscrire » passe par une page séparée (puis
  /// confirmation par e-mail) — le retour à l'annonce n'y est pas mémorisé.
  Future<void> _connecterPuisContacter(ImmeublesModel imm) async {
    final ok = await showConnexionDialog(
      context,
      stayOnPage: true,
      message:
          'Connectez-vous ou créez un compte pour contacter le propriétaire.',
    );
    if (!ok || !mounted) return;
    // Recharge profil + fil existant (reconstruit aussi le bouton).
    await _loadProfile();
    if (!mounted) return;
    if (_demandeId != null) {
      _ouvrirDiscussion(_demandeId!);
      return;
    }
    _ouvrirContact(imm);
  }

  @override
  void didUpdateWidget(ImmeublePublicDetailView old) {
    super.didUpdateWidget(old);
    if (old.immeubleId != widget.immeubleId) _future = _load();
  }

  Future<_Bundle> _load() async {
    final immeuble = await ImmeublesDatasource.byId(widget.immeubleId);
    if (immeuble == null) throw Exception('Immeuble introuvable');
    final chambres = (await ChambresDatasource.listByImmeuble(widget.immeubleId))
        .where((c) => c.isActive)
        .toList();
    final ids = chambres.map((c) => c.id).toList();
    final equipMap = await InventaireDatasource.annonceLabelsByChambre(ids);
    final dispoMap = await ChambresDatasource.disponibiliteByIds(ids);
    return _Bundle(
      immeuble: immeuble,
      chambres: chambres,
      equipMap: equipMap,
      dispoMap: dispoMap,
    );
  }

  List<String> _photos(ImmeublesModel imm) {
    final out = <String>[];
    if (imm.mainPhoto != null && imm.mainPhoto!.isNotEmpty) {
      out.add(imm.mainPhoto!);
    }
    for (final p in imm.commonPhotos) {
      if (p.isNotEmpty && !out.contains(p)) out.add(p);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Bundle>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return AppErrorState(
            error: snap.error!,
            title: 'Impossible de charger cet immeuble.',
            onRetry: () {
              final f = _load();
              setState(() {
                _future = f;
              });
            },
          );
        }
        return _content(snap.data!);
      },
    );
  }

  Widget _content(_Bundle b) {
    final imm = b.immeuble;
    final photos = _photos(imm);

    return SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, cns) {
          // ~10% de marge gauche/droite ; la photo prend la majeure partie de
          // la largeur (responsive).
          final hpad = (cns.maxWidth * 0.10).clamp(AppSpacing.lg, 220.0);
          final carouselH = (cns.maxWidth * 0.8 * 9 / 16).clamp(260.0, 520.0);
          return Padding(
            padding: EdgeInsets.symmetric(
                horizontal: hpad, vertical: AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          widget.onBack ?? () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Retour'),
                    ),
                    if (widget.onVoirSurCarte != null && imm.hasCoordinates)
                      AppButton.edit(
                        size: AppButtonSize.compact,
                        icon: Icons.map_outlined,
                        label: 'Voir sur la carte',
                        onPressed: widget.onVoirSurCarte,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),

                // Photo carousel (défilement auto 5 s + zoom plein écran).
                PhotoCarousel(
                  photos: photos,
                  height: carouselH,
                  placeholderIcon: Icons.apartment_outlined,
                ),
                const SizedBox(height: AppSpacing.lg),

                Text(imm.name, style: AppTypography.headlineMd),
                const SizedBox(height: AppSpacing.xs),
                if (imm.city != null || imm.address != null)
                  Row(
                    children: [
                      Icon(Icons.place_outlined,
                          size: 16, color: AppColors.onSurfaceVariant),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          immeubleAdresseComplete(
                            address: imm.address,
                            city: imm.city,
                            region: imm.region,
                          ),
                          style: AppTypography.bodyMd
                              .copyWith(color: AppColors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                // « à partir de X € / mois » : plus petit loyer des chambres
                // proposées ; à défaut, le loyer de l'immeuble (bail location).
                if (b.aPartirDe != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    loyerAPartirDeLabel(b.aPartirDe)!,
                    style: AppTypography.dataMd.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (imm.type != null) _Pill(label: imm.type!.typeName),
                    if (imm.totalM2 != null)
                      _Pill(label: '${imm.totalM2!.toStringAsFixed(0)} m²'),
                    if (imm.bailLocation) const _Pill(label: 'Location'),
                    if (imm.bailIndividuel) const _Pill(label: 'Colocation'),
                    if (imm.locationMeuble == true)
                      const _Pill(label: 'Meublé')
                    else if (imm.locationMeuble == false)
                      const _Pill(label: 'Non meublé'),
                  ],
                ),
                if (imm.description != null &&
                    imm.description!.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(imm.description!, style: AppTypography.bodyMd),
                ],

                // Entrer en contact — locataire connecté, ou visiteur (→ login).
                if (_profile?.resolvedType == UserType.locataire ||
                    !AuthService.isLoggedIn) ...[
                  const SizedBox(height: AppSpacing.lg),
                  if (_demandeId != null)
                    FilledButton.icon(
                      onPressed: () => _ouvrirDiscussion(_demandeId!),
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Discuter avec le propriétaire'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: () => _contact(imm),
                      icon: const Icon(Icons.contact_mail_outlined),
                      label: const Text('Entrer en contact'),
                    ),
                ],

                const SizedBox(height: AppSpacing.xl),
                // Les chambres louées restent listées (avec leur date de
                // libération) : le titre compte donc TOUTES les chambres et
                // précise combien sont libres.
                Text(
                  chambresSectionTitle(
                    b.chambres.length,
                    b.chambres
                        .where(
                          (c) => chambreEstDisponible(b.dispoMap[c.id], c),
                        )
                        .length,
                  ),
                  style: AppTypography.titleLg,
                ),
                const SizedBox(height: AppSpacing.md),
                if (b.chambres.isEmpty)
                  Text('Aucune chambre pour le moment.',
                      style: AppTypography.bodyMd
                          .copyWith(color: AppColors.onSurfaceVariant))
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 380,
                      crossAxisSpacing: AppSpacing.md,
                      mainAxisSpacing: AppSpacing.md,
                      mainAxisExtent: 480,
                    ),
                    itemCount: b.chambres.length,
                    itemBuilder: (context, i) {
                      final c = b.chambres[i];
                      return ChambreCard(
                        chambre: c,
                        equipementLabels: b.equipMap[c.id] ?? const [],
                        disponibilite: b.dispoMap[c.id],
                        onTap: () {
                          final voir = widget.onVoirChambre;
                          if (voir != null) {
                            voir(c.id);
                          } else {
                            Navigator.of(context)
                                .pushNamed('/chambre', arguments: c.id);
                          }
                        },
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Bundle {
  final ImmeublesModel immeuble;
  final List<ChambreModel> chambres;
  final Map<int, List<String>> equipMap;
  final Map<int, ChambreDisponibiliteModel> dispoMap;

  /// Loyer d'appel de l'immeuble : le plus petit loyer positif parmi ses
  /// chambres, sinon le loyer propre de l'immeuble. Null = aucun connu.
  double? get aPartirDe =>
      loyerMinimum(chambres) ?? (hasLoyer(immeuble.prixLoyer) ? immeuble.prixLoyer : null);

  const _Bundle({
    required this.immeuble,
    required this.chambres,
    required this.equipMap,
    required this.dispoMap,
  });
}

class _Pill extends StatelessWidget {
  final String label;
  const _Pill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.primaryFixed,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(label,
          style: AppTypography.labelSm
              .copyWith(color: AppColors.onPrimaryFixedVariant)),
    );
  }
}
