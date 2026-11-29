# Audit de sécurité — HabitaFrance (2026-11)

> **Statut : terminé (2026-11-10).** Audit statique de la base de production
> (`eyrjmgmaqefhytschwkn`, lecture seule via MCP), des edge functions (repo +
> versions déployées), de l'app Flutter, du dépôt et des workflows.
> Aucune valeur secrète n'est recopiée ici : seuls les emplacements sont cités.
>
> Correctifs SQL : [`security_fixes_pending.sql`](security_fixes_pending.sql)
> (non appliqués — à intégrer en migration, tester en local, puis Coolify/prod).

## Légende des statuts

- **Corrigé (code)** — corrigé dans le dépôt (Flutter ou `backend/supabase/functions/`), **déploiement des edge functions à faire**.
- **SQL en attente** — correctif dans `security_fixes_pending.sql`.
- **Corrigé (session principale)** — traité par la session principale.
- **Action manuelle** — seul l'utilisateur peut le faire (secrets, panneau Auth…).
- **Risque accepté** — justifié ci-dessous.

## Tableau des constats

| ID | Sév. | Où | Impact | Scénario d'exploitation | Statut |
|---|---|---|---|---|---|
| C0 | Critique | `public.handle_new_auth_user()` (trigger `auth.users`) + `guard_roles_privilegies()` | Création publique d'un compte `super_admin`/`admin_systeme`/`admin_groupe` actif | `supabase.auth.signUp(..., data:{type_code:'super_admin'})` ; `guard_roles_privilegies` laisse passer car `auth.uid()` est nul pendant le signup | **Corrigé (session principale)** — migration `20261109234934_fix_signup_role_escalation.sql` |
| C1 | Critique | edge `invite-locataire`, mode `resend` | Prise de contrôle de **n'importe quel compte** (y compris super admin / propriétaires) | Un propriétaire — même **inactif** (inscription gratuite, en attente) — envoie `{resend:true, userId:<victime>, email:<attaquant>}` : le mot de passe de la victime est remplacé et le mot de passe temporaire part à l'adresse de l'attaquant. Les UUID des propriétaires sont publics (`Immeubles.owner_id`, SELECT `true` pour `anon`). Version déployée (v26) identique au dépôt. | **Corrigé (code)** — destinataire = e-mail réel lu dans `auth.users`, autorisation par relation avec la cible, appelant actif obligatoire |
| C2 | Critique | edge `invite-locataire` (create/resend), paramètre `redirectTo` | Vol du mot de passe temporaire → prise de contrôle du compte invité | `redirectTo` fourni par l'appelant devient la base du lien `?email=…&temp=<mdp>` envoyé par le SMTP légitime : un gestionnaire malveillant fait pointer le lien vers son domaine et récupère le mot de passe au clic | **Corrigé (code)** — allowlist d'origines (`APP_URL` + secret `ALLOWED_REDIRECT_ORIGINS` + localhost) ; sinon repli sur `APP_URL`. **Action manuelle** : définir le secret |
| C3 | Critique | RLS `Users_Client.users_client_update` (`id = auth.uid()`) + GRANT UPDATE sur toutes les colonnes | Escalade/traversée de locataire (tenant) et contournement du modèle payant — **vecteur distinct de C0** | Tout compte fait `PATCH Users_Client?id=eq.<soi>` avec : `entreprise_id=<autre entreprise>` → `current_user_entreprise_id()` ouvre Immeubles/Factures/Fournisseurs (IBAN)/Visites/EDL/`can_access_edl` de l'autre société ; `group_id=<super_admins>` → hérite des permissions du groupe ; `active=true` → un propriétaire en attente s'auto-active (contournement du paiement). `prevent_role_self_escalation` ne protège que `type_user_id`. | **SQL en attente** (§1) |
| A1 | Haute | RLS `etat_de_lieux.locataire_update_accepte` | Falsification d'un document contractuel | Le locataire peut modifier **toutes** les colonnes de son EDL : `situation` (dé-finaliser), `montant`, dates du bail, `proprietaire_signature_url`, `bail_proprietaire_*`, `bail_resilie_*`, `actif`, `proprietaire_id`… | **SQL en attente** (§2) — liste blanche de colonnes + signatures immuables |
| A2 | Haute | Storage `documents_edl_update` / `documents_edl_delete` (`can_access_edl`) | Altération de la signature de l'autre partie / suppression de preuves | Le chemin de la signature matérialisée (`etat_de_lieux/{id}/signatures/proprietaire-<ts>.png`) est lisible dans l'EDL ; le locataire (ou un preneur) peut l'écraser (upsert) ou supprimer photos/observations du propriétaire | **SQL en attente** (§3) — UPDATE/DELETE réservés au propriétaire de l'objet (`owner_id`) ; bucket `documents` limité aux images + taille |
| A3 | Haute | RLS `Messages.participant_insert_messages` | Spam/phishing ciblé vers n'importe quel utilisateur | `recipient_id` n'est pas lié à la contrepartie de la demande : quiconque a une demande insère un message vers un UUID arbitraire, qui le voit (SELECT `recipient_id = uid`) | **SQL en attente** (§4) |
| A4 | Haute | RPC `search_locataires` | Moisson des e-mails/téléphones de **tous** les locataires (RGPD) | Tout propriétaire, même inactif, appelle la RPC avec `''`, `a`, `b`… (20 par appel) → nom + e-mail + téléphone ; `%`/`_` non échappés | **SQL en attente** (§5) — appelant actif, ≥ 3 caractères, résultats complets seulement pour les locataires liés ; e-mail exact sinon |
| A5 | Haute | RLS `Demandes_Contact.proprietaire_update_demande` | Accès au profil d'un locataire arbitraire | Le propriétaire peut changer `locataire_id` d'une demande de son immeuble vers n'importe quel UUID → `demande_counterpart_profiles` et la messagerie lui ouvrent le profil (défaut « tout visible » pour un locataire) | **SQL en attente** (§6) — colonnes d'identité immuables, cohérence chambre/immeuble |
| M10 | Moyenne | `Recettes` / `vetuste_decompte` (policies `owner_all_*`) | Faux « à payer » dans l'espace Finances d'un locataire arbitraire | `locataire_id` / `etat_de_lieux_id` libres à l'INSERT tant que `owner_id = uid` | **SQL en attente** (§13) |
| M11 | Moyenne | Edge functions — dépendance `npm:nodemailer@6` (résout 6.10.1) | ~20 avis GitHub (dont **high**) : analyse d'adresses permettant la livraison vers un domaine non prévu (GHSA-mm7p-fcc7-pg87, GHSA-cc9r-2j5m-2m83…), injections CRLF/SMTP, ReDoS | Adresses saisies par des utilisateurs (`email` d'invitation, `invite_email` des rendez-vous) passent par l'analyseur | **Corrigé (code)** — épinglé `npm:nodemailer@10.2.1` (publié le 22/10, `npm audit` propre) ; `supabase-js` épinglé `npm:@supabase/supabase-js@2.118.0` au lieu de `esm.sh/@2` flottant |
| M1 | Moyenne | `etat_de_lieux` INSERT/UPDATE propriétaire + `etat_de_lieux_preneurs` | Lecture du profil complet et des **garants** (revenus, IBAN) d'un locataire arbitraire | Un propriétaire **actif** qui connaît un UUID de locataire (cf. A4) crée un EDL brouillon `locataire_id=<cible>` ou un preneur → `proprietaire_can_read_linked_locataires` + `proprietaire_read_garants*` | **Risque accepté (provisoire)** — c'est la fonctionnalité « rattacher un locataire existant » ; atténué par A4. Recommandation produit : consentement du locataire avant rattachement |
| M2 | Moyenne | Triggers `set_entreprise_from_owner` / `set_immeuble_entreprise` / `set_edl_entreprise` + policies UPDATE | Injection de lignes dans l'espace d'une autre entreprise | Les triggers ne remplissent `entreprise_id` que s'il est NULL : un INSERT/UPDATE avec `entreprise_id=<autre>` passe (WITH CHECK ne teste que `owner_id`) → l'immeuble/facture/EDL apparaît chez l'autre société | **SQL en attente** (§7) |
| M3 | Moyenne | RPC `notify_edl_proprietaire` / `notify_edl_locataire` + `NotificationCard` | Phishing in-app (liens Markdown) | `p_type`/`p_title`/`p_body` libres ; le corps est rendu en Markdown et `onTapLink` ouvrait **tout** schéma (`javascript:`, `data:`…) | **Corrigé (code)** pour les liens (http/https/mailto seulement) + **SQL en attente** (§8 : liste blanche de types, longueurs) |
| M4 | Moyenne | edge `record-signature-audit` | Faux journal de preuve | `role` fourni par le client : un locataire enregistre une entrée « proprietaire » ; IP prise dans la partie gauche (falsifiable) de `x-forwarded-for` | **Corrigé (code)** — rôle déduit de l'EDL, IP via `cf-connecting-ip`/`x-real-ip` |
| M5 | Moyenne | edge `manage-user-auth` | Un `admin_groupe` peut bannir / changer le mot de passe d'un autre admin de la même entreprise ; appelant inactif accepté ; mot de passe minimum 6 | — | **Corrigé (code)** — admin_groupe limité aux locataires/propriétaires, appelant actif, minimum 8 |
| M6 | Moyenne | edge `invite-locataire` (create) | `invited_by_proprietaire_id` arbitraire ; en-tête `To:` construit avec `fullName` brut (injection de destinataires) ; erreurs internes renvoyées | — | **Corrigé (code)** |
| M7 | Moyenne | edge `notify-edl` (event `a_signer`) | Fuite des e-mails des colocataires entre eux | Tous les destinataires dans un seul `To:` | **Corrigé (code)** — un envoi par destinataire |
| M8 | Moyenne | `CREDENCIAIS.md` (local, ignoré par git, jamais commité) | Mots de passe **faibles** de comptes de **production** (super admin, admin de groupe) | Devinables / réutilisés | **Action manuelle** — changer ces mots de passe, activer « leaked password protection » et une longueur minimale ≥ 10 dans Auth |
| M9 | Moyenne | Lien d'activation `?email&temp` (`my_app.dart`) | Mot de passe temporaire dans l'URL (historique, logs) ; « login CSRF » vers un compte de l'attaquant | — | **Corrigé (code)** partiellement : déconnexion si le compte n'est pas en `needs_completion`. Recommandation : passer aux liens GoTrue (invite/recovery, expirants) |
| B1 | Basse | Fonctions SECURITY DEFINER exécutables par `anon` (advisor 0028) | Oracle (ex. `has_permission(uuid, key)`, `user_effective_permission_ids(uuid)`, fonctions-trigger appelables) | Énumération des permissions d'un UUID | **SQL en attente** (§9) — `chambre_disponibilite` / `chambre_equipements_annonce` restent publiques |
| B2 | Basse | `touch_user_payment_methods`, `touch_platform_settings` | `search_path` mutable (advisor 0011) | — | **SQL en attente** (§10) |
| B3 | Basse | GRANT par défaut `TRUNCATE/TRIGGER/REFERENCES` à `anon`/`authenticated` | Défense en profondeur (non exposé par PostgREST) | — | **SQL en attente** (§11) |
| B4 | Basse | `edl_additions_open()` | Fenêtre « additions » fixée à 1 mois, ignore `avenant_window_days` (désalignement UI/RLS) | — | **SQL en attente** (§12) |
| B5 | Basse | `RLS email_exists` / `phone_exists` | Oracle d'existence pour un propriétaire **inactif** | — | **SQL en attente** (§5) |
| B6 | Basse | edge `notify-proprietaire` (`verify_jwt:false`) | Spam de la boîte admin pendant 15 min après une inscription, y compris pour un compte **locataire** | — | **Corrigé (code)** — n'annonce que les propriétaires inactifs |
| B7 | Basse | edge `notify-rendezvous` | Relais SMTP vers une adresse libre (`invite_email`) pour tout propriétaire actif, sans limite | — | **Risque accepté** (fonctionnalité) — recommandation : quota par propriétaire |
| B8 | Basse | Workflows GitHub | Actions tierces épinglées par tag (pas par SHA) avec `contents: write` | Compromission d'une action tierce | **Action manuelle** (recommandation) |
| B9 | Info | Historique git | Seule la clé **anon** apparaît (commits `gh-pages`) — publique par conception | — | Rien à faire. Ne jamais mettre de secret dans `.env.*` (embarqué dans le bundle web) |
| B10 | Info | Advisor Auth | « Leaked password protection » désactivée | — | **Action manuelle** |

