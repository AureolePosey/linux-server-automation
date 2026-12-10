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

# Initialiser les compteurs
installed_count=0
already_installed_count=0

# Vérifier que la liste des paquets existe
if [[ ${#PACKAGES[@]} -eq 0 ]]; then
    die "La liste PACKAGES est vide."
fi

# Mettre à jour l'index des paquets
log_info "Mise à jour de l'index des paquets."
if ! apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=3 update; then
    die "Échec de la mise à jour de l'index des paquets."
fi

# Installer les paquets manquants
for package in "${PACKAGES[@]}"; do
    if dpkg-query -W -f='${Status}' "$package" 2>/dev/null |
        grep -q "install ok installed"; then

        log_info "$package est déjà installé."
        already_installed_count=$((already_installed_count + 1))
        continue
    fi

    log_info "Installation de $package."

    if DEBIAN_FRONTEND=noninteractive apt-get install -y "$package"; then
        log_info "$package installé avec succès."
        installed_count=$((installed_count + 1))
    else
        die "Échec de l'installation du paquet : $package"
    fi
done

# Afficher le résumé final
log_info "Installation terminée."
log_info "Paquets installés : $installed_count"
log_info "Paquets déjà présents : $already_installed_count"

