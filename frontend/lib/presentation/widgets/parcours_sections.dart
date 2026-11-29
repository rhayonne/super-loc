import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/datasources/recettes.dart';
import 'package:habitafrance/data/datasources/visites.dart';
import 'package:habitafrance/data/models/demande_contact.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/models/visite.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/data/post_signature_guide.dart';
import 'package:habitafrance/presentation/widgets/parcours_stepper.dart';
import 'package:habitafrance/presentation/widgets/prochaines_etapes_card.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Destinations cliquables de la frise d'une ligne.
Map<ParcoursEtape, VoidCallback> _etapeTaps(
  ParcoursRow row,
  ValueChanged<ParcoursAction> onAction,
) {
  if (row.edl == null) {
    // Ligne « demande de contact » : seule l'étape Contact a une destination.
    return {
      if (row.resume.action.kind != ParcoursActionKind.none)
        ParcoursEtape.contact: () => onAction(row.resume.action),
    };
  }
  return {
    ParcoursEtape.edlEntree: () => onAction(ParcoursAction.openEdl),
    ParcoursEtape.bail: () => onAction(ParcoursAction.openEdl),
    if (row.resume.etatDe(ParcoursEtape.echeances) == EtapeEtat.fait)
      ParcoursEtape.echeances: () => onAction(ParcoursAction.openFinances),
  };
}

Widget _enTete(String titre, String sousTitre) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Row(
      children: [
        Icon(Icons.route_outlined, size: 20, color: AppColors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(titre, style: AppTypography.titleLg)),
      ],
    ),
    const SizedBox(height: 2),
    Text(
      sousTitre,
      style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant),
    ),
    const SizedBox(height: AppSpacing.md),
  ],
);

// ═════════════════════════════════════════════════════════════════════════════
// Locataire — « Mon parcours » + « Prochaines étapes » (Tableau de bord)
// ═════════════════════════════════════════════════════════════════════════════

/// Données lues par [LocataireParcoursSection].
class LocataireParcoursData {
  final List<EtatDesLieuxModel> edls;
  final List<DemandeContactModel> demandes;
  final List<RecetteModel> recettes;

  /// Les recettes ont été lues avec succès (sinon l'étape Échéances est
  /// inconnue : on n'affiche pas de faux « bloqué »).
  final bool recettesConnues;

  const LocataireParcoursData({
    this.edls = const [],
    this.demandes = const [],
    this.recettes = const [],
    this.recettesConnues = true,
  });
}

/// Lecture best-effort : `null` en cas d'échec (l'appelant sait alors que la
/// donnée est INCONNUE, ce qui n'est pas la même chose que « vide »).
Future<T?> _tryRead<T>(Future<T> f) async {
  try {
    return await f;
  } catch (_) {
    return null;
  }
}

String? _currentUid() {
  try {
    return AuthService.currentUser?.id;
  } catch (_) {
    return null;
  }
}

/// Section du Tableau de bord du **locataire** : la frise de SON contrat (et
/// de ses demandes de contact en cours) avec la prochaine étape, puis le guide
/// « Prochaines étapes » une fois le bail signé.
///
/// Auto-chargeante (lectures déjà en cache : EDL, demandes, recettes du
/// locataire) pour ne pas alourdir la page hôte. Se recharge quand la clé du
/// widget change (l'hôte la lie à son propre rafraîchissement).
class LocataireParcoursSection extends StatefulWidget {
  final ValueChanged<ParcoursAction> onAction;

  /// Remplace les lectures réseau (tests).
  final Future<LocataireParcoursData> Function()? loader;
  final DateTime? now;

  const LocataireParcoursSection({
    super.key,
    required this.onAction,
    this.loader,
    this.now,
  });

  @override
  State<LocataireParcoursSection> createState() =>
      _LocataireParcoursSectionState();
}

