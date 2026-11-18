import 'package:habitafrance/data/models/payment_methods.dart';

/// Helpers **purs** (ni widget ni Supabase) du « comment payer » d'un bail :
/// référence de virement suggérée, phrases des articles 4.1 (loyer) et 4.4
/// (dépôt de garantie) du bail PDF, et carte « Comment payer ? » du locataire.
///
/// Dans `data/models` (et non à côté du builder PDF) pour que le PDF **et** la
/// carte du locataire partagent exactement les mêmes textes, sans que l'un
/// importe l'autre. Les dates sont écrites ici en `JJ/MM/AAAA` sans `intl` (pas
/// d'initialisation de locale requise, donc testable telles quelles).

const _moisFr = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

/// « décembre 2026 ».
String moisAnneeFr(DateTime d) => '${_moisFr[d.month - 1]} ${d.year}';

/// « 01/12/2026 ».
String dateFr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String? _vide(String? v) {
  final t = v?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

/// « Immeuble · Chambre » (la chambre est absente d'un bail location).
String bienLabel(String? immeuble, String? chambre) =>
    [_vide(immeuble), _vide(chambre)].whereType<String>().join(' · ');

/// Marque de substitution du mois, quand l'échéance n'est pas connue (le bail
/// PDF vaut pour tous les mois du contrat). Parenthèses et non chevrons : `<` et
/// `>` sortent du jeu de caractères SEPA et seraient supprimés par [sepaSafe].
const kMoisPlaceholder = '(mois AAAA)';

/// Longueur maximale d'une référence libre de virement SEPA (champ « motif »).
const kSepaReferenceMax = 140;

const _sepaAccentsFrom =
    'àáâãäåāăąçćĉċčďđèéêëēĕėęěĝğġģĥħìíîïĩīĭįıĵķĺļľłñńņňòóôõöøōŏőŕŗřśŝşšţťŧ'
    'ùúûüũūŭůűųŵýÿŷźżž'
    'ÀÁÂÃÄÅĀĂĄÇĆĈĊČĎĐÈÉÊËĒĔĖĘĚĜĞĠĢĤĦÌÍÎÏĨĪĬĮİĴĶĹĻĽŁÑŃŅŇÒÓÔÕÖØŌŎŐŔŖŘŚŜŞŠŢŤŦ'
    'ÙÚÛÜŨŪŬŮŰŲŴÝŸŶŹŻŽ';
const _sepaAccentsTo =
    'aaaaaaaaacccccddeeeeeeeeegggghhiiiiiiiiijklllnnnnooooooooorrrssssttt'
    'uuuuuuuuuuwyyyzzz'
    'AAAAAAAAACCCCCDDEEEEEEEEEGGGGHHIIIIIIIIIJKLLLLNNNNOOOOOOOOORRRSSSSTTT'
    'UUUUUUUUUUWYYYZZZ';

/// Texte réduit au jeu de caractères **SEPA** (virement) : lettres `a-z A-Z`
/// sans accent, chiffres, espace et `/ - ? : ( ) . , ' +`. Une banque refuse ou
/// « nettoie » le reste (accents, tirets longs…) — mieux vaut une référence
/// stable que la voir déformée.
///
/// - accents retirés (é→e, ç→c, œ→oe, æ→ae, ß→ss…) ;
/// - `—` `–` `‑` `−` `·` deviennent `-` ; apostrophes courbes → `'` ;
/// - tout autre caractère hors jeu est supprimé ;
/// - espaces multiples réduits ; `//` réduit à `/` ; pas de `/` en tête ou en
///   fin (interdit par la norme) ;
/// - tronqué à [max] caractères (140), de préférence à une limite de mot.
String sepaSafe(String input, {int max = kSepaReferenceMax}) {
  final b = StringBuffer();
  for (final r in input.runes) {
    final ch = String.fromCharCode(r);
    final i = _sepaAccentsFrom.indexOf(ch);
    if (i >= 0) {
      b.write(_sepaAccentsTo[i]);
      continue;
    }
    switch (ch) {
      case 'œ':
        b.write('oe');
      case 'Œ':
        b.write('OE');
      case 'æ':
        b.write('ae');
      case 'Æ':
        b.write('AE');
      case 'ß':
        b.write('ss');
      case '—' || '–' || '‑' || '−' || '·':
        b.write('-');
      case '’' || '‘' || '′' || '`' || 'ʼ':
        b.write("'");
      default:
        b.write(RegExp(r"^[A-Za-z0-9 /\-?:().,'+]$").hasMatch(ch) ? ch : ' ');
    }
  }
  var out = b
      .toString()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'/{2,}'), '/')
      .trim();
  if (out.length > max) {
    final cut = out.substring(0, max);
    // Coupure en plein mot → on recule jusqu'au dernier espace.
    final sp = cut.lastIndexOf(' ');
    out = (out[max] != ' ' && sp > 0) ? cut.substring(0, sp) : cut;
  }
  return out.replaceAll(RegExp(r'^[/ ]+|[/ ]+$'), '');
}

