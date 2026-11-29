import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:habitafrance/utils/address_tokens.dart';
import 'package:habitafrance/data/datasources/chambre_charges.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/edl_details.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/datasources/immeuble_charges.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/payment_methods.dart';
import 'package:habitafrance/data/datasources/pieces.dart';
import 'package:habitafrance/data/datasources/vetuste.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/piece.dart';
import 'package:habitafrance/data/models/chambre_charge.dart';
import 'package:habitafrance/data/datasources/garants.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/garant.dart';
import 'package:habitafrance/data/models/immeuble_charge.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/payment_methods.dart';
import 'package:habitafrance/data/models/vetuste.dart';

// ─────────────────────────────────────────────────────────────────────────────

enum BailType {
  locationMeuble,
  locationNonMeuble,
  individuelleMeuble,
  individuelleNonMeuble,
}

extension BailTypeLabel on BailType {
  String get label => switch (this) {
        BailType.locationMeuble => 'Location meublée',
        BailType.locationNonMeuble => 'Location non meublée',
        BailType.individuelleMeuble => 'Bail individuel meublé (Colocation)',
        BailType.individuelleNonMeuble => 'Bail individuel non meublé (Colocation)',
      };

  bool get isColocation =>
      this == BailType.individuelleMeuble || this == BailType.individuelleNonMeuble;

  bool get isMeuble =>
      this == BailType.locationMeuble || this == BailType.individuelleMeuble;

  int get dureeLegaleDefaut => isMeuble ? 12 : 36;
  int get depotGarantieLegalMax => isMeuble ? 2 : 1;

  String get texteLegal => switch (this) {
        BailType.locationMeuble =>
          'Contrat de location meublée soumis à la loi n° 89-462 du 6 juillet 1989, titre Ier bis (art. 25-3 à 25-11) et au Décret n° 2015-587 du 29 mai 2015.',
        BailType.locationNonMeuble =>
          'Contrat de location nu soumis à la loi n° 89-462 du 6 juillet 1989 et au Décret n° 2015-587 du 29 mai 2015.',
        BailType.individuelleMeuble =>
          'Bail individuel meublé en colocation soumis à la loi n° 89-462 du 6 juillet 1989, art. 8-1, et au Décret n° 2015-587 du 29 mai 2015.',
        BailType.individuelleNonMeuble =>
          'Bail individuel non meublé en colocation soumis à la loi n° 89-462 du 6 juillet 1989, art. 8-1, et au Décret n° 2015-587 du 29 mai 2015.',
      };
}

// ─────────────────────────────────────────────────────────────────────────────

class BailUserInfo {
  final String id;
  final String? fullName;
  final String? email;
  final String? phone;
  final String? address;

  /// Faux quand l'adresse de cette partie n'a pas pu être **lue** (compte que
  /// la RLS cache à l'appelant, ex. un colocataire vu par un autre locataire) :
  /// un champ illisible n'est pas un champ vide — on ne l'annonce donc ni
  /// « non renseigné » dans le PDF ni « manquant » dans la bannière.
  final bool adresseVerifiable;

  const BailUserInfo({
    required this.id,
    this.fullName,
    this.email,
    this.phone,
    this.address,
    this.adresseVerifiable = true,
  });

  String get displayName => fullName ?? email ?? id;

  /// Texte imprimé pour l'adresse de la partie : l'adresse, ou
  /// [kAdresseNonRenseignee] si elle est lisible mais vide ; `null` (rien à
  /// imprimer) si elle est illisible.
  String? get adresseAffichee {
    final a = address?.trim();
    if (a != null && a.isNotEmpty) return a;
    return adresseVerifiable ? kAdresseNonRenseignee : null;
  }

  /// Adresse lisible mais vide → la partie figure dans la bannière
  /// « Adresse manquante ».
  bool get adresseManquante {
    if (!adresseVerifiable) return false;
    return (address?.trim().isEmpty ?? true);
  }
}

/// Texte imprimé à la place d'une adresse absente (identification incomplète).
const kAdresseNonRenseignee = 'Adresse non renseignée';

