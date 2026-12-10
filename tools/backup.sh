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

# Vérifier les privilèges
require_root

# Vérifier les commandes nécessaires
for cmd in flock tar gzip find sort head date; do
    command_exists "$cmd" || die "Commande requise introuvable : $cmd"
done

# Vérifier la configuration
[[ -d "$BACKUP_SOURCE" ]] || die "Source de sauvegarde introuvable : $BACKUP_SOURCE"
[[ "$BACKUP_RETENTION" =~ ^[1-9][0-9]*$ ]] ||
    die "BACKUP_RETENTION doit être un entier positif"

# Permissions privées pour les nouveaux fichiers
umask 077

# Créer le dossier de destination avec des droits root uniquement
mkdir -p "$BACKUP_DEST"
chown root:root "$BACKUP_DEST"
chmod 700 "$BACKUP_DEST"

# Acquérir le verrou exclusif sans attendre
exec 9>"$BACKUP_DEST/.backup.lock"
flock -n 9 || die "Une autre sauvegarde est déjà en cours"

log_info "Début de la sauvegarde de $BACKUP_SOURCE"

# Construire un nom horodaté à la seconde près
TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
ARCHIVE="$BACKUP_DEST/backup_$TIMESTAMP.tar.gz"

# Créer l'archive
if ! tar -czf "$ARCHIVE" -C "$(dirname "$BACKUP_SOURCE")" \
    "$(basename "$BACKUP_SOURCE")"; then
    rm -f "$ARCHIVE"
    die "Échec de création de l'archive"
fi

# Vérifier l'intégrité de l'archive
if ! tar -tzf "$ARCHIVE" >/dev/null; then
    rm -f "$ARCHIVE"
    die "L'archive créée est invalide"
fi

chown root:root "$ARCHIVE"
chmod 600 "$ARCHIVE"

log_info "Archive créée et vérifiée : $ARCHIVE"

# Conserver uniquement les archives les plus récentes
mapfile -t ARCHIVES < <(
    find "$BACKUP_DEST" -maxdepth 1 -type f \
        -name 'backup_*.tar.gz' -printf '%f\n' |
        sort -r
)

if (( ${#ARCHIVES[@]} > BACKUP_RETENTION )); then
    for OLD_ARCHIVE in "${ARCHIVES[@]:BACKUP_RETENTION}"; do
        rm -f -- "$BACKUP_DEST/$OLD_ARCHIVE"
        log_info "Ancienne sauvegarde supprimée : $OLD_ARCHIVE"
    done
fi

log_info "Sauvegarde terminée avec succès"
