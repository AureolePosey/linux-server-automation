#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${SCRIPT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi
source "$SCRIPT_DIR/lib/common.sh"

require_root

START_TIME=$SECONDS

SCRIPTS=(
    "01_packages.sh"
    "02_users.sh"
    "03_ssh_hardening.sh"
    "04_firewall.sh"
    "05_nginx.sh"
    "06_cron.sh"
)

log_info "=========================================="
log_info "INSTALLATION DU SERVEUR"

for script in "${SCRIPTS[@]}"; do
    STEP="$SCRIPT_DIR/scripts/$script"

    log_info "Début de l'étape : $script"

    if bash "$STEP"; then
        log_info "Fin de l'étape : $script"
    else
        STATUS=$?
        log_error "Échec de l'étape : $script (code $STATUS)"
        exit "$STATUS"
    fi
done

DURATION=$((SECONDS - START_TIME))

log_info "INSTALLATION TERMINÉE"
log_info "Étapes exécutées : ${#SCRIPTS[@]}"
log_info "Durée totale : ${DURATION} secondes"
log_info "Résultat : SUCCÈS"
