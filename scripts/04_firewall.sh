#!/usr/bin/env bash

set -euo pipefail

# Déterminer les chemins du projet
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Charger la configuration et la bibliothèque commune
# shellcheck source=config/settings.conf
source "$PROJECT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${PROJECT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi

# shellcheck source=lib/common.sh
source "$PROJECT_DIR/lib/common.sh"

# Vérifier les privilèges administrateur
require_root

# Vérifier la présence d'UFW
if ! command_exists ufw; then
    die "UFW n'est pas installé. Exécutez d'abord le script OPS-2."
fi

# Vérifier les ports configurés
if [[ ! "$SSH_PORT" =~ ^[0-9]+$ ]] ||
   [[ ! "$SITE_PORT" =~ ^[0-9]+$ ]] ||
   (( SSH_PORT < 1 || SSH_PORT > 65535 ||
      SITE_PORT < 1 || SITE_PORT > 65535 )); then
    die "Configuration invalide : vérifiez SSH_PORT et SITE_PORT."
fi

# Vérifier si une règle existe déjà
rule_exists() {
    local rule="$1"

    ufw show added | grep -Fq -- "$rule"
}

# Définir les politiques par défaut
# Lire l'état actuel du pare-feu
UFW_STATUS="$(ufw status verbose)"

# Vérifier les politiques par défaut
if grep -Fq "Default: deny (incoming), allow (outgoing)" <<< "$UFW_STATUS"; then
    log_info "Les politiques par défaut sont déjà configurées."
else
    log_info "Configuration des politiques par défaut."
    ufw default deny incoming
    ufw default allow outgoing
fi

# Autoriser SSH avec protection contre les tentatives répétées
if rule_exists "limit ${SSH_PORT}/tcp"; then
    log_info "La règle SSH sur le port $SSH_PORT existe déjà."
else
    log_info "Ajout de la règle SSH avec limitation sur le port $SSH_PORT."
    ufw limit "${SSH_PORT}/tcp" comment 'SSH access with brute-force protection'
fi

# Autoriser le trafic du site web
if rule_exists "allow ${SITE_PORT}/tcp"; then
    log_info "La règle du site sur le port $SITE_PORT existe déjà."
else
    log_info "Ajout de la règle du site sur le port $SITE_PORT."
    ufw allow "${SITE_PORT}/tcp" comment 'Website HTTP access'
fi

# Activer UFW sans interaction
# Activer UFW uniquement s'il est inactif
if grep -q "^Status: active$" <<< "$UFW_STATUS"; then
    log_info "Le pare-feu est déjà actif."
else
    log_info "Activation du pare-feu."
    ufw --force enable
fi

log_info "Configuration du pare-feu terminée"
