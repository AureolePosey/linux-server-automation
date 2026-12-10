#!/usr/bin/env bash

set -euo pipefail

# Déterminer les chemins du projet.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

# Charger la configuration et les fonctions communes.
source "$PROJECT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${PROJECT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi
source "$PROJECT_DIR/lib/common.sh"

require_root

# Paramètres SSH.
SSH_CONFIG_DIR="/etc/ssh/sshd_config.d"
SSH_CONFIG_FILE="$SSH_CONFIG_DIR/00-nordstack-hardening.conf"

# Vérifier la configuration des utilisateurs.
if [[ ${#SSH_ADMIN_USERS[@]} -eq 0 ]]; then
    die "La liste SSH_ADMIN_USERS est vide."
fi

if [[ ${#SSH_ALLOWED_USERS[@]} -eq 0 ]]; then
    die "La liste SSH_ALLOWED_USERS est vide."
fi

# Vérifier que l'utilisateur de déploiement est autorisé.
DEPLOY_ALLOWED=false

for allowed_user in "${SSH_ALLOWED_USERS[@]}"; do
    if [[ "$allowed_user" == "$DEPLOY_USER" ]]; then
        DEPLOY_ALLOWED=true
        break
    fi
done

if [[ "$DEPLOY_ALLOWED" == false ]]; then
    die "$DEPLOY_USER ne figure pas dans SSH_ALLOWED_USERS."
fi

# Vérifier que tous les administrateurs sont autorisés.
for admin_user in "${SSH_ADMIN_USERS[@]}"; do
    ADMIN_ALLOWED=false

    for allowed_user in "${SSH_ALLOWED_USERS[@]}"; do
        if [[ "$allowed_user" == "$admin_user" ]]; then
            ADMIN_ALLOWED=true
            break
        fi
    done

    if [[ "$ADMIN_ALLOWED" == false ]]; then
        die "L'administrateur $admin_user ne figure pas dans SSH_ALLOWED_USERS."
    fi
done

# Vérifier l'existence et les clés de tous les utilisateurs autorisés.
for ssh_user in "${SSH_ALLOWED_USERS[@]}"; do
    passwd_entry="$(getent passwd "$ssh_user" || true)"

    if [[ -z "$passwd_entry" ]]; then
        die "L'utilisateur SSH $ssh_user n'existe pas."
    fi

    # Récupérer le répertoire personnel depuis la base des comptes.
    IFS=: read -r _ _ _ _ _ user_home _ <<< "$passwd_entry"

    if [[ -z "$user_home" ]]; then
        die "Répertoire personnel introuvable pour $ssh_user."
    fi

    key_file="$user_home/.ssh/authorized_keys"

    if [[ ! -s "$key_file" ]] ||
       ! ssh-keygen -lf "$key_file" >/dev/null 2>&1; then
        die "Aucune clé SSH valide trouvée pour $ssh_user. Abandon."
    fi

    log_info "Clé SSH vérifiée pour $ssh_user."
done

# Préparer les répertoires nécessaires.
install -d -o root -g root -m 0755 "$SSH_CONFIG_DIR"
install -d -o root -g root -m 0755 /run/sshd

# Préparer les fichiers temporaires.
SSH_TMP="$(mktemp)"
BACKUP_DIR="$(mktemp -d)"
BACKUP_FILE="$BACKUP_DIR/previous.conf"
TEST_MAIN=""

HAD_OLD_CONFIG=false

cleanup() {
    [[ -n "$SSH_TMP" ]] && rm -f "$SSH_TMP"
    [[ -n "$TEST_MAIN" ]] && rm -f "$TEST_MAIN"
    rm -rf "$BACKUP_DIR"
}

trap cleanup EXIT

# Sauvegarder la configuration précédente.
if [[ -f "$SSH_CONFIG_FILE" ]]; then
    cp -a "$SSH_CONFIG_FILE" "$BACKUP_FILE"
    HAD_OLD_CONFIG=true
fi

# Construire la liste des utilisateurs autorisés.
ALLOW_USERS="${SSH_ALLOWED_USERS[*]}"

# Générer la nouvelle configuration.
cat > "$SSH_TMP" <<CONFIG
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
CONFIG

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
        local restore_tmp

        restore_tmp="$(mktemp "$SSH_CONFIG_DIR/.restore.XXXXXX")" || {
            log_error "Impossible de préparer le fichier de restauration."
            return 1
        }

        if ! cp -a "$BACKUP_FILE" "$restore_tmp" ||
           ! mv -f "$restore_tmp" "$SSH_CONFIG_FILE"; then
            rm -f "$restore_tmp"
            log_error "Impossible de restaurer l'ancienne configuration."
            return 1
        fi
    else
        if ! rm -f "$SSH_CONFIG_FILE"; then
            log_error "Impossible de supprimer la configuration défectueuse."
            return 1
        fi
    fi

    # Vérifier la configuration restaurée.
    if ! sshd -t; then
        log_error "ATTENTION : la configuration SSH restaurée est invalide."
        return 1
    fi

    # Réappliquer la configuration restaurée si nécessaire.
    if systemctl is-active --quiet ssh; then
        if ! systemctl reload ssh; then
            log_error "Échec du rechargement SSH après rollback."
            return 1
        fi
    elif systemctl is-active --quiet ssh.socket; then
        log_info "Socket SSH actif : la configuration restaurée sera utilisée à la prochaine connexion."
    fi

    log_info "Retour arrière effectué avec succès."
    return 0
}

# Valider la configuration après installation.
if ! sshd -t; then
    if rollback; then
        die "Configuration SSH invalide. Ancienne configuration restaurée."
    else
        die "Configuration SSH invalide et échec du retour arrière. Vérification manuelle nécessaire."
    fi
fi

log_info "Configuration SSH validée."

# Recharger SSH sans interrompre les sessions existantes.
if systemctl is-active --quiet ssh; then
    if ! systemctl reload ssh; then
        if rollback; then
            die "Échec du rechargement SSH. Ancienne configuration restaurée."
        else
            die "Échec du rechargement SSH et du retour arrière. Vérification manuelle nécessaire."
        fi
    fi

    log_info "Service SSH rechargé sans redémarrage."

elif systemctl is-active --quiet ssh.socket; then
    log_info "SSH fonctionne par activation socket : aucun rechargement nécessaire."

else
    log_info "SSH est inactif : la configuration sera appliquée au prochain démarrage."
fi

log_info "Durcissement SSH appliqué avec succès."
