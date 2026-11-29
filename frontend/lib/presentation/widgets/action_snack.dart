/// Durées des snackbars. Un snackbar **avec action** (« Ouvrir la discussion »,
/// « Ajouter une chambre »…) doit rester assez longtemps pour qu'on ait le
/// temps de le lire **et** de cliquer : 10 s au minimum. Sans action, il reste
/// court (information passagère).
library;

/// Durée minimale d'un snackbar qui porte une action.
const Duration kActionSnackDuration = Duration(seconds: 10);

/// Durée d'un snackbar d'information, sans action.
const Duration kInfoSnackDuration = Duration(seconds: 4);

/// Durée à utiliser selon la présence d'une action : jamais moins de
/// [kActionSnackDuration] avec action ; [base] (défaut [kInfoSnackDuration])
/// sans action.
Duration snackDuration({required bool hasAction, Duration base = kInfoSnackDuration}) =>
    hasAction
        ? (base > kActionSnackDuration ? base : kActionSnackDuration)
        : base;
