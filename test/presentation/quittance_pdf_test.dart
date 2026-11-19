import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/finances/factures_list_page.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/users/proprietaires/acte_caution_pdf_builder.dart'
    show montantEnChiffres;

RecetteModel rec({
  String? notes,
  String sens = 'recevoir',
  String statut = 'recu',
  double montant = 450,
  double? montantRecu,
  DateTime? echeance,
  DateTime? paiement,
  String? mode,
}) =>
    RecetteModel(
      id: 7,
      ownerId: 'o',
      locataireId: 'l',
      locataireNom: 'Lucas Martin',
      immeubleNom: 'Colocation',
      chambreNom: 'Jardin',
      montant: montant,
      dateEcheance: echeance ?? DateTime(2026, 12, 1),
      datePaiement: paiement,
      statut: statut,
      sens: sens,
      notes: notes,
      montantRecu: montantRecu,
      modePaiement: mode,
      createdAt: DateTime(2026, 11, 1),
    );

QuittanceData data(RecetteModel r,
        {double? hc, double? ch, String? ville = 'Caen', String? adrBailleur}) =>
    QuittanceData.from(
      r,
      bailleur: QuittancePartie(nom: 'Camille Dubois', adresse: adrBailleur),
      locataires: const [QuittancePartie(nom: 'Lucas Martin', adresse: '3 rue X 14000 Caen')],
      bienAdresse: '12 rue des Tilleuls, 14000 Caen',
      lieuEmission: ville,
      loyerHc: hc,
      charges: ch,
      emisLe: DateTime(2026, 12, 3),
    )!;

