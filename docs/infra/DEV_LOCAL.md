# Bases de données : local (Docker) · Coolify · cloud

> Mis en place le 10/11/2026. Les trois bases ont **exactement la même structure**
> (vérifié par empreintes de catalogue : colonnes, fonctions, policies, triggers,
> index, contraintes, RLS, grants, buckets, cron, publication realtime —
> 12/12 catégories identiques). Le local et le Coolify ne contiennent **aucune
> donnée métier** : seulement les tables de référence et le super admin.
>
> ⚠️ **Écart connu (10/11/2026)** : le local et le Coolify ont en plus la migration
> `20261110060000_security_fixes_audit_2026_11` (audit de sécurité) ; le **cloud ne l'a
> pas encore** (application refusée à l'écran de permission — à appliquer à la main,
> voir `docs/infra/SECURITY_AUDIT_2026-11.md`). Jusque-là, la parité 12/12 vaut entre
> local et Coolify, et le cloud a une migration de retard.
>
> ⚠️ **Écart connu (17/11/2026)** : la campagne E2E « colocation » a ajouté **15 migrations**
> (`20261116000100` … `20261117000800`, voir § « Migrations E2E 11/2026 » plus bas) **appliquées
> uniquement en LOCAL**. Ni le Coolify ni le cloud ne les ont : la parité 12/12 est rompue tant que
> l'utilisateur ne les a pas déployées (aucun déploiement n'a été fait par la campagne).

## Choisir la base (`DB_TARGET`)

| Cible | Où | Usage |
|---|---|---|
| `local` | Docker sur la machine (`supabase start`) | **Développement — cible par défaut en dev** |
| `online` | Supabase self-hosted sur **Coolify** (projet « Super Loc », env `prod`) | Base en ligne, rarement |
| `cloud` | Supabase cloud historique (`la_coloc`) | Cible du build **prod** tant que Coolify n'a pas de HTTPS |
| `pg` | **Nouveau backend** (Postgres + PostgREST + backend Java) derrière le gateway `infra/docker/gateway` | Migration E6+ — voir `docs/infra/FRONT_ARQUITETURA.md` § « E6 » (Storage/Realtime pas encore là) |

Priorité : `--dart-define=DB_TARGET=…` › clé `DB_TARGET` du `.env.dev`/`.env.prod` › défaut (`local` en dev, `cloud` en prod).
Les URL/clés **publiques** (anon) des trois cibles sont dans `.env.dev` / `.env.prod` (non versionnés).
⚠️ `.env` est un asset embarqué : changer de cible = **rebuild**.

```bash
fvm flutter run -d chrome --web-port 44785                          # base locale
fvm flutter run -d chrome --web-port 44785 --dart-define=DB_TARGET=online   # Coolify
fvm flutter run -d chrome --web-port 44785 --dart-define=DB_TARGET=pg       # nouveau backend (sandbox)
```

Alvo `pg` : levantar o sandbox + `api` + Mailpit + gateway (`sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml --profile mail --profile gateway up -d mailpit api gateway"`), URL do app = `http://127.0.0.1:${GATEWAY_PORT:-54431}`. Contrato do cliente: `scripts/api/e6_contract.sh`.

## Base locale (Docker)

Prérequis : Docker Desktop démarré (`systemctl --user start docker-desktop`), Supabase CLI (`~/.local/bin/supabase`, v2.122.0).

| Commande | Effet |
|---|---|
| `supabase start` | démarre le stack (Postgres 17, Auth, REST, Realtime, Storage, Edge, Studio, Mailpit) |
| `supabase stop` | arrête **en gardant les données** |
| `supabase status` | URL et clés locales |
| `supabase db reset` | ⚠️ efface la base locale, réapplique `backend/supabase/migrations/` + `backend/supabase/seed.sql` → **recréer le super admin** ensuite |

