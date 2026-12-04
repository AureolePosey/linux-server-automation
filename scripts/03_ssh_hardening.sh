#!/usr/bin/env bash

set -euo pipefail

# Déterminer les chemins du projet.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

# Charger la configuration et les fonctions communes.
source "$PROJECT_DIR/config/settings.conf"
source "$PROJECT_DIR/lib/common.sh"

require_root

# Paramètres SSH.
SSH_CONFIG_DIR="/etc/ssh/sshd_config.d"
SSH_CONFIG_FILE="$SSH_CONFIG_DIR/00-nordstack-hardening.conf"
SSH_KEY_FILE="/home/$DEPLOY_USER/.ssh/authorized_keys"

# Vérifier la liste des utilisateurs autorisés.
if [[ ${#SSH_ALLOWED_USERS[@]} -eq 0 ]]; then
    die "La liste SSH_ALLOWED_USERS est vide."
fi

ALLOW_USERS="${SSH_ALLOWED_USERS[*]}"

# Garantir que l'utilisateur de déploiement est autorisé.
USER_ALLOWED=false

for allowed_user in "${SSH_ALLOWED_USERS[@]}"; do
    if [[ "$allowed_user" == "$DEPLOY_USER" ]]; then
        USER_ALLOWED=true
        break
    fi
done

if [[ "$USER_ALLOWED" == false ]]; then
    die "$DEPLOY_USER ne figure pas dans SSH_ALLOWED_USERS."
fi

# Vérifier que l'utilisateur possède une clé SSH valide.
if ! id "$DEPLOY_USER" &>/dev/null; then
    die "L'utilisateur $DEPLOY_USER n'existe pas."
fi

if [[ ! -s "$SSH_KEY_FILE" ]] ||
   ! ssh-keygen -lf "$SSH_KEY_FILE" >/dev/null 2>&1; then
    die "Aucune clé SSH valide trouvée pour $DEPLOY_USER. Abandon."
fi

# Préparer les répertoires nécessaires.
install -d -o root -g root -m 0755 "$SSH_CONFIG_DIR"
install -d -o root -g root -m 0755 /run/sshd
TEST_MAIN=""
# Préparer les fichiers temporaires.
SSH_TMP="$(mktemp)"
BACKUP_DIR="$(mktemp -d)"
BACKUP_FILE="$BACKUP_DIR/previous.conf"
HAD_OLD_CONFIG=false

cleanup() {
    rm -f "$SSH_TMP"
    rm -rf "$BACKUP_DIR"
    rm -f "$TEST_MAIN"
}

trap cleanup EXIT

# Sauvegarder la configuration précédente.
if [[ -f "$SSH_CONFIG_FILE" ]]; then
    cp -a "$SSH_CONFIG_FILE" "$BACKUP_FILE"
    HAD_OLD_CONFIG=true
fi

# Générer la nouvelle configuration.
cat > "$SSH_TMP" <<EOF
# Configuration SSH sécurisée NordStack.

PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
AllowUsers $ALLOW_USERS
EOF

# Vérifier si la configuration est déjà identique.
if [[ -f "$SSH_CONFIG_FILE" ]] &&
   cmp -s "$SSH_TMP" "$SSH_CONFIG_FILE"; then

    if sshd -t; then
        log_info "La configuration SSH est déjà à jour."
        exit 0
    else
        die "La configuration SSH existante est invalide."
    fi
fi
# Valider la configuration candidate avant son installation.
TEST_MAIN="$(mktemp /etc/ssh/sshd_config.test.XXXXXX)"

{
    printf 'Include %s\n' "$SSH_TMP"
    cat /etc/ssh/sshd_config
} > "$TEST_MAIN"

if ! sshd -t -f "$TEST_MAIN"; then
    die "Configuration SSH candidate invalide. Aucun changement appliqué."
fi

rm -f "$TEST_MAIN"
TEST_MAIN=""

log_info "Configuration SSH candidate validée."
# Installer la nouvelle configuration.
install -o root -g root -m 0644 "$SSH_TMP" "$SSH_CONFIG_FILE"

# Fonction de retour arrière.
rollback() {
    log_error "Échec de validation ou de rechargement SSH. Restauration."

    if [[ "$HAD_OLD_CONFIG" == true ]]; then
        cp -a "$BACKUP_FILE" "$SSH_CONFIG_FILE"
    else
        rm -f "$SSH_CONFIG_FILE"
    fi

    if ! sshd -t; then
        log_error "ATTENTION : la configuration SSH restaurée est invalide."
    fi

    if systemctl is-active --quiet ssh; then
        systemctl reload ssh || log_error "Échec du rechargement après rollback."
    fi

    return 1
}

# Valider la nouvelle configuration avant son application.
if ! sshd -t; then
    rollback
    die "Configuration SSH invalide. Retour arrière effectué."
fi

log_info "Configuration SSH validée."

# Recharger SSH sans interrompre les sessions existantes.
if systemctl is-active --quiet ssh; then
    if ! systemctl reload ssh; then
        rollback
        die "Échec du rechargement SSH. Retour arrière effectué."
    fi

    log_info "Service SSH rechargé sans redémarrage."
elif systemctl is-active --quiet ssh.socket; then
    log_info "SSH fonctionne par activation socket : aucun rechargement nécessaire."
else
    log_info "SSH est inactif : la configuration sera appliquée au prochain démarrage."
fi

log_info "Durcissement SSH appliqué avec succès."