void main() {
  group('éligibilité (quittanceKindOf)', () {
    test('loyer soldé (montant_recu null ou ≥ montant) → quittance', () {
      expect(quittanceKindOf(rec()), QuittanceKind.quittance);
      expect(quittanceKindOf(rec(montantRecu: 450)), QuittanceKind.quittance);
      expect(quittanceKindOf(rec(montantRecu: 500)), QuittanceKind.quittance);
    });
    test('dépôt soldé → reçu de dépôt', () {
      expect(quittanceKindOf(rec(notes: 'Dépôt de garantie (caution)')),
          QuittanceKind.recuDepot);
    });
    test('paiement partiel (loyer ou dépôt) → reçu partiel, jamais quittance', () {
      expect(quittanceKindOf(rec(statut: 'a_recevoir', montantRecu: 200)),
          QuittanceKind.recuPartiel);
      expect(quittanceKindOf(rec(statut: 'en_retard', montantRecu: 100)),
          QuittanceKind.recuPartiel);
      expect(
          quittanceKindOf(rec(
              notes: 'Dépôt de garantie', statut: 'a_recevoir', montantRecu: 100)),
          QuittanceKind.recuPartiel);
      // incohérence défensive : « recu » mais encaissé < dû
      expect(quittanceKindOf(rec(montantRecu: 300)), QuittanceKind.recuPartiel);
    });
    test('rien d\'encaissé, remboursement, autre nature → null', () {
      expect(quittanceKindOf(rec(statut: 'a_recevoir')), isNull);
      expect(quittanceKindOf(rec(statut: 'en_retard')), isNull);
      expect(quittanceKindOf(rec(sens: 'payer', notes: 'Remboursement de la caution')),
          isNull);
      expect(quittanceKindOf(rec(notes: 'Décompte de vétusté')), isNull);
    });
    test('libellés du bouton', () {
      expect(quittanceButtonLabel(QuittanceKind.quittance), 'Voir la quittance');
      expect(quittanceButtonLabel(QuittanceKind.recuDepot), 'Voir le reçu');
      expect(quittanceButtonLabel(QuittanceKind.recuPartiel), 'Voir le reçu');
    });
  });

  group('période', () {
    test('1er → dernier jour du mois', () {
      expect(quittancePeriodeLabel(DateTime(2026, 12, 1)), 'du 01/12/2026 au 31/12/2026');
      expect(quittancePeriodeLabel(DateTime(2026, 11, 15)), 'du 01/11/2026 au 30/11/2026');
    });
    test('février bissextile / non bissextile, décembre', () {
      expect(quittancePeriode(DateTime(2028, 2, 1)).fin, DateTime(2028, 2, 29));
      expect(quittancePeriode(DateTime(2027, 2, 1)).fin, DateTime(2027, 2, 28));
      expect(quittancePeriode(DateTime(2026, 12, 20)).fin, DateTime(2026, 12, 31));
    });
    test('mois en français', () {
      expect(quittanceMoisLabel(DateTime(2026, 12, 1)), 'décembre 2026');
      expect(quittanceMoisLabel(DateTime(2027, 8, 1)), 'août 2027');
    });
  });

  group('paiement / mode', () {
    test('date + mode', () {
      expect(quittancePaiementLabel(datePaiement: DateTime(2026, 12, 2), modePaiement: 'virement'),
          'Payé le 02/12/2026 — mode de règlement : virement.');
    });
    test('codes de la base absents du sélecteur', () {
      expect(quittanceModeLabel('prelevement'), 'Prélèvement');
      expect(quittanceModeLabel('inconnu'), 'inconnu');
      expect(quittanceModeLabel(null), isNull);
    });
    test('rien de renseigné', () {
      expect(quittancePaiementLabel(datePaiement: null, modePaiement: null),
          'Date et mode de paiement non renseignés.');
      expect(quittancePaiementLabel(datePaiement: null, modePaiement: 'cheque'),
          'Date de paiement non renseignée — mode de règlement : chèque.');
    });
  });

  group('ventilation (aucune invention)', () {
    test('loyer HC + charges = montant → détail', () {
      final v = quittanceVentilation(montant: 450, loyerHc: 400, charges: 50);
      expect(v.detaillee, isTrue);
      expect(v.lignes.map((l) => l.label), ['Loyer hors charges', 'Charges', 'Total']);
      expect(v.note, isNull);
    });
    test('montant = loyer HC alors que des charges existent → hors charges + note', () {
      final v = quittanceVentilation(montant: 450, loyerHc: 450, charges: 50);
      expect(v.detaillee, isFalse);
      expect(v.lignes.single.label, 'Loyer hors charges');
      expect(v.note, contains('charges'));
    });
    test('inconnu ou incohérent → « Loyer et charges »', () {
      expect(quittanceVentilation(montant: 450).lignes.single.label, 'Loyer et charges');
      expect(quittanceVentilation(montant: 450, loyerHc: 450).lignes.single.label,
          'Loyer et charges');
      expect(quittanceVentilation(montant: 450, loyerHc: 300, charges: 20).lignes.single.label,
          'Loyer et charges');
    });
  });

  group('texte du document', () {
    test('quittance de décembre 2026 pour Lucas', () {
      final d = data(rec(echeance: DateTime(2026, 12, 1), paiement: DateTime(2026, 12, 2), mode: 'virement'));
      expect(d.titre, 'Quittance de loyer');
      expect(d.corps, contains('Camille Dubois'));
      expect(d.corps, contains('reçu de Lucas Martin la somme de ${montantEnChiffres(450)} (quatre cent cinquante euros)'));
      expect(d.corps, contains('du 01/12/2026 au 31/12/2026'));
      expect(d.corps, contains('lui en donne quittance'));
      expect(d.mentions, [kQuittanceAnnulationRecus]);
      expect(d.lieuDateLabel, 'Fait à Caen, le 03/12/2026');
      expect(d.fileName, 'quittance_2026-12_7.pdf');
    });
    test('adresse manquante → « Adresse à compléter »', () {
      final d = data(rec());
      expect(kQuittanceAdresseManquante, 'Adresse à compléter');
      expect(d.bailleur.adresseAffichee, 'Adresse à compléter');
      expect(const QuittancePartie(nom: 'x', adresse: '  ').adresseAffichee, kQuittanceAdresseManquante);
    });
    test('bandeau d\'aperçu : seulement pour le locataire, adresse manquante', () {
      final sans = data(rec());
      final avec = data(rec(), adrBailleur: '1 rue A 14000 Caen');
      // Le locataire (autre que le bailleur 'o') voit le bandeau si ça manque…
      expect(
        quittanceAfficheBandeauAdresseBailleur(sans, viewerId: 'l', ownerId: 'o'),
        isTrue,
      );
      // … pas si l'adresse est là, ni pour le bailleur lui-même.
      expect(
        quittanceAfficheBandeauAdresseBailleur(avec, viewerId: 'l', ownerId: 'o'),
        isFalse,
      );
      expect(
        quittanceAfficheBandeauAdresseBailleur(sans, viewerId: 'o', ownerId: 'o'),
        isFalse,
      );
      expect(
        kQuittanceAdresseBailleurBandeauLocataire,
        'L\'adresse du bailleur n\'est pas renseignée : demandez-lui de la '
        'compléter pour que ce document soit une quittance complète',
      );
    });
    test('lieu d\'émission absent → « Fait le »', () {
      expect(data(rec(), ville: null).lieuDateLabel, 'Fait le 03/12/2026');
    });
    test('reçu de dépôt : sans valeur de quittance', () {
      final d = data(rec(notes: 'Dépôt de garantie (caution)', echeance: DateTime(2026, 12, 1)));
      expect(d.titre, 'Reçu de dépôt de garantie');
      expect(d.corps, contains('dépôt de garantie'));
      expect(d.corps, isNot(contains('donne quittance')));
      expect(d.mentions, [kRecuDepotSansValeurQuittance]);
      expect(d.mentions.single, contains('pas valeur de quittance'));
    });
    test('reçu partiel : somme reçue ≠ montant, solde restant', () {
      final d = data(rec(statut: 'a_recevoir', montantRecu: 200, paiement: DateTime(2026, 11, 15)));
      expect(d.titre, 'Reçu de paiement partiel');
      expect(d.corps, contains('${montantEnChiffres(200)} (deux cents euros)'));
      expect(d.corps, contains('dont le montant total est de ${montantEnChiffres(450)}'));
      expect(d.corps, isNot(contains('donne quittance')));
      expect(d.mentions.first, 'Solde restant dû : ${montantEnChiffres(250)}.');
      expect(d.mentions.last, kRecuPartielSansValeurQuittance);
    });
    test('plusieurs locataires', () {
      expect(quittanceNoms(['A', 'B']), 'A et B');
      expect(quittanceNoms(['A', 'B', 'C']), 'A, B et C');
      expect(quittanceNoms([]), 'le locataire');
    });
    test('ligne sans droit à un document → null', () {
      expect(
          QuittanceData.from(rec(statut: 'a_recevoir'),
              bailleur: const QuittancePartie(nom: 'x'),
              locataires: const [],
              emisLe: DateTime(2026, 12, 3)),
          isNull);
    });
  });

  group('boutons dans l\'onglet Recettes', () {
    testWidgets('« Quittance » / « Reçu » seulement sur les lignes éligibles', (tester) async {
      await initializeDateFormatting('fr_FR');
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      RecetteModel l(int id, {String? notes, String statut = 'a_recevoir', double? recu}) =>
          RecetteModel(
            id: id,
            ownerId: 'o',
            locataireId: 'l',
            montant: 450,
            dateEcheance: DateTime(2026, 12, 1),
            statut: statut,
            notes: notes,
            montantRecu: recu,
            datePaiement: statut == 'recu' ? DateTime(2026, 12, 2) : null,
            createdAt: DateTime(2026, 11, 1),
          );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RecettesTab(
            recettes: [
              l(1, statut: 'recu'), // quittance
              l(2, notes: 'Dépôt de garantie', statut: 'recu'), // reçu dépôt
              l(3, recu: 100), // reçu partiel
              l(4), // rien d'encaissé → aucun bouton
              l(5, notes: 'Décompte de vétusté', statut: 'recu'), // autre
            ],
            onAjouter: () {},
            onRefresh: () async {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final labels = tester
          .widgetList<DocumentPdfButton>(find.byType(DocumentPdfButton))
          .map((b) => b.label)
          .toList()
        ..sort();
      expect(labels, ['Voir la quittance', 'Voir le reçu', 'Voir le reçu']);
    });
  });
}
