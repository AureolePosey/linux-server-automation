#!/usr/bin/env bash

set -Eeuo pipefail

# Localiser le projet
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Charger la configuration et les fonctions communes
source "$PROJECT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${PROJECT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi
source "$PROJECT_DIR/lib/common.sh"

# Vérifier les commandes nécessaires
for cmd in hostname uptime free df awk; do
    command_exists "$cmd" || die "Commande requise introuvable : $cmd"
done

# Vérifier le seuil configuré
[[ "$DISK_ALERT_THRESHOLD" =~ ^[0-9]+$ ]] ||
    die "DISK_ALERT_THRESHOLD doit être un entier positif"

(( DISK_ALERT_THRESHOLD <= 100 )) ||
    die "DISK_ALERT_THRESHOLD ne peut pas dépasser 100"

# Récupérer les informations système
HOST="$(hostname)"
UPTIME="$(uptime -p)"
LOAD="$(awk '{print $1, $2, $3}' /proc/loadavg)"
MEMORY_AVAILABLE="$(free -h | awk '/^Mem:/ {print $7}')"
DISK_USED="$(df --output=pcent / | awk 'NR == 2 {gsub(/%/, ""); print $1}')"

# Vérifier la valeur récupérée
[[ "$DISK_USED" =~ ^[0-9]+$ ]] ||
    die "Impossible de déterminer l'utilisation du disque"

# Afficher le rapport
printf '\n'
printf '%s\n' "========== INFORMATIONS SYSTÈME =========="
printf 'Machine             : %s\n' "$HOST"
printf 'Disponibilité       : %s\n' "$UPTIME"
printf 'Charge système      : %s\n' "$LOAD"
printf 'Mémoire disponible  : %s\n' "$MEMORY_AVAILABLE"
printf 'Disque utilisé (/)  : %s%%\n' "$DISK_USED"
printf "Seuil alerte       : %s%%
" "$DISK_ALERT_THRESHOLD"
printf '%s\n\n' "==========================================="

# Vérifier le seuil d'utilisation du disque
if (( DISK_USED > DISK_ALERT_THRESHOLD )); then
    log_warn "ALERTE : utilisation du disque à ${DISK_USED}% (seuil : ${DISK_ALERT_THRESHOLD}%)"
else
    log_info "Utilisation du disque normale : ${DISK_USED}%"
fi
