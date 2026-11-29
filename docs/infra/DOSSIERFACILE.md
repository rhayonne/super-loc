# DossierFacile — import du dossier complet (F7)

> Rédigé le 29/11/2026. Branche `fix/e2e-colocation-2026-11`. Périmètre : **DossierFacile uniquement** (Visale hors périmètre).

## 1. Ce qui a été fait (import manuel, fonctionne sans partenariat)

Le locataire télécharge le PDF **« dossier complet »** depuis son espace
<https://www.dossierfacile.logement.gouv.fr> et l'importe dans « Mon dossier ».

- **Base** : migration `backend/supabase/migrations/20261129000100_coffre_type_dossierfacile.sql` — une ligne dans
  `Document_Types_Reference` : `dossierfacile_pdf`, « Dossier complet DossierFacile (PDF) », catégorie `locataire`,
  `multiple = false`, `ordre = 80`. `ON CONFLICT DO NOTHING` (idempotente). **Appliquée uniquement en LOCAL** ;
  pendante pour Coolify et le cloud (ordre habituel : `supabase db reset` local → Coolify → cloud).
  **Aucune RLS ni aucun garde de F1/F2 n'a été touché.**
- **UI** : bloc « **Importer mon DossierFacile** » dans `MonDossierPage` (texte explicatif, bouton « Ouvrir
  DossierFacile » → `launchUrl`, case du PDF avec Ajouter / Remplacer / supprimer via `CoffreSlotTile`).
  Le type est **facultatif** : il n'apparaît pas dans « Mes documents », ne compte pas dans « N / M fournis »
  et ne fait pas « manquer » un document dans le résumé de la candidature (`DocumentTypeRef.isDossierFacile`).
- **Validation du fichier** : extension `.pdf` + contenu réel `%PDF` (`DocumentRules.sniffMime`) côté client, puis le
  chemin d'envoi du coffre (`DocumentsLocataireDatasource.upload` : ≤ 10 Mo, sniff du MIME, rollback du storage).
- **Candidature (F2)** : le document est proposé comme n'importe quel autre, **jamais coché d'office**
  (`buildDossierChoices`, inchangé).
- **Tests** : `frontend/test/presentation/mon_dossier_page_test.dart`, `frontend/test/data/document_locataire_test.dart`,
  `frontend/test/data/candidature_test.dart`, `backend/supabase/tests/coffre_documents_rls.sql` (cas T11a–T11e).

### ⚠️ Sélecteur de PDF — à brancher
Le sélecteur actuel du coffre (`image_picker`) ne choisit **que des images**. Le bloc utilise donc
`pickPdfFile()` (`frontend/lib/utils/pdf_picker.dart`), qui **lève `UnsupportedError`** tant que la dépendance n'est pas
ajoutée (la UI affiche alors « La sélection d'un PDF n'est pas encore disponible dans cette version »).
Pour l'activer : `fvm flutter pub add file_selector` puis remplacer le corps de `pickPdfFile` (extrait dans le
commentaire du fichier ; `uniformTypeIdentifiers: ['com.adobe.pdf']` est obligatoire sur iOS). À valider sur web,
Android et iOS. Cette même fonction réglera la dette « sans sélecteur de PDF » du coffre (PATTERNS L5).

## 2. Confidentialité (RGPD)

- Le PDF DossierFacile contient des **données sensibles** : identité, revenus, avis d'imposition et, le cas échéant,
  ceux du **garant**. Il suit **exactement** le régime de tout document du coffre : bucket privé, jamais en cache,
  RLS du dossier propre du locataire.
- Accès du propriétaire : (1) **candidature** (F2) — consentement explicite, par candidature et par document,
  révocable ; (2) **après la signature de l'état des lieux d'entrée par le locataire** (F1, `can_read_locataire_document`,
  qui **ne filtre pas par type**) jusqu'à la fin du contrat. Le texte affiché dans l'application dit les deux.
  (La formulation « accès seulement si partagé dans une candidature » aurait été inexacte pour (2).)
- **Point d'attention** : ce fichier agrège des pièces du garant dans un document de catégorie `locataire` ; la
  séparation par garant du coffre (`garant_id`, types `garant_*`) ne s'applique pas à son contenu. Question de
  produit ouverte : faut-il l'exclure de l'accès F1 (ne le partager qu'en candidature) ? Non fait — cela demanderait de
  modifier la RLS de F1.
- Dette connue inchangée : `delete-account` n'efface pas les fichiers du coffre (RGPD à traiter) ; ce PDF en fait partie.
- DossierFacile (opéré par l'État) reste responsable de son propre traitement ; HabitaFrance ne stocke que la copie
  que le locataire choisit d'importer.

## 3. Ce qui manque pour « DossierFacile Connect » (intégration officielle, **pendante**)

Non faisable aujourd'hui. Prérequis côté partenaire (portail <https://partenaire.dossierfacile.logement.gouv.fr>) :

1. **Charte de partenaire** signée.
2. **Plan d'Assurance Sécurité (PAS)** fourni et validé.
3. **Identifiants de pré-production** (client OAuth/SSO) puis de production.

Points techniques à confirmer **sur la doc officielle** (cités de mémoire, non vérifiés — *à vérifier sur la doc
officielle*) : `GET /dfc/api/v1/settings` (paramètres du partenaire) et `POST /dfc/tenant/profile` (profil locataire
après consentement). Le flux serait OAuth/OpenID Connect (SSO) : redirection du locataire vers DossierFacile,
consentement, retour avec un jeton, récupération du dossier ou d'un lien de vérification, **stockage des secrets
côté edge function** (jamais dans le client ni le repo). Quand les accès seront obtenus : edge function dédiée
(`verify_jwt` + validation du JWT à la main), table de consentement et, idéalement, stockage du lien de dossier
plutôt que de la copie PDF (moins de données sensibles chez nous).
