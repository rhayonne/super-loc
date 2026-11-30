/// Texte de la boîte « Vérifiez vos e-mails » affichée après une inscription.
///
/// Sur le **nouveau backend** (`ownBackend`) la réponse du serveur est neutre
/// (identique que l'adresse soit déjà inscrite ou non — anti-énumération,
/// `docs/infra/BACKEND_SPRING.md` § 9.6) : le texte ne doit donc **jamais**
/// affirmer qu'un compte « a été créé » ni qu'un e-mail de confirmation « a été
/// envoyé à votre adresse » comme un fait établi, ni dire que l'adresse existait.
/// Le mot de passe est choisi **après** la confirmation (E4c).
String signupSuccessContent({
  required bool ownBackend,
  required bool proprietaire,
  bool retourAnnonce = false,
}) {
  final retour = retourAnnonce
      ? '\n\nAprès votre connexion, nous vous ramènerons à l\'annonce que vous '
            'vouliez contacter.'
      : '';
  if (ownBackend) {
    final activation = proprietaire
        ? '\n\nVotre dossier est transmis à un administrateur de la plateforme : '
              'votre compte sera activé après son examen.'
        : '';
    return 'Un e-mail vient d\'être envoyé à cette adresse. Ouvrez-le et '
        'cliquez sur le lien : vous confirmerez votre adresse e-mail puis '
        'choisirez votre mot de passe.'
        '$activation$retour\n\n'
        'Rien reçu ? Vérifiez vos courriers indésirables.';
  }
  if (proprietaire) {
    return 'Votre dossier a bien été transmis.\n\n'
        'Consultez vos e-mails pour confirmer votre adresse, '
        'puis attendez l\'activation de votre compte par un administrateur.';
  }
  return 'Un e-mail de confirmation a été envoyé à votre adresse.\n\n'
      'Cliquez sur le lien pour activer votre compte, '
      'puis revenez vous connecter.$retour';
}
