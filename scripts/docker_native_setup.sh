#!/usr/bin/env bash
# Installe le Docker Engine NATIF (sans VM) sur Fedora et le prépare pour le projet.
# À lancer par l'utilisateur, avec le CHEMIN ABSOLU (depuis n'importe quel dossier) :
#   sudo bash /home/rhay/GitHub/la_coloc/lacoloc_front/scripts/docker_native_setup.sh
# Gain attendu : ~3,4 Go de RAM (plus de VM qemu ni d'interface Electron Docker Desktop).
# Réversible : Docker Desktop reste installé (`docker context use desktop-linux`).
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "À lancer avec sudo :  sudo bash $0" >&2
  exit 1
fi
USER_NAME="${SUDO_USER:-}"
[[ -z "$USER_NAME" || "$USER_NAME" == "root" ]] && { echo "SUDO_USER introuvable" >&2; exit 1; }

echo "==> 1/5 Paquets (dépôt docker-ce-stable déjà configuré)"
dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin || \
  dnf install -y docker-ce docker-ce-cli containerd.io

echo "==> 2/5 Configuration du démon (journaux limités : pas de disque qui gonfle)"
install -d -m 0755 /etc/docker
if [[ ! -f /etc/docker/daemon.json ]]; then
  cat >/etc/docker/daemon.json <<'JSON'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
JSON
else
  echo "   /etc/docker/daemon.json existe déjà : laissé tel quel."
fi

echo "==> 3/5 Service au démarrage + démarrage maintenant"
systemctl enable --now docker.service

echo "==> 4/5 Ajout de $USER_NAME au groupe docker (déconnexion/reconnexion ou « newgrp docker »)"
usermod -aG docker "$USER_NAME"

echo "==> 5/5 Vérification"
docker version --format 'Serveur : {{.Server.Version}}' 2>&1 || true
systemctl is-active docker.service

cat <<'EOF'

TERMINÉ. Étapes suivantes (en tant qu'utilisateur, PAS en root) :
  1) Ouvrir une NOUVELLE session (déconnexion/reconnexion) pour que le groupe docker
     soit pris en compte. NE PAS lancer « newgrp docker » avant : le groupe n'existait
     pas encore, d'où l'erreur « échec du chiffrement du mot de passe ».
  2) docker context use default                     # moteur natif (/var/run/docker.sock)
  3) systemctl --user stop docker-desktop           # libère les ~4,3 Go de RAM
  4) cd /home/rhay/GitHub/la_coloc/lacoloc_front && scripts/supabase_light.sh
  5) python3 -I scripts/qa/seed_test_users.py --with-locataires   # comptes QA (mots de passe dans .env)
Voir docs/infra/DOCKER_NATIF.md (vérifications, restauration du dump, retour arrière).
EOF