/// Domicile d'une partie, tel que lu en base (`Users_Client`) ou via la RPC
/// `bail_parties_adresses`.
class PartyAddress {
  final String? adresse;
  final String? codePostal;
  final String? ville;
  const PartyAddress({this.adresse, this.codePostal, this.ville});

  factory PartyAddress.fromRow(Map<String, dynamic> row) => PartyAddress(
        adresse: row['adresse'] as String?,
        codePostal: row['code_postal'] as String?,
        ville: row['ville'] as String?,
      );
}

/// Adresse imprimable d'une partie : `Users_Client` (via [joinAddress], qui
/// évite « …14000 Caen, 14000, Caen ») ou, à défaut, l'adresse saisie sur le
/// preneur de l'EDL ([fallback], preneur sans compte). `null` si rien.
String? composePartyAddress(PartyAddress? a, {String? fallback}) {
  final j = joinAddress(a?.adresse, a?.codePostal, a?.ville);
  if (j.isNotEmpty) return j;
  final f = fallback?.trim();
  return (f == null || f.isEmpty) ? null : f;
}

/// Parties du bail dont l'adresse est lisible mais absente — libellés prêts à
/// afficher (« Bailleur (Camille Dubois) », nom du preneur…).
List<String> adressesManquantes({
  required BailUserInfo bailleur,
  required List<BailUserInfo> preneurs,
}) =>
    [
      if (bailleur.adresseManquante) 'Bailleur (${bailleur.displayName})',
      for (final p in preneurs)
        if (p.adresseManquante) p.displayName,
    ];

/// L'adresse **de l'utilisateur courant** ([userId]) est-elle lisible mais
/// absente ? C'est la seule qu'il puisse corriger lui-même (« Compléter mon
/// adresse ») : l'adresse d'une autre partie n'est ni affichée ni modifiable
/// par lui.
bool ownAddressMissing({
  required String? userId,
  required BailUserInfo bailleur,
  required List<BailUserInfo> preneurs,
}) {
  if (userId == null || userId.isEmpty) return false;
  return [bailleur, ...preneurs].any(
    (u) => u.id == userId && u.adresseManquante,
  );
}

/// Message de la bannière d'aperçu du bail (non bloquante) ; `null` si rien
/// ne manque.
String? adresseManquanteMessage(List<String> parties) => parties.isEmpty
    ? null
    : 'Adresse manquante : ${parties.join(', ')} — à compléter dans Mon Profil';

// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────

