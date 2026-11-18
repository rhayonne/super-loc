# ⭐ COMPTES DE TEST — à RÉUTILISER à chaque test

> Décision du propriétaire du projet (15/11/2026) : ces comptes sont **fictifs, réservés aux tests**, marqués `user_metadata.qa_test_account = true`. À chaque campagne de test (E2E, UI, régression), **utiliser ces mêmes utilisateurs** — ne pas en inventer d'autres.
> Après un `supabase db reset` (efface les utilisateurs) : `python3 -I scripts/qa/seed_test_users.py [--with-locataires]` (base locale uniquement, idempotent).

# Briefing commun — test E2E « colocation » (LOCAL UNIQUEMENT)

> ⚠️ Comptes et données **fictifs**, valables **uniquement** sur la base locale (Supabase Docker, `127.0.0.1:54321`).
> Jamais de test sur `online` (Coolify) ni `cloud` (production). E-mails : Mailpit http://127.0.0.1:54324.

## Règles
1. **Tester, ne pas corriger** : aucune modification du code, aucun commit/stash, jamais `supabase db reset`.
2. Agir comme un **utilisateur non technique** : pas de SQL, pas de DevTools pour « aider » l'app. Si une étape est impossible par l'UI, c'est une **friction à consigner**, pas un détour à contourner (sauf blocage total : le noter et prévenir).
3. Chaque friction → une ligne dans `findings-<persona>.md` : `ID · Écran · Étape · Attendu · Observé · Gravité (Bloquant/Majeur/Mineur/Suggestion) · Repro · Preuve`.
4. Vérifier au 1er chargement (onglet Réseau) que les appels vont bien vers `127.0.0.1:54321`.
5. App : build web servi sur **http://localhost:44785** (propriétaire) ou **http://127.0.0.1:44785** (locataire 1) — origines distinctes = sessions distinctes (localStorage).
   Flutter web dessine sur un canvas : activer la sémantique (`flt-semantics-placeholder`) pour `read_page`/`find`, sinon captures d'écran + coordonnées.

## Scénario
Colocation **meublée**, 2 chambres, bail **individuel**, **12 mois** par locataire.
- Immeuble : « Résidence Les Tilleuls », 24 rue Saint-Pierre, 14000 Caen — Appartement, 78 m², location meublée **Oui**, durée 12 mois, dépôt de garantie 1 mois.
- Chambre 1 « Chambre Jardin » 14 m², 420 €/mois · Chambre 2 « Chambre Rue » 16 m², 450 €/mois.
- Entrée en vigueur : **01/12/2026** → fin **30/11/2027**.

## Comptes (LOCAL ONLY)
| Rôle | E-mail | Mot de passe | Tél. |
|---|---|---|---|
| Super admin QA | qa-admin@habitafrance.local | <mot de passe QA local : voir scripts/qa/seed_test_users.py> | — |
| Propriétaire — Camille Dubois | camille.dubois.qa@habitafrance.local | <mot de passe QA local : voir scripts/qa/seed_test_users.py> | 06 12 00 00 01 |
| Locataire 1 — Lucas Martin | lucas.martin.qa@habitafrance.local | <mot de passe QA local : voir scripts/qa/seed_test_users.py> | 06 12 00 00 02 |
| Locataire 2 — Sofia Bernard | sofia.bernard.qa@habitafrance.local | (mot de passe temporaire reçu par e-mail, puis <mot de passe QA local : voir scripts/qa/seed_test_users.py>) | 06 12 00 00 03 |
Garants fictifs : Marc Martin (père de Lucas), Hélène Bernard (mère de Sofia).

## Astuces de pilotage (découvertes au spike)
- Après chaque chargement de page : `javascript_tool` → `document.querySelector('flt-semantics-placeholder')?.click()` pour activer l'arbre d'accessibilité, puis `read_page` (filter: interactive).
- **Saisie : cliquer le champ par COORDONNÉES** (capture d'écran → coordonnées), puis `type`. Cliquer par `ref` ne donne pas le focus.
- La touche Entrée n'envoie pas le formulaire de connexion : cliquer « Se connecter ».
- Photos de test : /tmp/claude-1000/-home-rhay-GitHub-la-coloc-lacoloc-front/fbb1878a-f0d4-4e23-94d1-bc0f1fb1c2b7/scratchpad/photos/*.jpg (immeuble_facade, chambre_jardin, chambre_rue, sejour, cuisine). Utiliser `file_upload` sur l'input fichier si possible ; sinon noter la limite.
- Résolution : captures à scale 0.5 pour économiser le contexte ; `zoom` pour lire un détail.
- Premier réflexe en cas d'erreur à l'écran : capture + `read_console_messages` (pattern « error|exception »).

## Exigences du rapport final (demande utilisateur, 15/11/2026)
Le rapport (PT-BR, termes d'UI en français) doit contenir, en plus des constats :
1. **Facilité d'utilisation** : note 1-5 par étape/écran (clarté, nb de clics, risque d'erreur), pour le propriétaire ET les locataires.
2. **Conseils d'amélioration de l'utilisabilité** (concrets, priorisés).
3. **Pour chaque erreur/bug : une piste de correction** (cause probable + fichier/fonction du code où regarder — lecture seule, ne rien modifier).
Les agents doivent donc, pour chaque friction : noter la note de facilité (1-5) et, si possible, repérer le code concerné (Grep/Read) pour proposer le correctif.
