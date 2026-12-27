import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Page d'accueil **publique** de takolok.fr — « le mural ».
///
/// C'est l'écran d'un visiteur qui ne connaît pas encore le service : il n'y a
/// ni carte, ni filtres, ni tableau. Le monde visuel est celui du **mot épinglé
/// sur le frigo de la coloc** (maquette « TaKolok, proposta de redesign », page
/// « Final : mural + conversation ») :
///
/// - on **parle** au visiteur au lieu de lui présenter un formulaire : les deux
///   questions (« Tu cherches dans quelle ville ? », « Et ton budget ? ») sont
///   des bulles de conversation, et ses réponses des pastilles cliquables ;
/// - les quatre étapes du service sont des **papiers collés de travers** sur le
///   frigo, chacun de la couleur de son étape ;
/// - l'accent manuscrit ([AppTypography.handLg]) fait la voix de la maison.
///
/// Les deux réponses ne servent pas à décorer : elles partent telles quelles
/// dans le [ChambreFilter] passé à la liste des chambres ([onSearch]), pour que
/// le visiteur arrive sur un résultat déjà cadré plutôt que sur tout le
/// catalogue.
///
/// Aucune couleur n'est écrite en dur ici : tout passe par `AppColors`, donc la
/// page suit le thème choisi (y compris Sombre).
class LandingPage extends StatefulWidget {
  const LandingPage({
    super.key,
    required this.onSearch,
    required this.onPublish,
  });

  /// Ouvre la liste des chambres avec le filtre composé dans la conversation.
  final void Function(ChambreFilter filter) onSearch;

  /// « J'ai une chambre libre » — vers le parcours propriétaire.
  final VoidCallback onPublish;

  /// Villes proposées en premier. Ce sont des **raccourcis**, pas la liste des
  /// villes couvertes : « Voir toutes les villes » part sans filtre de ville.
  static const List<String> villes = ['Caen', 'Paris', 'Rennes'];

  /// Budgets proposés, en euros par mois. Le choix devient un `prixMax`.
  static const List<int> budgets = [400, 600, 800];

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  String _ville = LandingPage.villes.first;
  int _budget = LandingPage.budgets[1];

  ChambreFilter get _filter =>
      ChambreFilter.empty.copyWith(city: _ville, prixMax: _budget.toDouble());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Entete(
                onSearch: () => widget.onSearch(ChambreFilter.empty),
                onPublish: widget.onPublish,
              ),
              _Hero(
                ville: _ville,
                budget: _budget,
                onVille: (v) => setState(() => _ville = v),
                onBudget: (b) => setState(() => _budget = b),
                onSearch: () => widget.onSearch(_filter),
              ),
              const _Frigo(),
              _AppelProprietaire(onPublish: widget.onPublish),
              const _PiedDePage(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Largeur de lecture de la page. Au-delà, le contenu reste centré : une ligne
/// de texte qui traverse un écran de 2000 px ne se lit plus.
const double _largeurMax = 1120;

class _Bande extends StatelessWidget {
  const _Bande({required this.child, this.couleurDeFond, this.padding});

  final Widget child;
  final Color? couleurDeFond;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: couleurDeFond ?? AppColors.surface,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _largeurMax),
        child: Padding(
          padding:
              padding ??
              const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xxl,
              ),
          child: child,
        ),
      ),
    ),
  );
}

// ── En-tête ──────────────────────────────────────────────────────────────────

class _Entete extends StatelessWidget {
  const _Entete({required this.onSearch, required this.onPublish});

  final VoidCallback onSearch;
  final VoidCallback onPublish;

  @override
  Widget build(BuildContext context) => _Bande(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.lg,
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: AppSpacing.sm,
      spacing: AppSpacing.md,
      children: [
        const _Logo(),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            TextButton(onPressed: onSearch, child: const Text('Je cherche')),
            TextButton(onPressed: onPublish, child: const Text('Je loue')),
            OutlinedButton(
              onPressed: () => showConnexionDialog(context, stayOnPage: true),
              child: const Text('Me connecter'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// « ta**kolok** » — les deux syllabes dans les deux couleurs de la maison.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: 'TaKolok, accueil',
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'ta',
            style: TextStyle(color: AppColors.tertiary),
          ),
          TextSpan(
            text: 'kolok',
            style: TextStyle(color: AppColors.primary),
          ),
        ],
      ),
      style: AppTypography.headlineLg,
    ),
  );
}

