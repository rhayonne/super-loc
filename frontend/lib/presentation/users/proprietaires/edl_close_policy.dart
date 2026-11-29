/// Politique de fermeture d'une fiche d'état des lieux (propriétaire).
///
/// Pur Dart (ni widget ni Supabase) → testable sans base.
///
/// La question « Voulez-vous enregistrer les modifications ? » n'a de sens que
/// s'il y a quelque chose à perdre :
///  - fiche **verrouillée** (finalisée, hors super admin) → jamais de question :
///    plus rien n'est modifiable, « Enregistrer » est grisé ;
///  - sinon, question **seulement** si une modification réelle a été faite
///    ([dirty]) depuis l'ouverture ou le dernier enregistrement, ou si la
///    création automatique d'un EDL encore sans locataire doit être confirmée
///    ou abandonnée ([pendingEmptyCreation] : « Supprimer ce brouillon »).
bool shouldConfirmClose({
  required bool finalise,
  required bool dirty,
  bool pendingEmptyCreation = false,
}) {
  if (finalise) return false;
  return dirty || pendingEmptyCreation;
}

/// « Quitter sans sauvegarder » doit-il SUPPRIMER l'EDL en base ?
///
/// Un nouvel EDL est créé en base avant tout « Enregistrer » (ouverture de la
/// fiche, ou choix du premier locataire) pour permettre l'édition immédiate.
/// Quitter « sans sauvegarder » doit donc défaire cette création — sinon le
/// libellé mentirait. Supprimer seulement si TOUT est vrai :
///  - l'EDL a été **créé pendant cette session** ([createdThisSession]) : un
///    EDL déjà existant n'est jamais supprimé, on ne jette que les modifications
///    locales ;
///  - il n'a **jamais été enregistré explicitement** ([explicitlySaved] : clic
///    sur « Enregistrer » ou tentative de finalisation) ;
///  - il n'est pas finalisé ([finalise]) — la base le refuserait de toute façon ;
///  - il n'a aucun **contenu saisi** ([hasContent] : observations, additions,
///    configuration du bail…) qu'un clic « Quitter » ferait disparaître.
bool shouldDeleteOnDiscard({
  required bool createdThisSession,
  required bool explicitlySaved,
  required bool finalise,
  required bool hasContent,
}) =>
    createdThisSession && !explicitlySaved && !finalise && !hasContent;

/// Textes de la boîte « Quitter » d'un EDL créé pendant la session et jamais
/// enregistré. Le libellé doit dire la VÉRITÉ sur ce qui arrive à la fiche.
const String kEdlDraftDiscardMessage =
    "Cet état des lieux n'a jamais été enregistré : si vous quittez sans "
    'sauvegarder, il sera supprimé.';
const String kEdlDraftKeptMessage =
    'Cet état des lieux est un brouillon déjà créé et contient des éléments '
    'saisis : si vous fermez sans enregistrer, il reste dans la liste.';
const String kEdlDraftKeptLabel = 'Fermer — le brouillon reste dans la liste';

/// Infobulle de « Enregistrer » grisé (fiche verrouillée).
const String kEdlLockedTooltip = 'État des lieux verrouillé';

/// Boîte « Modifications non sauvegardées » d'un EDL neuf **sans locataire** :
/// le bouton qui supprime la fiche dit EXACTEMENT ça. « Annuler la création »
/// se lisait comme « Annuler » (= rester sur la fiche) — ambigu.
const String kEdlEmptyDraftDiscardLabel = 'Supprimer ce brouillon';
const String kEdlEmptyDraftMessage =
    "Aucun locataire n'a été sélectionné. Si vous quittez sans sauvegarder, "
    'ce brouillon d\'état des lieux sera supprimé.';
