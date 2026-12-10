#!/usr/bin/env bash

# Arrêter le script en cas d'erreur, de variable non définie
# ou d'échec dans un pipeline.
set -euo pipefail

# Répertoire contenant ce script.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# Racine du projet.
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

# Charger la configuration du projet.
source "$PROJECT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${PROJECT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi

# Charger la bibliothèque de fonctions communes.
source "$PROJECT_DIR/lib/common.sh"
require_root

# Vérifier si l'utilisateur de déploiement existe.
if id "$DEPLOY_USER" &>/dev/null; then
    log_info "L'utilisateur $DEPLOY_USER existe déjà."
else
    log_info "Création de l'utilisateur $DEPLOY_USER."

    useradd --create-home --shell /bin/bash "$DEPLOY_USER"

    log_info "L'utilisateur $DEPLOY_USER a été créé."
fi

# Garantir la configuration du compte de déploiement.
DEPLOY_HOME="$(getent passwd "$DEPLOY_USER" | cut -d: -f6)"

if [[ -z "$DEPLOY_HOME" ]]; then
    die "Impossible de déterminer le dossier personnel de $DEPLOY_USER."
fi

if [[ ! -d "$DEPLOY_HOME" ]]; then
    install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0750 "$DEPLOY_HOME"
    log_info "Dossier personnel créé : $DEPLOY_HOME."
fi

CURRENT_SHELL="$(getent passwd "$DEPLOY_USER" | cut -d: -f7)"

if [[ "$CURRENT_SHELL" != "/bin/bash" ]]; then
    usermod --shell /bin/bash "$DEPLOY_USER"
    log_info "Shell de $DEPLOY_USER configuré sur /bin/bash."
else
    log_info "Le shell de $DEPLOY_USER est déjà configuré sur /bin/bash."
fi
# Installer la clé publique SSH.
PUBLIC_KEY_FILE="$PROJECT_DIR/config/deploy_authorized_keys.pub"
SSH_DIR="$DEPLOY_HOME/.ssh"
AUTHORIZED_KEYS="$SSH_DIR/authorized_keys"

# Vérifier la présence de la clé publique.
if [[ ! -s "$PUBLIC_KEY_FILE" ]]; then
    die "Clé publique SSH absente ou vide : $PUBLIC_KEY_FILE"
fi

# Vérifier que le fichier contient une clé publique SSH valide.
if ! ssh-keygen -lf "$PUBLIC_KEY_FILE" >/dev/null 2>&1; then
    die "Le fichier ne contient pas une clé publique SSH valide."
fi

# Créer le dossier SSH avec les bonnes permissions.
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0700 "$SSH_DIR"

# Créer authorized_keys s'il n'existe pas.
if [[ ! -f "$AUTHORIZED_KEYS" ]]; then
    install -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0600 /dev/null "$AUTHORIZED_KEYS"
fi

# Vérifier si la clé est déjà installée.
if grep -qxF -f "$PUBLIC_KEY_FILE" "$AUTHORIZED_KEYS"; then
    log_info "La clé SSH est déjà installée."
else
    cat "$PUBLIC_KEY_FILE" >> "$AUTHORIZED_KEYS"
    log_info "Clé SSH ajoutée à authorized_keys."
fi

# Garantir le propriétaire et les permissions.
chown "$DEPLOY_USER:$DEPLOY_USER" "$SSH_DIR" "$AUTHORIZED_KEYS"
chmod 0700 "$SSH_DIR"
chmod 0600 "$AUTHORIZED_KEYS"


# Verrouiller le mot de passe du compte de déploiement.
PASSWORD_STATUS="$(passwd -S "$DEPLOY_USER" | awk '{print $2}')"

if [[ "$PASSWORD_STATUS" != "L" ]]; then
    passwd -l "$DEPLOY_USER"
    log_info "Mot de passe de $DEPLOY_USER verrouillé."
else
    log_info "Le mot de passe de $DEPLOY_USER est déjà verrouillé."
fi

# Configurer les permissions sudo limitées à Nginx.
SUDOERS_FILE="/etc/sudoers.d/${DEPLOY_USER}-nginx"
SUDOERS_TMP="$(mktemp)"

# Supprimer le fichier temporaire à la sortie du script.
trap 'rm -f "$SUDOERS_TMP"' EXIT

# Écrire la règle sudoers temporaire.
printf '%s ALL=(root) NOPASSWD: /usr/bin/systemctl reload nginx, /usr/bin/systemctl restart nginx\n' "$DEPLOY_USER" > "$SUDOERS_TMP"

# Valider la syntaxe avant installation.
if ! visudo -c -q -f "$SUDOERS_TMP"; then
    die "La règle sudoers est invalide. Installation annulée."
fi

# Installer uniquement si le contenu est différent.
if [[ -f "$SUDOERS_FILE" ]] && cmp -s "$SUDOERS_TMP" "$SUDOERS_FILE"; then
    log_info "Les permissions sudo pour Nginx sont déjà à jour."
else
    install -o root -g root -m 0440 "$SUDOERS_TMP" "$SUDOERS_FILE"
    log_info "Permissions sudo limitées à Nginx mises à jour pour $DEPLOY_USER."
fi

# Vérifier la configuration sudoers complète.
if ! visudo -c -q; then
    die "La configuration sudoers globale est invalide."
fi