- Studio : http://127.0.0.1:54323 · e-mails de test (Mailpit) : http://127.0.0.1:54324 · API : http://127.0.0.1:54321
- RAM : `analytics` et `vector` sont désactivés dans `backend/supabase/config.toml` (inutiles en dev). **`scripts/supabase_light.sh`** relance le stack sans `studio`, `postgres-meta` ni `imgproxy` (conteneurs 1 544 → 849 Mio, edge runtime inclus ; `--studio` pour réactiver Studio ; sans imgproxy les miniatures retombent sur l'original). Les données sont conservées. Analyse complète (dont le coût de Docker Desktop, ~4,3 Go sur l'hôte) : [POSTGRES_PUR_VS_SUPABASE.md](POSTGRES_PUR_VS_SUPABASE.md).

### Super admin

Compte : `superadmin@habitafrance.local` (mot de passe communiqué à part, jamais écrit dans le dépôt).

**Comptes de test (base LOCALE uniquement, créés le 10/11/2026)** — mot de passe de test `123456`, valable seulement sur le Supabase Docker :

| E-mail | Type | État |
|---|---|---|
| `locataire@habitafrance.local` | `locataire` | actif |
| `proprietaire@habitafrance.local` | `proprietaire` | actif (activé à la main — un proprietaire inscrit naît inactif) |

