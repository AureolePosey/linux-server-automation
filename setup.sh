#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/config/settings.conf"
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

echo "=========================================="
echo "       INSTALLATION DU SERVEUR"
echo "=========================================="

for script in "${SCRIPTS[@]}"; do
    STEP="$SCRIPT_DIR/scripts/$script"

    echo
    echo ">>> Début de l'étape : $script"

    if bash "$STEP"; then
        echo "<<< Fin de l'étape : $script"
    else
        STATUS=$?
        echo "[ERROR] Échec de l'étape : $script (code $STATUS)"
        exit "$STATUS"
    fi
done

DURATION=$((SECONDS - START_TIME))

echo
echo "=========================================="
echo "       INSTALLATION TERMINÉE"
echo "=========================================="
echo "Étapes exécutées : ${#SCRIPTS[@]}"
echo "Durée totale     : ${DURATION} secondes"
echo "Résultat         : SUCCÈS"