// ── Hero : la conversation ───────────────────────────────────────────────────

/// En dessous de cette largeur, une bande passe de deux colonnes à une seule.
///
/// Le seuil porte sur la largeur de la BANDE, pas sur celle de l'écran : une
/// fenêtre de bureau à moitié réduite doit empiler exactement comme un
/// téléphone, et c'est ce que `LayoutBuilder` donne (contrairement à
/// `MediaQuery`, qui ne connaît que l'écran).
const double _seuilColonnes = 820;

class _Hero extends StatelessWidget {
  const _Hero({
    required this.ville,
    required this.budget,
    required this.onVille,
    required this.onBudget,
    required this.onSearch,
  });

  final String ville;
  final int budget;
  final ValueChanged<String> onVille;
  final ValueChanged<int> onBudget;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => _build(context, c.maxWidth < _seuilColonnes),
  );

  Widget _build(BuildContext context, bool etroit) {
    // En colonne unique, le bloc entier est centré : sur un téléphone, une
    // colonne alignée à gauche laisse une marge droite vide qui fait pencher
    // la page. À deux colonnes au contraire, le texte doit s'aligner sur le
    // bord gauche, face à l'illustration.
    final centre = etroit;
    final texte = Column(
      crossAxisAlignment: centre
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          'salut, futur coloc !',
          style: AppTypography.handLg,
          textAlign: centre ? TextAlign.center : TextAlign.start,
        ),
        const SizedBox(height: AppSpacing.md),
        _Titre(etroit: etroit, centre: centre),
        const SizedBox(height: AppSpacing.lg),
        // La conversation reste une colonne étroite : au-delà, les pastilles
        // partiraient loin de la question à laquelle elles répondent.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: _Conversation(
            ville: ville,
            budget: budget,
            centre: centre,
            onVille: onVille,
            onBudget: onBudget,
            onSearch: onSearch,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          "Gratuit aujourd'hui, sans carte bancaire. "
          'Tu regardes sans créer de compte.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
          textAlign: centre ? TextAlign.center : TextAlign.start,
        ),
      ],
    );

    const illustration = _Illustration();

    return _Bande(
      child: etroit
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                texte,
                const SizedBox(height: AppSpacing.xl),
                illustration,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 5, child: texte),
                const SizedBox(width: AppSpacing.xl),
                // Calée à gauche de sa colonne et plafonnée : sinon elle part
                // se coller au bord de l'écran, loin des questions qu'elle
                // accompagne.
                Expanded(
                  flex: 5,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: illustration,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// « Une chambre, des gens sympas, **zéro paperasse.** » — la dernière ligne
/// est surlignée au feutre, comme sur le mot du frigo.
class _Titre extends StatelessWidget {
  const _Titre({required this.etroit, required this.centre});

  final bool etroit;
  final bool centre;

  @override
  Widget build(BuildContext context) {
    final style = (etroit ? AppTypography.displayMd : AppTypography.displayLg)
        .copyWith(color: AppColors.tertiary);
    final alignement = centre ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: centre
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          'Une chambre,\ndes gens sympas,',
          style: style,
          textAlign: alignement,
        ),
        // Le surlignage ne couvre que la moitié basse des lettres : c'est un
        // trait de feutre passé sur le mot, pas une étiquette.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.38, 0.38, 1],
              colors: [
                AppColors.surface.withValues(alpha: 0),
                AppColors.surface.withValues(alpha: 0),
                AppColors.accent,
                AppColors.accent,
              ],
            ),
          ),
          child: Text(
            'zéro paperasse.',
            style: style,
            textAlign: alignement,
          ),
        ),
      ],
    );
  }
}

class _Conversation extends StatelessWidget {
  const _Conversation({
    required this.ville,
    required this.budget,
    required this.centre,
    required this.onVille,
    required this.onBudget,
    required this.onSearch,
  });

  final String ville;
  final int budget;
  final bool centre;
  final ValueChanged<String> onVille;
  final ValueChanged<int> onBudget;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: centre
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      _Bulle('Tu cherches dans quelle ville ?', centre: centre),
      const SizedBox(height: AppSpacing.sm),
      _Pastilles(
        valeurs: {for (final v in LandingPage.villes) v: v},
        choisi: ville,
        centre: centre,
        onChoisi: onVille,
      ),
      const SizedBox(height: AppSpacing.md),
      _Bulle('Et ton budget par mois ?', centre: centre),
      const SizedBox(height: AppSpacing.sm),
      _Pastilles(
        valeurs: {for (final b in LandingPage.budgets) b: '$b €'},
        choisi: budget,
        centre: centre,
        onChoisi: onBudget,
      ),
      const SizedBox(height: AppSpacing.lg),
      _BoutonSurligne(
        label: 'Voir les chambres à $ville',
        icone: Icons.arrow_forward,
        onPressed: onSearch,
      ),
    ],
  );
}

