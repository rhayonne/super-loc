# Postgres « pur » ou Supabase ? — analyse (29/11/2026)

## Conclusão (3 linhas)
1. **Ne pas migrer vers Postgres pur** : l'app dépend de 5 briques Supabase (auth, REST, storage, realtime, edge functions) qu'il faudrait **réécrire** ; le gain RAM réel est ~0,7 Go, obtenable sans migration.
2. **Le vrai poste de RAM n'est pas Supabase mais Docker Desktop** : ~4,3 Go sur l'hôte pour ~0,85 Go de conteneurs utiles. Voir § 3.
3. Gains immédiats **déjà appliqués** : `scripts/supabase_light.sh` (sans studio / pg_meta / imgproxy) : conteneurs 1 544 → 849 Mo, **edge runtime inclus**.

## 1. Ce que l'app utilise de Supabase (mesuré dans le dépôt)

| Brique | Preuve | Remplacer par Postgres pur = |
|---|---|---|
| **PostgREST** (API auto) | 396 appels `.from(` dans 47 datasources, 21 `.rpc(` | écrire une API REST/GraphQL (ou un ORM) pour chaque table + réécrire les 47 datasources |
| **GoTrue** (auth, JWT, `auth.uid()`) | 342 occurrences de `auth.uid()` dans 149 migrations, 243 politiques RLS, 31 appels `.auth.` | implémenter inscription, login, reset, invitation, PKCE, refresh token, ban ; **tout le modèle de sécurité RLS repose sur `auth.uid()`** |
| **Storage** (+ URLs signées, RLS sur `storage.objects`) | 12 usages ; buckets `photos`/`documents`, cofre de documents, signatures sans cache | service de fichiers + contrôle d'accès équivalent aux politiques actuelles |
| **Realtime** | `RealtimeService` (3 tables) | LISTEN/NOTIFY + WebSocket maison |
| **Edge functions** | 10 fonctions (`invite-locataire`, `notify-edl`, `send-quittance`, …), 18 `functions.invoke` | service Node/Deno + déploiement |
| **Logique SQL** | 120 `SECURITY DEFINER`, pg_cron | **reste tel quel** (c'est du Postgres) |

Estimation d'effort : plusieurs semaines, avec risque de régression sur **la sécurité** (RLS/JWT), pour économiser moins de 1 Go. Hors de proportion.

## 2. Mesures (hôte 14 Go, 29/11/2026)

| Poste | RAM |
|---|---|
| Conteneurs Supabase **avant** (10 en route, sans edge runtime) | ≈ 1 544 Mio |
| Conteneurs Supabase **après** `supabase_light.sh` (8, avec edge runtime) | ≈ 849 Mio |
| `postgres` seul (Postgres 17 pur, ordre de grandeur) | ≈ 80–150 Mio |
| **Docker Desktop** (VM qemu 3,0 Go + UI Electron + backend) | **≈ 4 300 Mo** |
| `dart language-server` (IDE) | ≈ 660 Mo |
| `flutter test` (suite complète) | jusqu'à ≈ 5 Go (`MemoryMax=5G` obligatoire) |

→ Passer à Postgres pur ferait gagner **≈ 0,75 Go** (849 → ~100 Mo). **Supprimer la VM Docker Desktop gagne ≈ 3,4 Go.**

## 3. Où est le gain RAM (par ordre de rentabilité)

1. **Plus de Docker Desktop → Docker natif (`dockerd`) ou Podman** : pas de VM, pas d'Electron. Gain ≈ 3,4 Go. Le CLI `supabase` fonctionne avec le Docker natif. Le service natif existe sur la machine mais est **inactif** (`systemctl is-active docker`) ; l'activer demande `sudo` (à faire par l'utilisateur) :
   `sudo systemctl enable --now docker` puis `docker context use default`.
   ⚠️ Les volumes vivent aujourd'hui **dans la VM Docker Desktop** : la base locale serait recréée (`supabase start` + migrations + `seed.sql` + `scripts/qa/seed_test_users.py`). Les données de test sont reproductibles, mais c'est **une décision de l'utilisateur**.
2. **Garder Docker Desktop mais plafonner sa VM** : aucune limite n'est définie (`~/.docker/desktop/settings-store.json` sans `MemoryMiB`), la VM prend 3,8 Go. Avec ~0,85 Go de conteneurs, **2 Go suffisent** (gain ≈ 1,5 Go). Il faut redémarrer Docker Desktop.
3. **`scripts/supabase_light.sh`** (fait) : −640 Mo. `--studio` pour réactiver Studio à la demande.
4. **Option supplémentaire** : exclure `realtime` (≈ 270 Mo) en dev quand on ne teste pas la messagerie ; `RealtimeService.enabled` est déjà un interrupteur.
5. **Nettoyage** : voir § 4.

## 4. Inventaire Docker et nettoyage (29/11)

Appartient au projet (Supabase `habitafrance`) : `db`, `auth`, `rest`, `realtime`, `storage`, `kong`, `inbucket` (Mailpit), `edge_runtime`, + `studio`/`pg_meta`/`imgproxy` (optionnels, maintenant exclus).

| Élément | Verdict | Action |
|---|---|---|
| `hello-world`, `ghcr.io/github/github-mcp-server`, `denoland/deno:2.1.4` | inutilisés par ce projet | **supprimés** (images re-téléchargeables) |
| conteneur `mongodb` + image `mongo` (1,5 Go) + volume `mongo-data` (220 Mo) | **étranger au projet** (aucune référence dans le dépôt ni dans `~/GitHub/test`) | **non touché** — attend la décision de l'utilisateur |
| 6 volumes anonymes orphelins (3 × ≈ 210 Mo) | probablement d'anciens `/data/db` de Mongo | **non touchés** — attend la décision |
| images studio / pg_meta / imgproxy (≈ 2,65 Go de disque) | utiles seulement si on lance Studio | à garder si Studio sert, sinon supprimables |
| disque VM Docker Desktop (`Docker.raw`) | 19 Go sur disque | compactable après nettoyage |

Commandes proposées (à valider avant) :
```
docker rm mongodb && docker volume rm mongo-data     # si Mongo n'est plus utilisé
docker volume prune                                   # volumes orphelins (vérifier la liste !)
docker rmi mongo:latest
```

## 5. Quand Postgres pur aurait du sens
Seulement si le produit quittait la **sécurité par RLS** pour un backend applicatif classique (NestJS/Django…) — décision d'architecture, pas de RAM. Aujourd'hui rien ne le justifie.