bool _hasSeq(List<String> hay, List<String> needle, {required bool atEnd}) {
  if (needle.isEmpty || needle.length > hay.length) return false;
  final last = hay.length - needle.length;
  for (var i = atEnd ? last : 0; i <= last; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

/// Assemble `adresse` + code postal + ville sans répéter ce que l'adresse
/// contient déjà. Le libellé de la BAN est déjà complet
/// (« 24 Rue Saint-Pierre 14000 Caen ») : y rajouter le code postal et la ville
/// donnait « …14000 Caen, 14000, Caen ». Comparaison insensible à la casse et
/// aux accents.
///
/// - le **code postal** est omis s'il figure déjà (mot entier) dans l'adresse ;
/// - la **ville** est omise si l'adresse s'y termine ET contient déjà un code
///   postal (5 chiffres) — sans cette garde, « 12 rue de Caen » + ville « Caen »
///   perdrait sa ville.
///
/// Résultat : `adresse[, CP Ville]` (le code postal et la ville restants sont
/// séparés par une espace, pas une virgule).
String joinAddress(String? address, String? codePostal, String? city) {
  final addr = (address ?? '').trim();
  final cp = (codePostal ?? '').trim();
  final ville = (city ?? '').trim();

  final addrTokens = addressTokens(addr);
  final hasCpInAddr = addrTokens.any((t) => RegExp(r'^\d{5}$').hasMatch(t));

  final tail = <String>[];
  if (cp.isNotEmpty && !_hasSeq(addrTokens, addressTokens(cp), atEnd: false)) {
    tail.add(cp);
  }
  if (ville.isNotEmpty &&
      !(hasCpInAddr &&
          _hasSeq(addrTokens, addressTokens(ville), atEnd: true))) {
    tail.add(ville);
  }
  return [if (addr.isNotEmpty) addr, if (tail.isNotEmpty) tail.join(' ')]
      .join(', ');
}

class BailPdfData {
  final EtatDesLieuxModel edl;
  final ImmeublesModel immeuble;
  final ChambreModel? chambre;
  final BailUserInfo bailleur;
  final List<BailUserInfo> preneurs;
  final List<EdlPreneur> preneurDetails;
  final List<ImmeubleChargeModel> immeubleCharges;
  final List<ChambreChargeModel> chambreCharges;
  final List<GarantModel> garants;
  final BailType bailType;

  /// Barème de vétusté du bailleur (1 ligne par catégorie de meuble) — affiché
  /// dans l'article 8.4 « Décompte de fin de bail » du contrat.
  final List<VetusteBaremeModel> baremeVetuste;

  /// Pièces communes de l'immeuble (bail individuel/colocation) — utilisées pour
  /// la section « Parties communes » du bail (miroir de l'EDL collectif).
  final List<PieceModel> piecesCommunes;

  /// Coordonnées de paiement du bailleur (RPC `bailleur_payment_methods`),
  /// imprimées aux articles 4.1 et 4.4. `null` = non renseignées ou illisibles
  /// (RPC absente, EDL non finalisé…) : le texte historique est alors conservé.
  final PaymentMethods? bailleurPaiement;

  const BailPdfData({
    required this.edl,
    required this.immeuble,
    required this.chambre,
    required this.bailleur,
    required this.preneurs,
    required this.preneurDetails,
    required this.immeubleCharges,
    required this.chambreCharges,
    required this.garants,
    required this.bailType,
    this.piecesCommunes = const [],
    this.baremeVetuste = const [],
    this.bailleurPaiement,
  });

  /// Vrai si le bail comporte une partie « parties communes » imprimable
  /// séparément (colocation avec des pièces communes renseignées).
  bool get hasPartiesCommunes => isColocation && piecesCommunes.isNotEmpty;

  // ── Accesseurs pratiques ──────────────────────────────────────────────────

  String get titreBail => bailType.label;
  String get texteLegal => bailType.texteLegal;
  bool get isColocation => bailType.isColocation;
  bool get isMeuble => bailType.isMeuble;

  /// Le bail a été marqué comme nécessitant un garant par le propriétaire.
  bool get bailAvecGarant => edl.bailAvecGarant ?? false;

  /// Parties dont l'adresse (obligatoire pour identifier les parties d'un bail)
  /// est vide. **Non bloquant** : la bannière d'aperçu avertit, la signature
  /// reste possible (des baux sont déjà signés sans adresse).
  /// L'adresse manquante est-elle celle de [userId] (donc corrigeable par lui) ?
  bool ownAddressMissingFor(String? userId) => ownAddressMissing(
    userId: userId,
    bailleur: bailleur,
    preneurs: preneurs,
  );

  List<String> get adresseManquante =>
      adressesManquantes(bailleur: bailleur, preneurs: preneurs);

  /// Un garant est requis mais aucun n'est encore enregistré → impression
  /// bloquée tant que le locataire n'a pas créé au moins un garant.
  bool get garantManquant => bailAvecGarant && garants.isEmpty;

  /// Durée effective du bail en mois (valeur enregistrée ou légale).
  int get dureeMois {
    if (isColocation) {
      return chambre?.dureeBailMois ?? immeuble.dureeBailMois ?? bailType.dureeLegaleDefaut;
    }
    return immeuble.dureeBailMois ?? bailType.dureeLegaleDefaut;
  }

  /// Dépôt de garantie en nombre de mois.
  double get depotGarantieMois {
    if (isColocation) {
      return chambre?.depotGarantieMois ?? immeuble.depotGarantieMois ?? bailType.depotGarantieLegalMax.toDouble();
    }
    return immeuble.depotGarantieMois ?? bailType.depotGarantieLegalMax.toDouble();
  }

  /// Loyer mensuel hors charges.
  double? get loyerHorsCharges {
    if (isColocation) return chambre?.prixLoyer;
    return immeuble.prixLoyer;
  }

  /// Les charges sont désormais gérées au niveau de l'immeuble. Pour une
  /// colocation, on n'utilise les charges spécifiques de la chambre que si
  /// elles existent (legacy) ; sinon on hérite de celles de l'immeuble.
  bool get useChambreCharges => isColocation && chambreCharges.isNotEmpty;

  /// Charges mensuelles fixes (somme des charges « fixe »).
  double get chargesFixesMensuelles {
    if (useChambreCharges) {
      return chambreCharges
          .where((c) => c.type == 'fixe')
          .fold(0, (s, c) => s + (c.montant ?? 0));
    }
    return immeubleCharges
        .where((c) => c.type == 'fixe')
        .fold(0, (s, c) => s + (c.montant ?? 0));
  }

  bool get hasChargesIncluses {
    if (useChambreCharges) return chambreCharges.any((c) => c.type == 'inclus');
    return immeubleCharges.any((c) => c.type == 'inclus');
  }

  List<ImmeubleChargeModel> get chargesIncluses =>
      immeubleCharges.where((c) => c.type == 'inclus').toList();
  List<ImmeubleChargeModel> get chargesFixesImmeuble =>
      immeubleCharges.where((c) => c.type == 'fixe').toList();

  List<ChambreChargeModel> get chambreChargesIncluses =>
      chambreCharges.where((c) => c.type == 'inclus').toList();
  List<ChambreChargeModel> get chambreChargesFixes =>
      chambreCharges.where((c) => c.type == 'fixe').toList();

  String get adresseBien =>
      joinAddress(immeuble.address, immeuble.codePostal, immeuble.city);

  // ── Chargement ────────────────────────────────────────────────────────────

  /// Garants actifs liés à un bail : ceux du locataire du privatif (individuel)
  /// + ceux de chaque preneur identifié (colocation). Dédupliqués par id.
  /// Best-effort (la RLS peut filtrer un preneur non rattaché au propriétaire).
  static Future<List<GarantModel>> garantsForEdl(
    EtatDesLieuxModel edl, {
    List<EdlPreneur>? preneurDetails,
  }) async {
    // 1) Garants explicitement rattachés à l'EDL (onglet « Garant »).
    try {
      final linkedIds =
          await EtatDesLieuxDatasource.listGarantIdsForEdl(edl.id);
      if (linkedIds.isNotEmpty) {
        return await GarantsDatasource.byIds(linkedIds);
      }
    } catch (_) {
      // best-effort → fallback ci-dessous
    }
    // 2) Fallback (EDL sans rattachement explicite) : garants actifs du/des
    //    locataire(s), comportement historique.
    final preneurs =
        preneurDetails ?? await EdlDetailsDatasource.listPreneurs(edl.id);
    final ids = <String>{
      if (edl.locataireId != null) edl.locataireId!,
      ...preneurs.map((p) => p.locataireId).whereType<String>(),
    };
    final out = <GarantModel>[];
    final seen = <int>{};
    for (final uid in ids) {
      try {
        for (final g in await GarantsDatasource.activeByLocataire(uid)) {
          if (seen.add(g.id)) out.add(g);
        }
      } catch (_) {
        // best-effort
      }
    }
    return out;
  }

  /// Adresses des parties du bail, indexées par id de compte. Seuls les comptes
  /// **lisibles** figurent dans la table (leur absence = illisible, pas vide).
  ///
  /// 1) RPC `bail_parties_adresses` (SECURITY DEFINER, gardée par
  ///    `can_access_edl`) : un preneur de bail location lit l'adresse de son
  ///    bailleur, ce que la RLS directe n'autorise pas ;
  /// 2) repli sur une lecture directe si la RPC n'existe pas encore (base non
  ///    migrée) ; 3) table vide si les colonnes n'existent pas non plus — le
  ///    bail reste générable.
  static Future<Map<String, PartyAddress>> loadPartyAddresses(
    SupabaseClient db,
    int edlId,
    Iterable<String> userIds,
  ) async {
    try {
      final rows = await db.rpc('bail_parties_adresses', params: {
        'p_edl_id': edlId,
      }) as List;
      return {
        for (final r in rows)
          (r as Map<String, dynamic>)['user_id'] as String:
              PartyAddress.fromRow(r),
      };
    } catch (_) {
      // RPC absente / refusée → repli.
    }
    final ids = userIds.where((i) => i.isNotEmpty).toList();
    if (ids.isEmpty) return const {};
    try {
      final rows = await db
          .from('Users_Client')
          .select('id, adresse, code_postal, ville')
          .inFilter('id', ids);
      return {
        for (final r in rows) r['id'] as String: PartyAddress.fromRow(r),
      };
    } catch (_) {
      return const {};
    }
  }

  static Future<BailPdfData> fromEdl(EtatDesLieuxModel edl) async {
    final db = Supabase.instance.client;

    // Immeuble
    final immeuble = await ImmeublesDatasource.byId(edl.immeubleId);
    if (immeuble == null) throw Exception("Immeuble #${edl.immeubleId} introuvable");

    // Chambre (si bail individuel)
    ChambreModel? chambre;
    if (edl.chambreId != null) {
      chambre = await ChambresDatasource.byId(edl.chambreId!);
    }

    // Bailleur
    final bailleurRow = await db
        .from('Users_Client')
        .select('id, full_name, email, phone')
        .eq('id', edl.proprietaireId)
        .maybeSingle();
    final bailleurBase = bailleurRow != null
        ? BailUserInfo(
            id: edl.proprietaireId,
            fullName: bailleurRow['full_name'] as String?,
            email: bailleurRow['email'] as String?,
            phone: bailleurRow['phone'] as String?,
          )
        : BailUserInfo(id: edl.proprietaireId);

    // Preneurs.
    // Pour un bail individuel, l'EDL passé est le privatif : ses preneurs sont
    // portés par le collectif (le privatif n'a qu'un `locataire_id`). On lit
    // donc les preneurs du collectif (filtrés au locataire de CE privatif) et,
    // à défaut, on retombe sur `edl.locataireId`.
    var preneurDetails = await EdlDetailsDatasource.listPreneurs(edl.id);
    if (edl.typeBail == 'individuel' && edl.edlCollectifId != null) {
      final collPreneurs =
          await EdlDetailsDatasource.listPreneurs(edl.edlCollectifId!);
      final scoped = edl.locataireId != null
          ? collPreneurs
              .where((p) => p.locataireId == edl.locataireId)
              .toList()
          : collPreneurs;
      if (scoped.isNotEmpty) preneurDetails = scoped;
    }

    final List<BailUserInfo> preneurs = [];
    for (final p in preneurDetails) {
      if (p.locataireId != null) {
        final row = await db
            .from('Users_Client')
            .select('id, full_name, email, phone')
            .eq('id', p.locataireId!)
            .maybeSingle();
        preneurs.add(row != null
            ? BailUserInfo(
                id: p.locataireId!,
                fullName: row['full_name'] as String? ?? p.nom,
                email: row['email'] as String?,
                phone: row['phone'] as String?,
              )
            : BailUserInfo(id: p.locataireId!, fullName: p.nom));
      } else if (p.nom?.isNotEmpty == true) {
        preneurs.add(BailUserInfo(id: '', fullName: p.nom, address: p.adresse));
      }
    }

    // Dernier filet de sécurité : aucun preneur mais l'EDL référence un
    // locataire (privatif fraîchement créé, preneur pas encore propagé).
    if (preneurs.isEmpty && edl.locataireId != null) {
      final row = await db
          .from('Users_Client')
          .select('id, full_name, email, phone')
          .eq('id', edl.locataireId!)
          .maybeSingle();
      if (row != null) {
        preneurs.add(BailUserInfo(
          id: edl.locataireId!,
          fullName: row['full_name'] as String? ?? edl.locataireNom,
          email: row['email'] as String?,
          phone: row['phone'] as String?,
        ));
      } else if (edl.locataireNom?.isNotEmpty == true) {
        preneurs.add(BailUserInfo(id: edl.locataireId!, fullName: edl.locataireNom));
      }
    }

    // Adresses des parties (bloc « Les parties » du bail). Compte lisible →
    // domicile de `Users_Client` ; à défaut, adresse saisie sur le preneur de
    // l'EDL (preneur sans compte, ou compte sans adresse).
    final addrMap = await loadPartyAddresses(db, edl.id, [
      edl.proprietaireId,
      ...preneurs.map((p) => p.id),
    ]);
    BailUserInfo withAddress(BailUserInfo u, {String? fallback}) {
      final pa = addrMap[u.id];
      final composed = composePartyAddress(pa, fallback: fallback ?? u.address);
      return BailUserInfo(
        id: u.id,
        fullName: u.fullName,
        email: u.email,
        phone: u.phone,
        address: composed,
        // Sans compte (id vide) : l'adresse est celle de l'EDL, toujours
        // lisible. Avec compte : lisible seulement si la RPC/RLS l'a renvoyée.
        adresseVerifiable: u.id.isEmpty || pa != null || composed != null,
      );
    }

    final bailleur = withAddress(bailleurBase);
    final preneursAvecAdresse = [
      for (final u in preneurs)
        withAddress(
          u,
          fallback: preneurDetails
              .where((d) => d.locataireId != null && d.locataireId == u.id)
              .map((d) => d.adresse)
              .firstOrNull,
        ),
    ];

    // Charges
    final immCharges = await ImmeubleChargesDatasource.listByImmeuble(immeuble.id);
    final chamCharges = chambre != null
        ? await ChambreChargesDatasource.listByChambre(chambre.id)
        : <ChambreChargeModel>[];

    // Garants actifs du bail (locataire + preneurs).
    final garants = await garantsForEdl(edl, preneurDetails: preneurDetails);

    // Barème de vétusté du bailleur (pour l'article 8.4). Best-effort : ne lève
    // jamais et ne sème rien quand le lecteur n'est pas le bailleur (locataire
    // qui ouvre son bail) — un bail reste imprimable sans barème.
    final baremeVetuste =
        await VetusteDatasource.baremeDuBailleur(edl.proprietaireId);

    // Coordonnées de paiement du bailleur (art. 4.1 / 4.4). Best-effort : le
    // datasource absorbe toute erreur et renvoie null.
    final bailleurPaiement = await PaymentMethodsDatasource.forBail(
      edl.id,
      bailleurId: edl.proprietaireId,
    );

    // Type de bail
    final meuble = immeuble.locationMeuble ?? false;
    final BailType bailType;
    if (edl.typeBail == 'location') {
      bailType = meuble ? BailType.locationMeuble : BailType.locationNonMeuble;
    } else {
      bailType = meuble ? BailType.individuelleMeuble : BailType.individuelleNonMeuble;
    }

    // Pièces communes (pour la section « Parties communes » du bail individuel).
    List<PieceModel> piecesCommunes = const [];
    if (edl.typeBail == 'individuel') {
      try {
        piecesCommunes = await PiecesDatasource.listByImmeuble(immeuble.id);
      } catch (_) {
        // best-effort
      }
    }

    return BailPdfData(
      edl: edl,
      immeuble: immeuble,
      chambre: chambre,
      bailleur: bailleur,
      preneurs: preneursAvecAdresse,
      preneurDetails: preneurDetails,
      immeubleCharges: immCharges,
      chambreCharges: chamCharges,
      garants: garants,
      bailType: bailType,
      piecesCommunes: piecesCommunes,
      baremeVetuste: baremeVetuste,
      bailleurPaiement: bailleurPaiement,
    );
  }
}

/// Portée d'impression du bail individuel (miroir de l'EDL) :
/// tout, la chambre (privatif) ou les parties communes (collectif).
enum BailPdfScope { complet, chambre, communes }