/// Ce que « dit » le site : une bulle de conversation, coin bas-gauche carré.
class _Bulle extends StatelessWidget {
  const _Bulle(this.texte, {required this.centre});

  final String texte;
  final bool centre;

  @override
  Widget build(BuildContext context) => Align(
    alignment: centre ? Alignment.center : Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.tertiaryFixed,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(AppRadius.xxl),
            topRight: Radius.circular(AppRadius.xxl),
            bottomRight: Radius.circular(AppRadius.xxl),
            bottomLeft: Radius.circular(AppRadius.sm),
          ),
        ),
        child: Text(
          texte,
          style: AppTypography.bodyLg.copyWith(
            color: AppColors.onTertiaryFixed,
          ),
        ),
      ),
    ),
  );
}

/// Les réponses possibles, posées **juste sous la question** et alignées sur
/// elle : la réponse doit se lire dans le prolongement de ce qui vient d'être
/// demandé, pas à l'autre bout de la ligne. Un seul choix actif — c'est un
/// groupe de boutons radio, et c'est ce que l'accessibilité annonce
/// (`selected`).
class _Pastilles<T> extends StatelessWidget {
  const _Pastilles({
    required this.valeurs,
    required this.choisi,
    required this.centre,
    required this.onChoisi,
  });

  final Map<T, String> valeurs;
  final T choisi;
  final bool centre;
  final ValueChanged<T> onChoisi;

  @override
  Widget build(BuildContext context) => Padding(
    // Un léger retrait, qui décale la réponse par rapport à la question du
    // dessus. Centré, il n'a pas lieu d'être : il ferait pencher la ligne.
    padding: EdgeInsets.only(left: centre ? 0 : AppSpacing.md),
    child: Wrap(
      alignment: centre ? WrapAlignment.center : WrapAlignment.start,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final e in valeurs.entries)
          Semantics(
            inMutuallyExclusiveGroup: true,
            selected: e.key == choisi,
            child: ChoiceChip(
              label: Text(e.value),
              selected: e.key == choisi,
              showCheckmark: false,
              onSelected: (_) => onChoisi(e.key),
            ),
          ),
      ],
    ),
  );
}

/// Le grand bouton de la page, sur le jaune du surligneur.
///
/// Il porte un **contour** : le surligneur est très clair, donc sans lui la
/// forme du bouton ne se détacherait pas du papier (WCAG 1.4.11, délimitation
/// d'un composant d'interface). Le libellé, lui, est vérifié par
/// `test/theme/builtin_palettes_test.dart`.
class _BoutonSurligne extends StatelessWidget {
  const _BoutonSurligne({
    required this.label,
    required this.onPressed,
    this.icone,
  });

  final String label;
  final IconData? icone;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: icone == null ? null : Icon(icone),
    iconAlignment: IconAlignment.end,
    label: Text(label),
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.accent,
      foregroundColor: AppColors.onAccent,
      side: BorderSide(color: AppColors.onAccent, width: 2),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      minimumSize: const Size(0, AppBreakpoints.minTouchTarget),
      shape: const StadiumBorder(),
      textStyle: AppTypography.titleLg,
    ),
  );
}

class _Illustration extends StatelessWidget {
  const _Illustration();

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/illustrations/colocs_cuisine.svg',
    semanticsLabel:
        'Trois colocataires souriants autour de la table de la cuisine',
    fit: BoxFit.contain,
  );
}

// ── « Sur le frigo de la coloc » ─────────────────────────────────────────────

/// Une étape du service, telle qu'elle est écrite sur le frigo.
class _Etape {
  const _Etape({
    required this.numero,
    required this.titre,
    required this.texte,
    required this.fond,
    required this.encre,
    required this.inclinaison,
  });

  final String numero;
  final String titre;
  final String texte;

  /// Couleur du papier collé, et l'encre du numéro écrit dessus.
  final Color fond;
  final Color encre;

