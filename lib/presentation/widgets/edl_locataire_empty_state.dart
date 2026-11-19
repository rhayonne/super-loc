import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/users/proprietaires/documentation_page.dart'
    show ESignatureNoticeCard;
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/theme/app_accordion.dart';

/// État vide des états des lieux du **locataire** : une phrase de contexte,
/// rien de plus. (Avant : « Aucun état des lieux enregistré. » seul, suivi
/// d'un grand bloc juridique qui inquiétait un nouvel arrivant.)
class EdlLocataireEmptyState extends StatelessWidget {
  const EdlLocataireEmptyState({super.key});

  @override
  Widget build(BuildContext context) => const AppEmptyState(
        icon: Icons.description_outlined,
        title: 'Aucun état des lieux enregistré.',
        message: "Votre état des lieux d'entrée apparaîtra ici dès que votre "
            "propriétaire l'aura créé.",
      );
}

/// Le bloc juridique (eIDAS, SHA-256…) **replié** par défaut : utile à qui veut
/// savoir, mais il ne doit pas occuper l'écran d'un locataire qui n'a encore
/// rien à signer.
class SignatureNoticeAccordion extends StatelessWidget {
  const SignatureNoticeAccordion({super.key});

  @override
  Widget build(BuildContext context) => const AppAccordion(
        icon: Icons.verified_user_outlined,
        title: 'En savoir plus sur la signature électronique',
        children: [ESignatureNoticeCard(framed: false)],
      );
}