⚠️ `supabase db reset` les efface (le seed n'insère aucun utilisateur) — les recréer via l'API admin de GoTrue (même démarche que `scripts/create_superadmin.py`).

```bash
# local
eval "$(supabase status -o env | grep -E '^(API_URL|SERVICE_ROLE_KEY|ANON_KEY)=' \
  | sed -E 's/^API_URL=/export SUPABASE_URL=/; s/^SERVICE_ROLE_KEY=/export SUPABASE_SERVICE_KEY=/; s/^ANON_KEY=/export SUPABASE_ANON_KEY=/')"
python3 scripts/create_superadmin.py        # demande le mot de passe (saisie masquée)

# Coolify
set -a; . ~/.config/coolify/supabase-habitafrance.env; set +a
python3 scripts/create_superadmin.py
```

## Supabase sur Coolify

- Panneau : https://nov-aon.com → projet « Super Loc » → env `prod` → service `supabase-habitafrance` (uuid `cdunt9h2uwm6xa4thutzlco5`), Postgres **17.6** (comme le cloud).
- API : `http://supabasekong-cdunt9h2uwm6xa4thutzlco5.51.255.163.204.sslip.io` (**HTTP**).
- Secrets (clé service_role, mot de passe Postgres, login Studio) : `~/.config/coolify/supabase-habitafrance.env` (chmod 600, hors dépôt). Jeton API Coolify : `~/.config/coolify/token`.
- Appliquer les nouvelles migrations (idempotent, saute celles déjà enregistrées) :
  ```bash
  set -a; . ~/.config/coolify/supabase-habitafrance.env; set +a
  python3 scripts/apply_migrations_remote.py
  ```
  Passe par Kong `/pg/query` (pg-meta, clé service_role) — Postgres n'est pas exposé publiquement.

### À faire pour l'utiliser depuis le site en production (HTTPS)
Une page HTTPS (GitHub Pages) ne peut pas appeler une API HTTP. Créer dans Cloudflare un enregistrement DNS
(ex. `supabase.nov-aon.com` → `51.255.163.204`), puis dans Coolify remplacer le domaine du service par
`https://supabase.nov-aon.com:8000`, mettre à jour `SUPA_URL_ONLINE`, et passer `DB_TARGET` à `online` dans `.env.prod` / `deploy.yml`.

### Non répliqué sur Coolify (pas du « schéma »)
- `Platform_Settings` (e-mails de contact, vides).
- Valeurs SMTP (variables `SMTP_*` du service, **vides**) — voir « Edge functions » ci-dessous : elles servent à la fois à l'Auth et aux fonctions.

## Edge functions

Les 10 fonctions de `backend/supabase/functions/*/index.ts` (9 + `send-quittance`, ajoutée le 17/11) (fichier unique chacune, imports `npm:` uniquement)
tournent dans les trois cibles. `verify_jwt` reproduit le cloud (`list_edge_functions`) :

| `verify_jwt = true` (passerelle) | `verify_jwt = false` (la fonction contrôle elle-même l'appelant, ou est publique) |
|---|---|
| `invite-locataire`, `delete-account`, `log-connection`, `record-signature-audit` | `manage-user-auth`, `notify-edl`, `notify-rendezvous`, `notify-activation`, `notify-proprietaire` (publique : appelée juste après `signUp`, sans session), **`send-quittance`** (JWT validé à la main ; `config.toml` : `verify_jwt = false`) |

### Local (Docker)

- `supabase start` sert automatiquement `backend/supabase/functions` : http://127.0.0.1:54321/functions/v1/<nom>.
  Les modifications du code sont prises à chaud (`policy = "per_worker"`).
- Secrets : **`backend/supabase/functions/.env`** (ignoré par git, `chmod 600`) — SMTP vers **Mailpit**
  (`SMTP_HOST=inbucket`, port 1025 ; Mailpit n'annonce pas AUTH donc nodemailer ne s'authentifie pas,
  mais `SMTP_USER`/`SMTP_PASS` doivent être non vides à cause de la garde « SMTP non configuré »),
  `DEV_TEST_EMAIL` vide, `ALLOWED_REDIRECT_ORIGINS` = `APP_URL` = `http://localhost:44785`.
  Les e-mails envoyés arrivent dans http://127.0.0.1:54324.
- `verify_jwt` par fonction : sections `[functions.<nom>]` de `backend/supabase/config.toml`.
- ⚠️ Le `.env` et `config.toml` sont lus **au `supabase start`** (injectés dans le conteneur
  `supabase_edge_runtime_habitafrance`) : `docker restart` ne les recharge pas. Après modification :
  `supabase stop && supabase start` (les données sont conservées ; jamais `db reset` pour ça).
- Smoke test (n'envoie rien, ne crée rien) :
  ```bash
  eval "$(supabase status -o env | grep '^ANON_KEY=' | sed 's/^ANON_KEY=/export LOCAL_ANON=/')"
  python3 scripts/deploy_functions_coolify.py smoke --base-url http://127.0.0.1:54321 --anon-key-env LOCAL_ANON
  ```

### Coolify — publier / republier

```bash
python3 scripts/deploy_functions_coolify.py --dry-run   # ce qui changerait (diff du compose, fichiers)
python3 scripts/deploy_functions_coolify.py             # publie, redémarre si besoin, vérifie, smoke test
python3 scripts/deploy_functions_coolify.py smoke       # smoke test seul
```

Idempotent : à relancer **après chaque modification d'une fonction** (rien ne change → pas de redémarrage).
Ce que fait le script (détails dans son en-tête) :
1. sauvegarde le compose et `main/index.ts` (`~/.cache/habitafrance/coolify-backups`, ou `--backup-dir`) ;
2. crée les variables du service manquantes (sans jamais écraser une valeur renseignée) ;
3. ajoute au conteneur `supabase-edge-functions` une entrée `environment` par variable (`SMTP_HOST=${SMTP_HOST}`…)
   et un **bind de fichier** par fonction (`./volumes/functions/<nom>/index.ts` → `/home/deno/functions/<nom>/index.ts`) ;
4. pousse le **contenu** de chaque `index.ts` par l'API `PATCH /services/{uuid}/storages`
   (Coolify ignore `content:` du compose pour un fichier déjà connu — c'est l'API qui fait foi) ;
5. remplace `main/index.ts` (routeur du edge-runtime) par une version qui n'accepte **que** les fonctions publiées
   (404 sinon) et applique `verify_jwt` **par fonction** (le template Coolify n'a qu'un `VERIFY_JWT` global, à `false`) ;
   OPTIONS (preflight CORS) n'est jamais soumis au JWT ;
6. `POST /restart` (l'API ne sait redémarrer que le service entier — ~1 min de coupure), attend qu'il soit sain,
   **restaure** compose + `main/index.ts` sinon ; puis vérifie le contenu publié et lance le smoke test.

URL : `http://supabasekong-cdunt9h2uwm6xa4thutzlco5.51.255.163.204.sslip.io/functions/v1/<nom>`.

#### Variables à renseigner dans Coolify (service `supabase-habitafrance` → Environment Variables)

| Variable | État | Rôle |
|---|---|---|
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS` | **vides — à remplir** | SMTP partagé : Auth (GoTrue) **et** fonctions. Tant qu'ils sont vides, les fonctions répondent « SMTP non configuré » (aucun e-mail). |
| `SMTP_FROM` | vide (facultatif) | ex. `HabitaFrance <no-reply@…>` ; vide → `HabitaFrance <SMTP_USER>` |
| `FORM_NEW_PROPRIETAIRE` | vide (facultatif) | destinataire des avis « nouveau propriétaire » ; vide → e-mail du super admin |
| `DEV_TEST_EMAIL` | vide — **laisser vide en prod** | adresse de test autorisée pour le détournement `mailTo` |
| `APP_URL` | `https://rhayonne.github.io/super-loc/` | liens des e-mails (activation, manuel) |
| `ALLOWED_REDIRECT_ORIGINS` | `https://rhayonne.github.io,http://localhost:44785` | origines acceptées pour `redirectTo` (comparées par origine) |
| `FUNCTIONS_VERIFY_JWT` | vide (= `false`) | `true` force la vérification du JWT pour **toutes** les fonctions — ne pas activer (casserait `notify-proprietaire`) |

Après avoir modifié une variable : redémarrer le service (bouton Restart, ou `--force-restart`).

## Migrations

- `backend/supabase/migrations/` = historique **réel** du prod (123 fichiers exportés, md5 identiques) + 6 migrations « pont » qui recréent ce qui avait été fait hors historique (via SQL editor) + `20261110000000_parity_with_prod` + correctifs ultérieurs.
- `backend/supabase/migrations_legacy/` = anciennes migrations du dépôt (divergeaient du prod) — archive, ne plus utiliser.
- **Avant tout `supabase db push` vers le cloud** : `supabase migration repair --status applied 20260530131000 20260616154000 20260625122000 20260625213000 20260702073000 20260703161000 20261110000000` (ces versions n'existent pas dans l'historique du cloud).
- Nouvelle migration : la créer dans `backend/supabase/migrations/`, tester avec `supabase db reset` en local, puis appliquer sur Coolify (`apply_migrations_remote.py`) et sur le cloud.

### Migrations E2E 11/2026 — à appliquer sur Coolify puis cloud (RIEN n'a été exécuté)

> Branche `fix/e2e-colocation-2026-11`. **Locales seulement** à ce jour. Appliquer **dans l'ordre strict des
> noms de fichier** (`ls backend/supabase/migrations | awk '$0>="20261116"'`) : plusieurs dépendent des précédentes.
> Coolify : `python3 scripts/apply_migrations_remote.py` (applique les manquantes, une fois chacune, arrêt au
> premier échec). Cloud : voir le § précédent (`supabase migration repair` d'abord ; **pas de `db reset`**).
> Les 14 premières sont figées ; `20261118000100` (recherche de locataires invités, 18/11) est la 16e ; `20261117000800` a été ajoutée en parallèle le 17/11 (W4-3, e-mail de
> quittance) — **relister le dossier au moment du déploiement** (d'autres fichiers peuvent s'ajouter, par
> ex. un `…000700`).

| # | Migration | Contenu | Dépend de | Effet sur les données existantes |
|---|---|---|---|---|
| 1 | `20261116000100_notifications_destinataire_uniquement` | Supprime les policies `notifications_*` historiques ; ne restent que `recipient_*_notifications` | — | **UPDATE** : `recipient_id := proprietaire_id` là où NULL |
| 2 | `20261116010000_generer_echeances_bail` | `bail_months_count`, `generate_bail_echeances_core`/`generate_bail_echeances`, trigger `trg_generate_bail_echeances` | — | ⚠️ **Rattrapage final : INSERT de `Recettes`** pour tous les EDL d'entrée dont le bail est déjà signé des deux côtés (dépôt + loyers manquants). N'insère rien sur Coolify (aucune donnée métier) ; **ne concerne que le cloud** |
| 3 | `20261116020000_notifications_bail` | `Notifications.demande_id`, types `bail_a_signer`/`bail_signe`, `notify_bail_echeances_creees`, **redéfinit** `generate_bail_echeances_core`, `notify_nouvelle_demande` | 2 | — |
| 4 | `20261116030000_users_client_adresse` | `Users_Client.adresse/code_postal/ville` + RPC `bail_parties_adresses` | — | — |
| 5 | `20261116040000_bailleur_payment_methods` | RPC `bailleur_payment_methods` | — | — |
| 6 | `20261116050000_recettes_paiement_detail` | `Recettes.mode_paiement`, `montant_recu` + 3 CHECK | — | Aucun (colonnes nouvelles, NULL sur l'existant : les 3 CHECK passent) |
| 7 | `20261116060000_notify_quittance_disponible` | `Notifications.recette_id`, RPC `notify_quittance_disponible` | 6 | — |
| 8 | `20261116070000_relances_automatiques` | `Proprietaire_Settings`, `Recettes.rappel_envoye_at/derniere_relance_at`, `process_echeances_relances()`, **job pg_cron** | 6 (`montant_recu`) et 7 (`recette_id`) | Planifie un job quotidien (voir pré-requis pg_cron) |
| 9 | `20261117000100_meubles_reference_electromenager_complet` | Catégorie « Électroménager » + 9 électroménagers usuels dans `Meubles_Reference` | — | **INSERT** idempotent (réaligne les séquences ; ne modifie ni ne supprime rien) |
| 10 | `20261117000200_vetuste_bareme_lecture_locataire` | `can_read_vetuste_bareme`, policies `linked_read_vetuste_bareme` / `vetuste_bareme_insert_not_locataire` | — | — |
| 11 | `20261117000300_coffre_documents` | `Document_Types_Reference` (12 lignes semées), `Documents_Locataire`, `can_read_locataire_document`, policies table **et `storage.objects`** | — | ⚠️ **UPDATE `storage.buckets`** : `documents` accepte désormais `application/pdf` (pour tout le bucket, EDL compris) |
| 12 | `20261117000400_archive_contrat` | `Contrat_Archives` immuable, `edl_est_archive`, `edl_additions_open` (redéfinie), triggers `trg_create_contrat_archive`/`trg_zz_guard_archived_edl`, policies restrictives `archive_gel_*`, `archive_maintenance_delete` | — | Aucune (la table naît vide ; **les contrats déjà terminés ne sont pas archivés rétroactivement**) |
| 13 | `20261117000500_edl_historique_piece` | `etat_de_lieux_historique`, RPC `edl_candidats_historique` | **12** (`edl_est_archive` dans les policies) | — |
| 14 | `20261117000600_candidature_dossier` | `Candidature_Documents`, `can_read_candidature_*`, policies (table + storage), **redéfinit** `notify_nouvelle_demande` | **11** et 3 | — |
| 15 | `20261117000800_recettes_email_quittance` | `Recettes_Email_Quittance` (RLS sans policy), `claim_quittance_email`/`release_quittance_email` (service_role) | — | — |
| 16 | `20261118000100_search_locataires_invites` | `search_normalize(text)` (interne, sans EXECUTE API) ; **`DROP` + recrée `search_locataires`** : recherche sans accents/par mots, nouvelle colonne `invitation_en_attente` (invité par l'appelant, non activé) ; droits recréés (`revoke` anon/PUBLIC, `grant` authenticated) | — (repart de `20261110060000`) | Aucune. ⚠️ Le type de retour change (colonne ajoutée) : les clients qui lisent la RPC ignorent la colonne en trop ; appliquer la migration **avant** de déployer le front qui affiche le selo |

**Pré-requis à vérifier AVANT d'appliquer**
- **pg_cron** (migration 8) : `select 1 from pg_extension where extname='pg_cron';`. Absente → l'activer (Dashboard →
  Database → Extensions, ou `create extension pg_cron`) **puis** (ré)appliquer la migration 8 (idempotente) ; sinon le
  job `echeances-relances-auto` n'est **pas** planifié (un `NOTICE` le dit, la migration réussit quand même). Contrôle
  après coup : `select jobname, schedule from cron.job;`. Le job tourne `0 5,6 * * *` UTC et n'agit que s'il est 7 h à Paris.
- **`Recettes`** (migration 2) : `select relforcerowsecurity from pg_class where oid = 'public."Recettes"'::regclass;`
  doit être `false` ; **aucun index unique** n'existe sur `Recettes` → si le prod contient des échéances saisies à la
  main pour un bail signé, le rattrapage peut créer des **doublons** (il compare `etat_de_lieux_id` + `date_echeance` +
  `notes` ; relire les lignes existantes avant).
- **Sauvegarde** avant la migration 2 (insertions) et 1 (update de `recipient_id`).
- **Édition des fonctions** : `git status` montre que les **9 fonctions** `backend/supabase/functions/*` diffèrent de `HEAD` (plus
  `send-quittance` nouvelle) — se fier au `--dry-run` du déployeur (`deploy_functions_coolify.py --dry-run`), pas à une liste.

**Secrets / configuration à poser (aucun n'a été modifié en Coolify/cloud)**

| Cible | Quoi |
|---|---|
| Secrets des fonctions (Coolify : variables du service `supabase-habitafrance` ; cloud : `supabase secrets set`) | **`APP_URL`** (racine de l'app, sans `/` final : liens des e-mails `notify-edl` — absent ou non http(s) ⇒ e-mails **sans lien**) ; **`ACTIVATION_LINK_TTL_SECONDS=86400`** (texte du lien d'invitation) ; `ALLOWED_REDIRECT_ORIGINS` doit contenir l'origine de l'app ; `DEV_TEST_EMAIL` **vide en prod** |
| GoTrue — durée des liens (`otp_expiry`) | **86400 s (24 h)** — local : `backend/supabase/config.toml` (`otp_expiry = 86400`) ; **Coolify : `GOTRUE_MAILER_OTP_EXP=86400`** ; cloud : Dashboard → Auth → « Email OTP expiration ». **À aligner avec `ACTIVATION_LINK_TTL_SECONDS`** (le secret n'influence que le texte de l'e-mail) |
| GoTrue — validité de la **session PKCE** (`flow_state`) | Le lien « Mot de passe oublié » n'aboutit que si la session PKCE ouverte à la demande est encore valide quand on clique : GoTrue la périme au bout de **5 min par défaut** (`flow_state_expired`, HTTP 422, indépendamment de `otp_expiry`). **Coolify : variable `GOTRUE_EXTERNAL_FLOW_STATE_EXPIRY_DURATION`** (ex. `1h`) sur le service GoTrue/auth ; cloud : pas de réglage exposé dans le Dashboard (à vérifier / ticket support). **Local : pas de clé équivalente dans `backend/supabase/config.toml`** (CLI 2.122.0 : aucune clé `flow_state*` dans le schéma de config — vérifié ; ne pas en inventer une) → la valeur par défaut de 5 min s'applique en local. Le texte de l'e-mail (`backend/supabase/templates/recovery.html`) et de la page « lien expiré » disent donc « ouvrez ce lien rapidement (dans les minutes qui suivent), dans le même navigateur » **sans promettre de durée chiffrée** |
| GoTrue — URL de redirection | Ajouter l'URL de l'app **avec `?recovery=1`** (ex. `https://rhayonne.github.io/super-loc/?recovery=1`) aux `additional_redirect_urls` / « Redirect URLs » (le lien « Mot de passe oublié » et l'invitation en dépendent) |
| GoTrue — modèle d'e-mail `recovery` | Reprendre l'objet et le HTML FR de `backend/supabase/templates/recovery.html` (`[auth.email.template.recovery]` en local) dans les modèles d'e-mail du Coolify / du cloud — sinon l'e-mail de réinitialisation reste en anglais |

**Edge functions à (re)déployer** — en conservant le `verify_jwt` actuel de chacune
- **`notify-edl`** (`verify_jwt: false`, JWT validé à la main) et **`invite-locataire`** (`verify_jwt: true`) : obligatoires
  (nouveaux événements `bail_a_signer`/`bail_signe`, lien `recovery` à usage unique, plus de mot de passe temporaire).
- **`send-quittance`** (**nouvelle**, `verify_jwt: false`, JWT validé à la main) — dossier de fonction neuf : sur Coolify
  `deploy_functions_coolify.py` la **découvre** (glob `backend/supabase/functions/*/index.ts`), **mais** son dict `VERIFY_JWT` est écrit
  à la main et ne la contient pas → elle serait publiée en `verify_jwt=true` avec un avertissement. **Ajouter
  `"send-quittance": False` au dict avant de publier** (non fait : le script n'a pas été modifié). En **local** il faut
  redémarrer le edge runtime (`supabase stop && supabase start`).
- Les autres fonctions (`delete-account`, `log-connection`, `manage-user-auth`, `notify-activation`, `notify-proprietaire`,
  `notify-rendezvous`, `record-signature-audit`) apparaissent modifiées dans `git status` : comparer au déployé avant de décider.
  Rappel : `record-signature-audit` écrit la table `signature_audit` dont dépend l'accès au coffre (F1) — il doit tourner en
  service role.
- Cloud : `supabase functions deploy <nom>` ou MCP `deploy_edge_function`, **sans** changer le `verify_jwt` (table du § Edge functions).

**Front web (GitHub Pages) — règles de déploiement**
- Publier **tout** `build/web` (`index.html`, `flutter_bootstrap.js`, `flutter_service_worker.js`, `version.json`, `main.dart.js`).
- **Incrémenter `version:` dans `frontend/pubspec.yaml` à chaque déploiement** : le cache-busting et le bandeau « Une nouvelle
  version est disponible » lisent `version.json` (version+build).
- Ne pas retirer `serviceWorkerSettings` de `frontend/web/flutter_bootstrap.js` ni passer `--pwa-strategy=none` (le worker de nettoyage
  guérit les anciens clients). GitHub Pages sert `max-age=600` : prévoir jusqu'à 10 min de décalage.
- CanvasKit local : `--no-web-resources-cdn` (déjà dans `deploy.yml`) ; polices : voir [WEB_RESSOURCES_LOCALES.md](WEB_RESSOURCES_LOCALES.md)
  (7 `.ttf` manquants + `--dart-define=FONTS_BUNDLED=true` ; les PDF chargent encore Noto Sans depuis Google).

**Vérifications après application** (lecture seule)
- `select count(*) from "Recettes" where etat_de_lieux_id is not null;` avant/après la migration 2 (nombre d'insertions du rattrapage).
- `select count(*) from "Notifications" where recipient_id is null;` doit valoir 0 après la migration 1.
- `select jobname, schedule, active from cron.job;` (job `echeances-relances-auto`).
- Tests SQL rejouables **en local uniquement** (transaction annulée) : `backend/supabase/tests/*.sql` — `notifications_rls`,
  `echeances_bail`, `notifications_bail`, `users_client_adresse`, `bailleur_payment_methods`, `recettes_paiement`,
  `notify_quittance`, `relances_auto`, `vetuste_bareme_rls`, `coffre_documents_rls`, `archive_contrat`,
  `edl_historique_piece`, `candidature_dossier_rls`, `recettes_email_quittance` (⚠️ plusieurs exigent les comptes QA
  locaux ; `notifications_bail.sql` T27 échoue à cause des **données** de test, pas du code).
- Rien de tout cela n'est à lancer en prod sans l'accord de l'utilisateur ; les RLS/RPC de l'audit `SECURITY_AUDIT_2026-11.md` restent à appliquer en premier sur le cloud.
