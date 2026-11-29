import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/locataire_parcours.dart';

void main() {
  group('Réserves — fenêtre', () {
    test('dernier jour inclus = finalisation + N - 1', () {
      expect(
        reserveWindowLastDay(DateTime(2026, 11, 1), 30),
        DateTime(2026, 11, 30),
      );
      expect(
        reserveWindowLastDay(DateTime(2026, 11, 15), 7),
        DateTime(2026, 11, 21),
      );
      // Passage de mois/année géré par DateTime.
      expect(
        reserveWindowLastDay(DateTime(2026, 12, 20), 30),
        DateTime(2027, 1, 18),
      );
    });

    test('pas de date de départ ou « Sans avenant » → null', () {
      expect(reserveWindowLastDay(null, 30), isNull);
      expect(reserveWindowLastDay(DateTime(2026, 11, 1), 0), isNull);
    });

    test('EDL non finalisé', () {
      final t = reserveWindowText(
        finalise: false,
        open: false,
        windowDays: 30,
      );
      expect(t, contains('dès que'));
      expect(t, isNot(contains('30')));
    });

    test('ouverte, avec date : « jusqu\'au JJ/MM/AAAA » calculé des vrais jours',
        () {
      final t = reserveWindowText(
        finalise: true,
        open: true,
        windowDays: 15,
        dateFinalisation: DateTime(2026, 11, 1),
      );
      expect(t, 'Vous pouvez ajouter des réserves jusqu\'au 15/11/2026.');
      // Une seule formulation : jamais « 1 mois » / « 30 jours » en dur.
      expect(t, isNot(contains('mois')));
    });

    test('ouverte, finalisé non signé : durée réelle, pas de date', () {
      final t = reserveWindowText(finalise: true, open: true, windowDays: 7);
      expect(t, contains('pendant 7 jours'));
    });

    test('terminée / sans fenêtre', () {
      expect(
        reserveWindowText(
          finalise: true,
          open: false,
          windowDays: 30,
          dateFinalisation: DateTime(2026, 9, 1),
        ),
        contains('30/09/2026'),
      );
      expect(
        reserveWindowText(finalise: true, open: false, windowDays: 0),
        contains("Aucune période de réserves"),
      );
    });

    test('pastille du tableau', () {
      expect(reserveChipLabel(29), 'Réserves : 29 j');
    });
  });

  group('Réserves — murs', () {
    test('7 choix, clés = wall_key existants, Général = null', () {
      expect(kReserveWalls.length, 7);
      expect(
        kReserveWalls.map((w) => w.key),
        ['fond', 'gauche', 'droit', 'porte', 'sol', 'plafond', null],
      );
      expect(kReserveWalls.last.label, 'Général');
      // Jamais « divers » : cela atterrirait dans l'onglet Divers.
      expect(kReserveWalls.any((w) => w.key == 'divers'), isFalse);
    });

    test('l\'onglet Réserves est le 6e (index 5)', () {
      expect(kReservesTabIndex, 5);
    });
  });

  group('Plan en lecture seule — aide', () {
    test('locataire, fenêtre ouverte, avant signature → lien vers Réserves',
        () {
      final h = roomReadOnlyHint(
        isLocataire: true,
        finalise: true,
        reservesOpen: true,
      );
      expect(h.canOpenReserves, isTrue);
      expect(h.help, contains('avant de signer'));
      expect(h.help, contains('« Réserves »'));
      expect(h.tapMessage, contains('« Réserves »'));
    });

    test('locataire, déjà signé → même lien, sans « avant de signer »', () {
      final h = roomReadOnlyHint(
        isLocataire: true,
        finalise: true,
        reservesOpen: true,
        signed: true,
      );
      expect(h.canOpenReserves, isTrue);
      expect(h.help, isNot(contains('avant de signer')));
    });

    test('pas de lien vers Réserves quand on ne peut rien y ajouter', () {
      final nonFinalise = roomReadOnlyHint(
        isLocataire: true,
        finalise: false,
        reservesOpen: false,
      );
      final terminee = roomReadOnlyHint(
        isLocataire: true,
        finalise: true,
        reservesOpen: false,
      );
      final proprio = roomReadOnlyHint(
        isLocataire: false,
        finalise: true,
        reservesOpen: true,
      );
      for (final h in [nonFinalise, terminee, proprio]) {
        expect(h.canOpenReserves, isFalse);
        expect(h.tapMessage, startsWith('Lecture seule'));
      }
    });
  });

  group('Tableau de bord', () {
    test('à jour seulement si RIEN n\'est en attente', () {
      final s = summarizeDashboard(
        edlToSign: 0,
        bailToSign: 0,
        missingDossier: 0,
        unreadNotifs: 0,
      );
      expect(s.upToDate, isTrue);
      expect(s.title, 'Vous êtes à jour ✓');
      expect(s.cta, DashboardCta.search);
      expect(s.ctaLabel, 'Rechercher une location');
    });

    test('une case obligatoire décochée suffit à ne pas être « à jour »', () {
      final s = summarizeDashboard(
        edlToSign: 0,
        bailToSign: 0,
        missingDossier: 1,
        unreadNotifs: 0,
      );
      expect(s.upToDate, isFalse);
      // Une seule catégorie : UNE phrase (pas « 1 élément en attente » puis
      // « 1 élément … » dessous).
      expect(s.title, '1 élément à compléter');
      expect(s.detail, isEmpty);
      expect(s.cta, DashboardCta.completeDossier);
      // Libellé par défaut = destination réelle (Mon Profil), pas « dossier ».
      expect(s.ctaLabel, 'Compléter mon profil');
    });

    test('le libellé du bouton nomme la destination réelle', () {
      final s = summarizeDashboard(
        edlToSign: 0,
        bailToSign: 0,
        missingDossier: 2,
        unreadNotifs: 0,
        dossierCtaLabel: 'Créer ma signature',
      );
      expect(s.ctaLabel, 'Créer ma signature');
      // Le libellé n'est repris que pour la tâche « dossier ».
      expect(
        summarizeDashboard(
          edlToSign: 1,
          bailToSign: 0,
          missingDossier: 2,
          unreadNotifs: 0,
          dossierCtaLabel: 'Créer ma signature',
        ).ctaLabel,
        "Relire et signer l'état des lieux",
      );
    });

    test('jamais de redondance titre/détail', () {
      for (final s in [
        summarizeDashboard(edlToSign: 0, bailToSign: 0, missingDossier: 3, unreadNotifs: 0),
        summarizeDashboard(edlToSign: 2, bailToSign: 0, missingDossier: 0, unreadNotifs: 0),
        summarizeDashboard(edlToSign: 0, bailToSign: 0, missingDossier: 0, unreadNotifs: 4),
      ]) {
        expect(s.detail, isEmpty, reason: s.title);
        expect(s.title, isNot(contains('en attente')));
      }
      final multi = summarizeDashboard(
          edlToSign: 1, bailToSign: 0, missingDossier: 3, unreadNotifs: 0);
      expect(multi.title, '4 éléments en attente');
      expect(multi.detail, contains('3 éléments à compléter'));
    });

    test('priorité du bouton : EDL > bail > dossier > recherche', () {
      expect(
        summarizeDashboard(
          edlToSign: 1,
          bailToSign: 1,
          missingDossier: 2,
          unreadNotifs: 0,
        ).cta,
        DashboardCta.signEdl,
      );
      expect(
        summarizeDashboard(
          edlToSign: 0,
          bailToSign: 1,
          missingDossier: 2,
          unreadNotifs: 0,
        ).cta,
        DashboardCta.signBail,
      );
      expect(
        summarizeDashboard(
          edlToSign: 0,
          bailToSign: 0,
          missingDossier: 2,
          unreadNotifs: 3,
        ).cta,
        DashboardCta.completeDossier,
      );
      // Seules des notifications : rien d'actionnable → la recherche reste.
      expect(
        summarizeDashboard(
          edlToSign: 0,
          bailToSign: 0,
          missingDossier: 0,
          unreadNotifs: 2,
        ).cta,
        DashboardCta.search,
      );
    });

    test('compteur, pluriels et détail', () {
      final s = summarizeDashboard(
        edlToSign: 1,
        bailToSign: 2,
        missingDossier: 3,
        unreadNotifs: 1,
      );
      expect(s.count, 7);
      expect(s.title, '7 éléments en attente');
      expect(s.detail, contains('1 état des lieux à signer'));
      expect(s.detail, contains('2 baux à signer'));
      // « état des lieux » est invariable au pluriel ; jamais « EDL » côté locataire.
      expect(
        summarizeDashboard(
          edlToSign: 2, bailToSign: 0, missingDossier: 0, unreadNotifs: 0,
        ).title,
        '2 états des lieux à signer',
      );
      expect(s.detail, isNot(contains('EDL')));
      expect(s.ctaLabel, "Relire et signer l'état des lieux");
      expect(s.detail, contains('3 éléments à compléter'));
      expect(s.detail, contains('1 notification non lue'));
    });

    test('garant exigé seulement si un bail est « avec garant »', () {
      expect(garantRequired(const []), isFalse);
      expect(garantRequired(const [null, null]), isFalse);
      expect(garantRequired(const [false]), isFalse);
      expect(garantRequired(const [false, true]), isTrue);
    });
  });

  group('Carte « Baux à signer »', () {
    test('bailleur déjà signé + date de début + nom', () {
      expect(
        bailToSignSubtitle(
          dateDebutBail: DateTime(2026, 12, 1),
          bailleurNom: 'Marie Durand',
          bailleurSigned: true,
        ),
        'À signer avant le 01/12/2026 — Marie Durand a déjà signé',
      );
    });

    test('bailleur déjà signé sans nom connu', () {
      expect(
        bailToSignSubtitle(
          dateDebutBail: DateTime(2026, 12, 1),
          bailleurSigned: true,
        ),
        'À signer avant le 01/12/2026 — Le bailleur a déjà signé',
      );
    });

    test('bailleur pas encore signé → texte neutre, jamais d\'affirmation', () {
      final t = bailToSignSubtitle(
        dateDebutBail: DateTime(2026, 12, 1),
        bailleurNom: 'Marie Durand',
        bailleurSigned: false,
      );
      expect(t, 'À signer avant le 01/12/2026');
      expect(t, isNot(contains('déjà signé')));
      expect(
        bailToSignSubtitle(bailleurSigned: false),
        'À signer',
      );
    });
  });
}
