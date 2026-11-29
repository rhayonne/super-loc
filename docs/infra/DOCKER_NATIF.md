# Docker natif (sans Docker Desktop) — guide et vérifications

> Décision de l'utilisateur (29/11/2026) : passer au Docker Engine **natif** pour récupérer la RAM de la VM de Docker Desktop (~4,3 Go sur l'hôte, mesuré).

## 1. Avant de commencer (déjà fait)
- Sauvegarde complète de la base locale : `~/backups/habitafrance/db-20261129-2046.dump` (pg_dump `-Fc`, 1 Mo, 1 763 entrées, lisible) + `schema-public-20261129-2046.sql`. Hors du dépôt, mode 600.
- Docker nettoyé : conteneur `mongodb`, image `mongo`, volume `mongo-data` et 6 volumes anonymes orphelins **supprimés**. Il ne reste que les 3 volumes Supabase.
- Les volumes de Docker Desktop vivent **dans la VM** : le moteur natif repart avec une base **vide** (voir § 4).

## 2. Installation (par l'utilisateur, nécessite sudo)
```
sudo bash /home/rhay/GitHub/la_coloc/lacoloc_front/scripts/docker_native_setup.sh   # chemin ABSOLU
# puis NOUVELLE session (déconnexion/reconnexion) pour activer le groupe docker, et :
docker context use default
systemctl --user stop docker-desktop
```
> Piège rencontré le 29/11 : lancé depuis `~`, le chemin relatif échouait (« Aucun fichier ») et `newgrp docker` donnait « échec du chiffrement du mot de passe » car le groupe n'existait pas encore. Ne pas utiliser `newgrp` avant l'installation.

## 3. Vérifications (le veilleur les rejoue)
| Contrôle | Commande | Attendu |
|---|---|---|
| Moteur natif actif | `docker context show && systemctl is-active docker` | `default` / `active` |
| Plus de VM | `pgrep -f qemu-system` | aucune sortie |
| RAM récupérée | `free -h` | « used » ≈ −3,4 Go |
| Stack Supabase | `scripts/supabase_light.sh` | 8 conteneurs, ≈ 850 Mio |
| Base saine | `docker exec supabase_db_habitafrance psql -U postgres -tAc "select count(*) from information_schema.tables where table_schema='public'"` | 54 |
| RLS partout | `select count(*) filter (where relrowsecurity) from pg_class …` | 54/54 |

## 4. Données : reconstruire plutôt que migrer le disque
Le moteur natif ne voit pas les volumes de Docker Desktop. La base se **reconstruit** :
1. `supabase start` applique les migrations de `backend/supabase/migrations/` + `backend/supabase/seed.sql` (tables de référence).
2. Comptes QA : `python3 -I scripts/qa/seed_test_users.py --with-locataires` (mots de passe lus dans `.env`, **plus en dur**).
3. Scénarios métier : rejoués par les agents QA (c'est le test « refait du début » demandé).
4. Si l'on veut consulter l'ancien état : restaurer le dump dans une base **à part** (`createdb habitafrance_old` puis `pg_restore -d habitafrance_old …`) — jamais par-dessus la base de travail.

## 5. Retour arrière
Docker Desktop reste installé : `docker context use desktop-linux && systemctl --user start docker-desktop` (ses volumes sont intacts tant qu'on ne désinstalle rien).

## 6. Mémoire — ce qui reste
| Poste | Avant | Après |
|---|---|---|
| Docker Desktop (VM + UI) | ≈ 4 300 Mo | 0 |
| `dockerd` + `containerd` natifs | — | ≈ 100–150 Mo |
| Conteneurs Supabase (light) | ≈ 850 Mio | ≈ 850 Mio (inchangé) |
