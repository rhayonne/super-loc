/// Textes des notifications et du message de confirmation autour de la
/// **signature du bail** (ticket W3-3). Dart pur : aucun widget ni Supabase,
/// pour que chaque phrase soit testable sans base.
library;

/// Titre + corps d'une notification in-app.
class BailNotifContent {
  final String title;
  final String body;
  const BailNotifContent({required this.title, required this.body});
}

/// « Résidence Les Tilleuls · Chambre Rue » (parties vides ignorées).
String bailBienLabel(String? immeuble, String? chambre) => [
  immeuble?.trim() ?? '',
  chambre?.trim() ?? '',
].where((s) => s.isNotEmpty).join(' · ');

String _de(String bien) => bien.isEmpty ? '' : ' de $bien';

/// Notification « il manque VOTRE signature » destinée à l'autre partie.
/// [signerRole] = rôle de celui qui vient de signer (`proprietaire`/`locataire`).
BailNotifContent bailASignerContent({
  required String signerRole,
  String? signerName,
  String? bien,
}) {
  final nom = (signerName?.trim().isNotEmpty ?? false)
      ? signerName!.trim()
      : (signerRole == 'locataire' ? 'Votre locataire' : 'Votre bailleur');
  final b = bien?.trim() ?? '';
  return BailNotifContent(
    title: 'Bail à signer',
    body:
        '$nom a signé le bail${_de(b)}. '
        'Il ne manque plus que votre signature.',
  );
}

/// Notification « bail signé par les deux parties » (repli quand les
/// échéances n'ont pas pu être créées : sinon la base envoie
/// `echeances_creees`, qui dit déjà tout).
BailNotifContent bailSigneContent({String? signerName, String? bien}) {
  final b = bien?.trim() ?? '';
  final nom = signerName?.trim() ?? '';
  return BailNotifContent(
    title: 'Bail signé par les deux parties',
    body:
        '${nom.isEmpty ? 'La dernière signature vient d\'être apposée' : '$nom vient de signer'} : '
        'le bail${_de(b)} est signé par les deux parties.',
  );
}

String _loyersLabel(int n) => n == 1 ? '1 loyer créé' : '$n loyers créés';

/// Ce qu'on dit à la personne qui vient de cliquer « Confirmer ma signature ».
class BailSignatureOutcome {
  final String title;
  final String message;

  /// Les deux parties ont signé.
  final bool fullySigned;

  /// Des échéances existent pour ce bail (dépôt et/ou loyers).
  final bool echeancesCreated;

  const BailSignatureOutcome({
    required this.title,
    required this.message,
    required this.fullySigned,
    required this.echeancesCreated,
  });

  /// Proposer le bouton « Voir mes échéances » (Finances).
  bool get offerFinances => fullySigned && echeancesCreated;
}

/// Construit le message de confirmation :
///  - l'autre partie n'a pas signé → « Nom doit encore signer » ;
///  - les deux ont signé et des échéances existent → « dépôt + N loyers créés » ;
///  - les deux ont signé mais aucune échéance → on le dit (jamais de faux succès).
///
/// [loyers] = nombre d'échéances de loyer, [depot] = une échéance de dépôt de
/// garantie existe.
BailSignatureOutcome bailSignatureOutcome({
  required bool fullySigned,
  String? otherName,
  int loyers = 0,
  bool depot = false,
}) {
  if (!fullySigned) {
    final nom = (otherName?.trim().isNotEmpty ?? false)
        ? otherName!.trim()
        : 'L\'autre partie';
    return BailSignatureOutcome(
      title: 'Signature enregistrée',
      message:
          '$nom doit encore signer le bail. Vous serez prévenu(e) dès que '
          'le bail sera signé par les deux parties.',
      fullySigned: false,
      echeancesCreated: false,
    );
  }
  if (loyers > 0 || depot) {
    final quoi = depot && loyers > 0
        ? 'dépôt de garantie + ${_loyersLabel(loyers)}'
        : depot
        ? 'dépôt de garantie créé'
        : _loyersLabel(loyers);
    return BailSignatureOutcome(
      title: 'Bail signé par les deux parties',
      message: 'Bail signé par les deux parties : $quoi. '
          'Retrouvez les échéances dans Finances.',
      fullySigned: true,
      echeancesCreated: true,
    );
  }
  return const BailSignatureOutcome(
    title: 'Bail signé par les deux parties',
    message:
        'Le bail est signé par les deux parties, mais les échéances n\'ont pas '
        'pu être créées automatiquement. Vérifiez la date de début, le loyer '
        'et la durée du bail dans la fiche de l\'état des lieux.',
    fullySigned: true,
    echeancesCreated: false,
  );
}

/// Types de notification liés au bail (clic → ouvrir l'EDL / Finances).
const kBailSignatureNotifTypes = {'bail_a_signer', 'bail_signe'};

/// Où mène un clic sur une notification du bail ou des échéances.
enum BailNotifTarget { edl, finances, none }

/// `echeances_creees` / `quittance_disponible` → Finances ;
/// `bail_a_signer`/`bail_signe` → l'EDL ; `edl_addition` (« Nouvelle réserve »,
/// côté propriétaire) → la rubrique « États des lieux », où se trouve l'EDL
/// concerné (onglet Réserves de sa fiche).
/// `echeance_rappel` / `echeance_en_retard` (relances automatiques, W4-4) →
/// Finances, pour le locataire comme pour le propriétaire.
BailNotifTarget bailNotifTarget(String type) => switch (type) {
  'echeances_creees' ||
  'quittance_disponible' ||
  'echeance_rappel' ||
  'echeance_en_retard' => BailNotifTarget.finances,
  'bail_a_signer' || 'bail_signe' || 'edl_addition' => BailNotifTarget.edl,
  _ => BailNotifTarget.none,
};
