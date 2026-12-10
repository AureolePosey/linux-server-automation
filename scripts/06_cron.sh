#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$PROJECT_DIR/config/settings.conf"

# Charger la configuration locale si elle existe.
LOCAL_CONFIG="${PROJECT_DIR}/config/settings.local.conf"
if [[ -f "$LOCAL_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_CONFIG"
fi
source "$PROJECT_DIR/lib/common.sh"

require_root

# Vérifier les commandes nécessaires
for cmd in apt-get systemctl install cmp mktemp; do
    command_exists "$cmd" || die "Commande requise introuvable : $cmd"
done

# Vérifier les horaires
for schedule in \
    "$BACKUP_CRON_SCHEDULE" \
    "$SERVICES_CRON_SCHEDULE" \
    "$SYSINFO_CRON_SCHEDULE"; do
    [[ -n "$schedule" ]] || die "Un horaire cron est vide"
done

# Installer cron si nécessaire
if ! command_exists cron; then
    log_info "Installation du paquet cron"
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y cron
else
    log_info "Paquet cron déjà installé"
fi

# Activer le service uniquement s'il ne l'est pas déjà
if systemctl is-enabled --quiet cron; then
    log_info "Service cron déjà activé au démarrage"
else
    log_info "Activation du service cron au démarrage"
    systemctl enable cron
fi

# Démarrer le service uniquement s'il est inactif
if systemctl is-active --quiet cron; then
    log_info "Service cron déjà actif"
else
    systemctl start cron
fi

if ! systemctl is-active --quiet cron; then
    die "Le service cron n'est pas actif"
fi

log_info "Service cron actif"

# Préparer les chemins absolus
BACKUP_SCRIPT="$PROJECT_DIR/tools/backup.sh"
CHECK_SCRIPT="$PROJECT_DIR/tools/check_services.sh"
SYSINFO_SCRIPT="$PROJECT_DIR/tools/sysinfo.sh"
CRON_FILE="/etc/cron.d/devops-maintenance"

# Vérifier les scripts
for script in "$BACKUP_SCRIPT" "$CHECK_SCRIPT" "$SYSINFO_SCRIPT"; do
    [[ -x "$script" ]] || die "Script absent ou non exécutable : $script"
done

# Créer le dossier de logs
mkdir -p "$LOG_DIR"
chmod 755 "$LOG_DIR"

# Construire le fichier cron temporaire
TEMP_FILE="$(mktemp)"

cat > "$TEMP_FILE" <<CRON
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

$BACKUP_CRON_SCHEDULE root $BACKUP_SCRIPT >> $LOG_DIR/backup.log 2>&1
$SERVICES_CRON_SCHEDULE root $CHECK_SCRIPT >> $LOG_DIR/check_services.log 2>&1
$SYSINFO_CRON_SCHEDULE root $SYSINFO_SCRIPT >> $LOG_DIR/sysinfo.log 2>&1
CRON

# Installer uniquement si le contenu a changé
if [[ ! -f "$CRON_FILE" ]] || ! cmp -s "$TEMP_FILE" "$CRON_FILE"; then
    install -o root -g root -m 644 "$TEMP_FILE" "$CRON_FILE"
    log_info "Configuration cron installée ou mise à jour"
else
    log_info "Configuration cron déjà à jour"
fi

rm -f "$TEMP_FILE"

log_info "Planification des tâches terminée"