## Divergences constatées repo ↔ prod

- `CLAUDE.md` affirme que l'INSERT de `Messages` vérifie `demande_est_acceptee` ; en prod la policy ne vérifie que `can_access_demande` (et pas `recipient_id`).
- Edge functions comparées au déploiement : voir § « Edge functions » ci-dessous.

## Tests dynamiques (Supabase LOCAL, 2026-11-10)

Comptes `sec-*@test.local` créés puis **supprimés** (ainsi que l'immeuble, l'EDL,
la demande, les messages, l'audit et l'objet Storage de test). Aucun test contre
Coolify ni la prod.

**Vulnérabilités confirmées sur le schéma actuel (identique à la prod) :**

| ID | Résultat |
|---|---|
| C3 | Propriétaire **inactif** : `PATCH Users_Client {active:true, group_id:3}` → **200**, le compte devient actif et membre du groupe `super_admins` |
| A1 | Locataire : `PATCH etat_de_lieux {situation:'finalise', montant:1, bail_proprietaire_signature_url:'doc:forged'}` → **200** |
| A2 | Locataire : `PUT` (upsert) puis `DELETE` sur `documents/etat_de_lieux/{id}/signatures/proprietaire-1.png` → **200 / 200** |
| A3 | Locataire : `INSERT Messages` vers un UUID sans rapport → **201** |
| A5 | Propriétaire : `PATCH Demandes_Contact {locataire_id:<autre locataire>}` → **200** |
| A4 | Propriétaire : `rpc/search_locataires ''` → renvoie **tous** les locataires (e-mail + téléphone) |