  /// En radians. Les papiers ne sont jamais tout à fait droits.
  final double inclinaison;
}

class _Frigo extends StatelessWidget {
  const _Frigo();

  @override
  Widget build(BuildContext context) {
    final etapes = <_Etape>[
      _Etape(
        numero: '1.',
        titre: 'on se trouve',
        texte:
            'Par ville et budget, avec métro, bus et vélos sur la carte.',
        fond: AppColors.surfaceContainerLowest,
        encre: AppColors.primary,
        inclinaison: -0.035,
      ),
      _Etape(
        numero: '2.',
        titre: 'on papote',
        texte:
            'Tu poses tes questions et tu fixes la visite dans '
            "l'application.",
        fond: AppColors.accent,
        encre: AppColors.onAccent,
        inclinaison: 0.026,
      ),
      _Etape(
        numero: '3.',
        titre: 'on signe',
        texte:
            'Le bail se remplit tout seul. Signature avec un code par '
            'e-mail.',
        fond: AppColors.primaryFixed,
        encre: AppColors.onPrimaryFixedVariant,
        inclinaison: -0.018,
      ),
      _Etape(
        numero: '4.',
        titre: 'on est chez soi',
        texte: 'État des lieux, loyers suivis et quittances en PDF.',
        fond: AppColors.secondaryFixed,
        encre: AppColors.onSecondaryFixedVariant,
        inclinaison: 0.035,
      ),
    ];

    return _Bande(
      couleurDeFond: AppColors.tertiaryFixed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sur le frigo de la coloc',
            style: AppTypography.displayMd.copyWith(
              color: AppColors.onTertiaryFixed,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          LayoutBuilder(
            builder: (context, c) {
              // Un papier par ligne en étroit, deux en moyen, quatre au large :
              // en dessous de ~220 px le texte d'une étape se casse en bouillie.
              final colonnes = c.maxWidth < 560
                  ? 1
                  : c.maxWidth < 920
                  ? 2
                  : 4;
              final largeur =
                  (c.maxWidth - AppSpacing.lg * (colonnes - 1)) / colonnes;
              return Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.xl,
                children: [
                  for (final e in etapes)
                    SizedBox(width: largeur, child: _Papier(etape: e)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Papier extends StatelessWidget {
  const _Papier({required this.etape});

  final _Etape etape;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: etape.inclinaison,
    child: Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: etape.fond,
        borderRadius: AppRadius.borderSm,
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${etape.numero} ${etape.titre}',
            style: AppTypography.handLg.copyWith(color: etape.encre),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            etape.texte,
            style: AppTypography.bodyLg.copyWith(color: etape.encre),
          ),
        ],
      ),
    ),
  );
}

// ── Appel aux propriétaires ──────────────────────────────────────────────────

/// Le dernier mot de la page, pour l'autre moitié du public : celui qui a une
/// chambre à louer.
///
/// Bloc **centré à toutes les largeurs** : il ne fait pas face à une
/// illustration comme le hero, il clôt la page. Posé à gauche avec le bouton
/// à l'autre bout, l'œil devait traverser toute la ligne entre la promesse et
/// l'action ; empilé au centre, les trois éléments se lisent d'un seul tenant.
class _AppelProprietaire extends StatelessWidget {
  const _AppelProprietaire({required this.onPublish});

  final VoidCallback onPublish;

  @override
  Widget build(BuildContext context) => _Bande(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Tu as une chambre libre ?',
          style: AppTypography.headlineLg.copyWith(color: AppColors.tertiary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Publie ton logement en 3 écrans, puis choisis parmi les demandes.',
          style: AppTypography.bodyLg.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: onPublish,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.md,
            ),
            minimumSize: const Size(0, AppBreakpoints.minTouchTarget),
            shape: const StadiumBorder(),
            textStyle: AppTypography.titleLg,
          ),
          child: const Text('Publier mon annonce'),
        ),
      ],
    ),
  );
}

class _PiedDePage extends StatelessWidget {
  const _PiedDePage();

  @override
  Widget build(BuildContext context) => _Bande(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      0,
      AppSpacing.lg,
      AppSpacing.xl,
    ),
    child: Text(
      'TaKolok · un service de Nov Aon · hébergé en France · '
      'contact@takolok.fr',
      style: AppTypography.labelMd.copyWith(color: AppColors.onSurfaceVariant),
      textAlign: TextAlign.center,
    ),
  );
}