String _reference(String? nom, String? bien, String objet) => sepaSafe(
  [_vide(nom), _vide(bien), objet].whereType<String>().join(' - '),
);

/// Référence de virement suggérée pour un **loyer**, déjà au format SEPA
/// ([sepaSafe]) : « Lucas Martin - Residence X - Chambre 1 - Loyer decembre 2026 ».
/// Sans [echeance] : « … - Loyer (mois AAAA) » (texte du bail).
String referenceLoyer({
  required String? nom,
  String? bien,
  DateTime? echeance,
}) => _reference(
  nom,
  bien,
  'Loyer ${echeance != null ? moisAnneeFr(echeance) : kMoisPlaceholder}',
);

/// Référence de virement suggérée pour le **dépôt de garantie** (format SEPA) :
/// « Lucas Martin - Residence X - Chambre 1 - Depot de garantie ».
String referenceDepot({required String? nom, String? bien}) =>
    _reference(nom, bien, 'Depot de garantie');

/// Phrase de paiement par virement, ou `null` s'il n'y a pas d'IBAN exploitable
/// (dans ce cas l'appelant **garde son texte actuel**) :
/// « Paiement par virement SEPA au bénéfice de X, IBAN FR76 …, BIC Y, avec la
/// référence « R ». »
///
/// - sans titulaire → [titulaireRepli] (nom du bailleur), à défaut « du bailleur » ;
/// - sans BIC → la mention BIC est omise ;
/// - Wero/PayPal seuls (sans IBAN) → `null` : on n'écrit pas « virement SEPA ».
String? virementSentence(
  PaymentMethods? pm, {
  required String reference,
  String? titulaireRepli,
}) {
  final iban = _vide(pm?.iban);
  if (pm == null || iban == null) return null;
  final titulaire = _vide(pm.titulaireCompte) ?? _vide(titulaireRepli);
  final bic = _vide(pm.bic);
  return 'Paiement par virement SEPA au bénéfice '
      '${titulaire != null ? 'de $titulaire' : 'du bailleur'}, '
      'IBAN ${PaymentMethods.formaterIban(iban)}, '
      '${bic != null ? 'BIC ${bic.toUpperCase()}, ' : ''}'
      'avec la référence « $reference ».';
}

/// Échéance du dépôt de garantie : à la prise d'effet du bail ([debutBail]
/// déjà formaté `JJ/MM/AAAA`), sinon avant la remise des clés.
String echeanceDepotSentence(String? debutBail) {
  final d = _vide(debutBail);
  return d != null
      ? 'Le dépôt de garantie est à verser au plus tard le $d.'
      : 'Le dépôt de garantie est à verser avant la remise des clés.';
}

/// Lignes de l'article 4.1 « Loyer » (libellé, valeur). Le total HC+charges
/// n'est affiché que s'il apporte une information : sans charges fixes il
/// répète le loyer hors charges à l'identique (doublon vu en E2E : 420 € = 420 €).
List<(String, String)> loyerRows({
  required double? loyer,
  required double charges,
  required String Function(double?) fmt,
}) => [
  ('Loyer mensuel hors charges', fmt(loyer)),
  if (charges > 0) ('Charges mensuelles forfaitaires', fmt(charges)),
  if (loyer != null && charges > 0)
    ('Loyer total mensuel (HC+charges)', fmt(loyer + charges)),
];

/// Un seul « moyen de paiement » à afficher dans la carte « Comment payer ? ».
class BailPaiementInfo {
  final int edlId;

  /// « Immeuble · Chambre ».
  final String bien;

  /// Nom du locataire, pour la référence de virement.
  final String? locataireNom;
  final String? bailleurNom;

  /// Les deux parties ont signé le bail.
  final bool signe;

  /// Le locataire a déjà signé, il ne reste que la signature du bailleur.
  final bool locataireASigne;

  /// Prise d'effet du bail (date du dépôt), si connue.
  final DateTime? debutBail;

  /// Prochaine échéance de loyer à payer, si déjà générée.
  final DateTime? prochaineEcheance;

  /// `null` = le bailleur n'a rien renseigné (ou lecture impossible).
  final PaymentMethods? methods;

  const BailPaiementInfo({
    required this.edlId,
    required this.bien,
    this.locataireNom,
    this.bailleurNom,
    this.signe = false,
    this.locataireASigne = false,
    this.debutBail,
    this.prochaineEcheance,
    this.methods,
  });

  String get refLoyer => referenceLoyer(
    nom: locataireNom,
    bien: bien,
    echeance: prochaineEcheance ?? debutBail,
  );
  String get refDepot => referenceDepot(nom: locataireNom, bien: bien);

  String get echeanceDepot =>
      echeanceDepotSentence(debutBail != null ? dateFr(debutBail!) : null);
}