**Correctifs code (edge functions servies à chaud par l'edge-runtime local) :**

| Test | Résultat |
|---|---|
| C1 — propriétaire inactif, `resend` vers la victime | `403 Compte inactif.` |
| C1 — propriétaire actif, `resend` sur un compte qu'il n'a pas invité | `403 Vous n'avez pas autorité sur ce compte.` — mot de passe de la victime intact |
| C1 — `resend` sur son propre invité (email du corps = adresse tierce) | 200 ; destinataire = e-mail réel du compte. Un inviteur ne peut renvoyer que tant que l'invitation est **en attente** (`needs_completion`) |
| M6 — `create` avec `proprietaireId=<autre>` | `invited_by_proprietaire_id` = appelant |
| M4 — locataire déclare `role:'proprietaire'` | `403 Rôle incohérent` ; rôles légitimes → 200 |
| M5 — propriétaire appelle `manage-user-auth set_password` | `403 Interdit` |
| M11 — démarrage des 9 fonctions avec les nouvelles dépendances | OK (réponses applicatives attendues) ; `nodemailer@10.2.1` vérifié hors réseau (`streamTransport`) : `to:{name,address}` → enveloppe = la seule adresse réelle |

**SQL en attente (`security_fixes_pending.sql`) exécuté dans une transaction
`ROLLBACK` sur le local** (rien n'est resté appliqué), avec simulation des JWT
(`request.jwt.claims`) :

| § | Résultat |
|---|---|
| §1 | auto-modification `entreprise_id` / `active` / `group_id` → **refusée** ; `full_name`/`theme_preference` → OK ; super admin `active`/`group_id` d'un autre → OK ; admin_groupe `_assignToCompany` + `setMemberActive` → OK ; admin_groupe → groupe `super_admins` → **refusé** |
| §2 | locataire : `situation`, `montant` → **refusés** ; `caution_mode` → OK ; acceptation avant finalisation → **refusée** ; acceptation + signature après finalisation → OK ; ré-écriture de la signature → **refusée** ; propriétaire édite toujours → OK |
| §4 | message vers un tiers → **refusé** ; vers la contrepartie → OK |
| §5 | `''` → seulement les locataires liés ; `'a'` (< 3) → 0 ; e-mail exact d'un non-lié → trouvé ; appelant inactif → 0 ; `email_exists` inactif → `Accès refusé` |
| §6 | changement de `locataire_id` → **refusé** ; changement de `statut` → OK |
| §7 | INSERT/UPDATE avec `entreprise_id` d'une autre entreprise → réécrit à la valeur du propriétaire |
| §9 | lecture anonyme de toutes les tables publiques + `chambre_disponibilite` / `chambre_equipements_annonce` → OK ; `rpc/is_super_admin` en anon → refusé |
| §12 | fenêtre « additions » ouverte selon `avenant_window_days` |
| §13 | recette vers un locataire sans contrat / EDL étranger → **refusée** |

Compatibilité des nouvelles dépendances : `npm:nodemailer@10.2.1` +
`npm:@supabase/supabase-js@2.118.0` chargés sous **Deno 2.1.4** (version de
l'edge-runtime v1.77.8) dans un conteneur jetable sur le réseau du stack local :
envoi SMTP réel vers Mailpit **accepté** (`to:{name,address}` → seule l'adresse
réelle en destinataire). Le chemin STARTTLS (port 587 de prod) n'est pas couvert
par ce test : faire un envoi de contrôle (Maintenance → Services → « Test
d'envoi d'e-mail ») juste après le déploiement. En cas de souci SMTP, repli
possible : `npm:nodemailer@6.10.1` (épinglé) — les correctifs C1/C2/M4–M7/B6 ne
dépendent pas de la version de nodemailer.

Vérifications de non-régression du SQL côté app :
- §8 : `notify_edl_locataire` réservé au bailleur — l'unique appel potentiellement
  côté locataire (`ensureBailGarant`) n'est atteint que pour `role != 'locataire'`
  (`runSignerBailFlow`) et dans `DocumentationPage` (propriétaire) ; les appels
  sont de toute façon en `try/catch` (best-effort).
- §2 : côté locataire, le bouton « Enregistrer » n'appelle pas `_saveEdl`
  (branche `_isLocataire` séparée) et `ObservationsEdlDatasource` n'écrit pas dans
  `etat_de_lieux` → seules les colonnes de la liste blanche sont écrites.

Non testé dynamiquement : §3 (policies Storage — compilées sans erreur ;
l'exploitation A2 est, elle, confirmée), allowlist `redirectTo` (le SMTP n'est
pas configuré en local, le lien n'est pas observable).

## Edge functions : dépôt ↔ déploiement

Comparées octet par octet (contenu renvoyé par `get_edge_function`) :
`invite-locataire` v26, `manage-user-auth` v5, `record-signature-audit` v1,
`delete-account` v5 → **identiques** au dépôt (avant correctifs) ;
`notify-proprietaire` v10 → identique hors commentaires.
Non comparées : `notify-edl` v8, `notify-rendezvous` v2, `notify-activation` v1,
`log-connection` v2 (dates de déploiement cohérentes avec le dépôt).
`verify_jwt` actuel à **préserver** au déploiement : `invite-locataire` true,
`delete-account` true, `log-connection` true, `record-signature-audit` true,
`manage-user-auth` false, `notify-edl` false, `notify-rendezvous` false,
`notify-proprietaire` false, `notify-activation` false.

## Fichiers modifiés par cet audit

- `backend/supabase/functions/invite-locataire/index.ts` — C1, C2, M6 (+ dépendances)
- `backend/supabase/functions/manage-user-auth/index.ts` — M5
- `backend/supabase/functions/record-signature-audit/index.ts` — M4
- `backend/supabase/functions/notify-edl/index.ts` — M7
- `backend/supabase/functions/notify-proprietaire/index.ts` — B6
- `backend/supabase/functions/{delete-account,log-connection,notify-activation,notify-rendezvous}/index.ts` — M11 (versions épinglées)
- `frontend/lib/utils/safe_link.dart` (nouveau) + `frontend/test/utils/safe_link_test.dart` (nouveau) + `frontend/lib/presentation/widgets/notification_card.dart` — M3
- `frontend/lib/presentation/my_app.dart` — M9
- `frontend/lib/presentation/users/admin/utilisateurs_admin_page.dart` — minimum 8 caractères aligné sur `manage-user-auth`
- `docs/infra/security_fixes_pending.sql` (nouveau)

Validation : `fvm flutter analyze` → aucun problème ; `fvm flutter test --concurrency=2` → 472 tests OK.

## Actions manuelles (utilisateur)

1. **Déployer** les 9 edge functions modifiées en conservant leur `verify_jwt`
   (liste ci-dessus). Le code corrigé de `invite-locataire` (C1) est le plus urgent.
2. **Secrets edge** (prod + Coolify) : `APP_URL` = URL réelle du front, et
   `ALLOWED_REDIRECT_ORIGINS` = origines supplémentaires (ex. domaine Coolify),
   séparées par des virgules. `https://rhayonne.github.io` est autorisé par défaut.
   Sans ces secrets, un `redirectTo` non listé retombe sur `APP_URL`.
3. **Intégrer `security_fixes_pending.sql`** en migration → local → Coolify → prod
   (C3 en priorité : contournement du paiement et traversée d'entreprise).
4. **Mots de passe** : changer ceux des comptes listés dans `CREDENCIAIS.md`
   (super admin, admin de groupe) — ils sont faibles ; ne plus les noter en clair.
5. **Auth (panneau Supabase prod + Coolify)** : activer *Leaked password
   protection*, longueur minimale ≥ 10 (config locale : `minimum_password_length = 6`),
   et envisager des exigences de complexité ; aligner ensuite les validateurs
   Flutter (inscription, `CompleterInscriptionPage`, login).
6. **Workflows** : épingler `peaceiris/actions-gh-pages`, `softprops/action-gh-release`,
   `subosito/flutter-action` par SHA de commit (ils tournent avec `contents: write`).
7. **CLAUDE.md** : mettre à jour la section `invite-locataire` (resend : e-mail
   réel du compte, autorité sur la cible, appelant actif, allowlist `redirectTo`).

## Risques acceptés / recommandations produit

- **M1** — rattacher un locataire existant à un EDL donne au propriétaire la
  lecture de son profil et de ses garants (revenus, IBAN). C'est la
  fonctionnalité ; §5 réduit fortement la découverte d'UUID. Recommandé : un
  consentement du locataire avant rattachement.
- **M9** — le lien d'activation transporte le mot de passe temporaire en clair
  dans l'URL et n'expire pas. Recommandé : liens GoTrue (`generateLink`
  invite/recovery), à usage unique et expirants.
- **B7** — `notify-rendezvous` envoie vers une adresse libre : ajouter un quota.
- `CORS *` sur les edge functions : acceptable (authentification par jeton
  Bearer, pas de cookie).
- `Platform_Settings` lisible par tout utilisateur connecté (adresses e-mail
  d'administration) — faible.
- `delete-account` ne vérifie que les contrats où l'appelant est **locataire** ;
  un propriétaire peut supprimer son compte avec des contrats actifs (intégrité
  des données plutôt que sécurité). Par ailleurs la FK
  `Users_Client.invited_by_proprietaire_id` sans `ON DELETE SET NULL` empêche de
  supprimer un propriétaire qui a invité des locataires (constaté en local).
- `flutter_markdown` est abandonné par l'équipe Flutter (remplaçant :
  `flutter_markdown_plus`) — pas de vulnérabilité connue, à migrer.
- Dépendances Dart : rien de critique (`pub outdated` : 3 directes en retard
  d'une majeure, aucune alerte connue).

---

## Addendum 17/11/2026 — campagne E2E « colocation » (corrections de sécurité)

> Tout ceci est **corrigé en LOCAL uniquement** ; Coolify et cloud n'ont pas encore les migrations
> (`20261116*`/`20261117*`, ordre et pré-requis dans `DEV_LOCAL.md` § « Migrations E2E 11/2026 »).

| Sujet | Avant | Maintenant |
|---|---|---|
| **Notifications lisibles par un tiers** (W0-1) | Les policies `notifications_select/update/delete` se fondaient sur `proprietaire_id` (qui n'est pas toujours le destinataire : candidat propriétaire, bailleur d'une notif locataire) et le SELECT avait `OR is_super_admin()` → fuite/altération entre comptes, le super admin lisait tout | Migration `20261116000100` : policies legacy supprimées, seules `recipient_*_notifications` (`recipient_id = auth.uid()`) ; `recipient_id` des lignes legacy rattrapé ; `listByOwner` = alias de `listForRecipient` |
| **Mot de passe temporaire dans l'e-mail et dans l'URL** (W0-2) | `invite-locataire` envoyait `…/?email=…&temp=…` (mot de passe valable jusqu'au changement, donc lien « non expirant ») | Lien GoTrue `recovery` **à usage unique** (`generateLink`), expirant (`otp_expiry`), jamais renvoyé dans une réponse ni journalisé ; « Renvoyer » invalide l'ancien lien ; les liens `?temp=` hérités ne sont plus émis |
| **Échéances générées côté client** (W0-4) | Dépendait de la session du propriétaire (RLS `owner_all_recettes`) | Trigger/fonctions `SECURITY DEFINER` idempotents, `EXECUTE` limité (core interne ; RPC `authenticated` avec garde) |
| **Adresse et IBAN du bailleur** (W2-2/W2-3) | Absents / `User_Payment_Methods` propriétaire seul | Accès **étroit par RPC** (`bail_parties_adresses`, `bailleur_payment_methods`) ; les tables restent fermées |
| **Documents d'identité** (F1/F2) | Pas de stockage | Coffre privé `coffre/<uid>/…`, RLS la plus étroite (pas de super admin/entreprise), **anti-collecte** : le propriétaire ne lit qu'après **signature du locataire** (`signature_audit`) et jusqu'à la sortie finalisée ; candidature = consentement par document, révocable |
| **Archive du contrat** (F11) | — | `Contrat_Archives` immuable **même pour `service_role`** ; seule issue `archive_maintenance_delete` (SQL direct `postgres`) ; EDL archivés gelés (triggers + policies restrictives) |
| **Vérification du mot de passe actuel** (W1-4) | Client Supabase éphémère → diffusait `SIGNED_OUT` à l'utilisateur principal (web) | POST direct à `/auth/v1/token?grant_type=password`, sans état d'authentification |

**Dette / à décider** : les fichiers `coffre/` ne sont **pas** supprimés par `delete-account` (RGPD) ; `Contrat_Archives` n'a pas de FK (survit à la suppression d'un compte/immeuble) ; accès « support » aux archives ; e-mail de relance inexistant ; polices Google dans les PDF (RGPD, `WEB_RESSOURCES_LOCALES.md`).