class _LocataireParcoursSectionState extends State<LocataireParcoursSection> {
  LocataireParcoursData? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<LocataireParcoursData> _fetch() async {
    final uid = _currentUid();
    if (uid == null) return const LocataireParcoursData();
    final r = await Future.wait([
      _tryRead(EtatDesLieuxDatasource.listForLocataire(uid)),
      _tryRead(DemandesContactDatasource.listByLocataire()),
      _tryRead(RecettesDatasource.listByLocataire(uid)),
    ]);
    final recettes = r[2] as List<RecetteModel>?;
    return LocataireParcoursData(
      edls: (r[0] as List<EtatDesLieuxModel>?) ?? const [],
      demandes: (r[1] as List<DemandeContactModel>?) ?? const [],
      recettes: recettes ?? const [],
      recettesConnues: recettes != null,
    );
  }

  Future<void> _load() async {
    final d = await (widget.loader ?? _fetch)();
    if (mounted) setState(() => _data = d);
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    final now = widget.now;

    final rows = [
      ...buildContratRows(
        viewerRole: kRoleLocataire,
        edls: d.edls,
        recettes: d.recettes,
        echeancesConnues: d.recettesConnues,
        now: now,
      ),
      ...buildDemandeRowsLocataire(
        demandes: d.demandes,
        edls: d.edls,
        now: now,
      ),
    ];
    // Guide : seulement si les recettes sont connues (sinon le dépôt / la
    // quittance seraient omis à tort) ; bail récent d'abord, périmés écartés.
    final guides = d.recettesConnues
        ? guideCandidates(
            edls: d.edls,
            recettes: d.recettes,
            viewerRole: kRoleLocataire,
            now: now ?? DateTime.now(),
          )
        : const <EtatDesLieuxModel>[];

    if (rows.isEmpty && guides.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows.isNotEmpty) ...[
            _enTete(
              'Mon parcours',
              'Du contact au bail : où vous en êtes et la prochaine étape.',
            ),
            for (final row in rows) ...[
              ParcoursRowCard(
                titre: null,
                lieu: row.lieu,
                resume: row.resume,
                onEtapeTap: _etapeTaps(row, widget.onAction),
                onAction: row.resume.action.kind == ParcoursActionKind.none
                    ? null
                    : () => widget.onAction(row.resume.action),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
          if (guides.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            // Un seul guide : celui du bail signé le plus récent.
            ProchainesEtapesCard(
              key: ValueKey('guide-loc-${guides.first.id}'),
              edl: guides.first,
              recettes: d.recettes,
              viewerRole: kRoleLocataire,
              contexte: guides.first.lieuLabel,
              now: now,
            ),
          ],
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Propriétaire — « Parcours des locataires » + « Suivi » (Vue générale)
// ═════════════════════════════════════════════════════════════════════════════

/// Données complémentaires lues par [ParcoursLocatairesSection].
class ProprietaireParcoursData {
  final List<RecetteModel> recettes;

  /// Date de la dernière visite par id de locataire.
  final Map<String, DateTime> visites;

  /// Voir [LocataireParcoursData.recettesConnues].
  final bool recettesConnues;

  const ProprietaireParcoursData({
    this.recettes = const [],
    this.visites = const {},
    this.recettesConnues = true,
  });
}

/// Section de la Vue générale du **propriétaire** : une ligne par contrat en
/// cours (frise compacte + prochaine étape), puis le suivi post-signature.
///
/// Les EDL sont ceux que la page hôte a DÉJÀ chargés ([edls]) ; la section ne
/// lit en plus que les recettes et les visites du propriétaire (deux lectures
/// en cache, chacune protégée : une panne n'efface jamais la section).
class ParcoursLocatairesSection extends StatefulWidget {
  final List<EtatDesLieuxModel> edls;
  final ValueChanged<ParcoursAction> onAction;

  /// Nombre max de lignes affichées (le reste est résumé par « + N autres »).
  final int maxRows;

  /// Nombre max de cartes « Suivi ».
  final int maxSuivi;

  /// Propriétaire connecté. Les EDL d'une **entreprise** incluent ceux de ses
  /// collègues, dont les recettes ne sont pas lisibles ici (RLS) : seuls les
  /// contrats de [ownerId] sont suivis (défaut : l'utilisateur courant).
  final String? ownerId;

  /// Remplace les lectures réseau (tests).
  final Future<ProprietaireParcoursData> Function()? loader;
  final DateTime? now;

  const ParcoursLocatairesSection({
    super.key,
    required this.edls,
    required this.onAction,
    this.maxRows = 6,
    this.maxSuivi = 3,
    this.ownerId,
    this.loader,
    this.now,
  });

  @override
  State<ParcoursLocatairesSection> createState() =>
      _ParcoursLocatairesSectionState();
}

class _ParcoursLocatairesSectionState extends State<ParcoursLocatairesSection> {
  // Tant que les recettes ne sont pas lues, l'étape Échéances est INCONNUE
  // (sinon un bail signé clignoterait « bloqué » au premier rendu).
  ProprietaireParcoursData _data = const ProprietaireParcoursData(
    recettesConnues: false,
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ParcoursLocatairesSection old) {
    super.didUpdateWidget(old);
    // La page hôte a rechargé ses EDL : on relit recettes/visites.
    if (!identical(old.edls, widget.edls)) _load();
  }

  Future<ProprietaireParcoursData> _fetch() async {
    final uid = widget.ownerId ?? _currentUid();
    if (uid == null) return const ProprietaireParcoursData();
    final recettes = await _tryRead(
      RecettesDatasource.listByOwner(uid, refresh: true),
    );
    final visites = await _tryRead(VisitesDatasource.listByOwner());
    final map = <String, DateTime>{};
    for (final v in visites ?? const <VisiteModel>[]) {
      final id = v.locataireId;
      if (id == null) continue;
      final prev = map[id];
      if (prev == null || v.debut.isAfter(prev)) map[id] = v.debut;
    }
    return ProprietaireParcoursData(
      recettes: recettes ?? const [],
      visites: map,
      recettesConnues: recettes != null,
    );
  }

  Future<void> _load() async {
    final d = await (widget.loader ?? _fetch)();
    if (mounted) setState(() => _data = d);
  }

  @override
  Widget build(BuildContext context) {
    // Seulement MES contrats : un collègue d'entreprise a ses propres recettes
    // (invisibles ici) — ses baux signés sortiraient à tort « bloqués ».
    final uid = widget.ownerId ?? _currentUid();
    final mes = uid == null
        ? widget.edls
        : widget.edls.where((e) => e.proprietaireId == uid).toList();
    final rows = buildContratRows(
      viewerRole: kRoleProprietaire,
      edls: mes,
      recettes: _data.recettes,
      visitesParLocataire: _data.visites,
      echeancesConnues: _data.recettesConnues,
      now: widget.now,
    );
    // Les places « Suivi » vont aux baux récents non périmés (filtre AVANT
    // plafond) ; sans recettes connues on s'abstient plutôt que d'omettre le
    // dépôt et la quittance.
    final suivis = _data.recettesConnues
        ? guideCandidates(
            edls: mes,
            recettes: _data.recettes,
            viewerRole: kRoleProprietaire,
            now: widget.now ?? DateTime.now(),
          ).take(widget.maxSuivi).toList()
        : const <EtatDesLieuxModel>[];
    if (rows.isEmpty && suivis.isEmpty) return const SizedBox.shrink();

    final shown = rows.take(widget.maxRows).toList();
    final reste = rows.length - shown.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shown.isNotEmpty) ...[
            _enTete(
              'Parcours des locataires',
              'Du contact au bail : l’avancement de chaque contrat et la '
                  'prochaine étape.',
            ),
            for (final row in shown) ...[
              ParcoursRowCard(
                titre: row.titre,
                lieu: row.lieu,
                resume: row.resume,
                compact: true,
                onEtapeTap: _etapeTaps(row, widget.onAction),
                onAction: row.resume.action.kind == ParcoursActionKind.none
                    ? null
                    : () => widget.onAction(row.resume.action),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (reste > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  '+ $reste autre${reste > 1 ? 's' : ''} contrat'
                  '${reste > 1 ? 's' : ''} en cours',
                  style: AppTypography.labelMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          for (final e in suivis) ...[
            ProchainesEtapesCard(
              key: ValueKey('guide-prop-${e.id}'),
              edl: e,
              recettes: _data.recettes,
              viewerRole: kRoleProprietaire,
              contexte: '${e.displayLocataire} · ${e.lieuLabel}',
              now: widget.now,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}
