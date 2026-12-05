#!/usr/bin/env bash

set -euo pipefail

# Déterminer les chemins du projet
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Charger la configuration et la bibliothèque commune
# shellcheck source=config/settings.conf
source "$PROJECT_DIR/config/settings.conf"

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
log_info "Configuration des politiques par défaut."
ufw default deny incoming
ufw default allow outgoing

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
log_info "Activation du pare-feu."
ufw --force enable

log_info "Configuration du pare-feu terminée."
