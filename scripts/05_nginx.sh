#!/usr/bin/env bash
set -Eeuo pipefail

# Déterminer les chemins du projet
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

require_root

export SITE_PORT SITE_NAME WEB_ROOT

# Vérifier les dépendances
for cmd in nginx envsubst rsync; do
    if ! command_exists "$cmd"; then
        die "Commande requise introuvable : $cmd"
    fi
done

# Vérifier la configuration
if ! [[ "$SITE_NAME" =~ ^[a-zA-Z0-9._-]+$ ]] ||
   [[ "$SITE_NAME" == "." || "$SITE_NAME" == ".." ]]; then
    die "SITE_NAME contient des caractères invalides"
fi

if ! [[ "$SITE_PORT" =~ ^[0-9]+$ ]] ||
   (( SITE_PORT < 1 || SITE_PORT > 65535 )); then
    die "SITE_PORT doit être compris entre 1 et 65535"
fi

if [[ "$WEB_ROOT" != /* || "$WEB_ROOT" == "/" ]]; then
    die "WEB_ROOT doit être un chemin absolu différent de /"
fi

if ! id "$DEPLOY_USER" >/dev/null 2>&1; then
    die "Utilisateur de déploiement inexistant : $DEPLOY_USER"
fi

if ! getent group www-data >/dev/null; then
    die "Groupe www-data introuvable"
fi

# Définir les chemins
SITE_SOURCE="$PROJECT_DIR/site"
TEMPLATE_FILE="$PROJECT_DIR/config/nginx-site.conf.template"

AVAILABLE_DIR="/etc/nginx/sites-available"
ENABLED_DIR="/etc/nginx/sites-enabled"

SITE_CONFIG="$AVAILABLE_DIR/$SITE_NAME"
SITE_LINK="$ENABLED_DIR/$SITE_NAME"
DEFAULT_LINK="$ENABLED_DIR/default"

# Vérifier les fichiers sources
[[ -d "$SITE_SOURCE" ]] || die "Répertoire site introuvable"
[[ -f "$SITE_SOURCE/index.html" ]] || die "index.html introuvable"
[[ -f "$SITE_SOURCE/404.html" ]] || die "404.html introuvable"
[[ -f "$TEMPLATE_FILE" ]] || die "Template Nginx introuvable"

# Préparer un espace temporaire
BACKUP_DIR="$(mktemp -d)"
CANDIDATE="$BACKUP_DIR/nginx-site.conf"

CHANGES_APPLIED=0
HAD_SITE_CONFIG=0
HAD_SITE_LINK=0
HAD_DEFAULT_LINK=0
HAD_WEB_ROOT=0

# Restaurer l'état précédent en cas d'échec
rollback() {
    log_warn "Échec du déploiement : restauration de l'état précédent"

    set +e

    # Restaurer la configuration du site
    if (( HAD_SITE_CONFIG )); then
        cp -a "$BACKUP_DIR/site-config" "$SITE_CONFIG"
    else
        rm -f "$SITE_CONFIG"
    fi

    # Restaurer le lien du site
    rm -f "$SITE_LINK"

    if (( HAD_SITE_LINK )); then
        cp -a "$BACKUP_DIR/site-link" "$SITE_LINK"
    fi

    # Restaurer le site par défaut
    rm -f "$DEFAULT_LINK"

    if (( HAD_DEFAULT_LINK )); then
        cp -a "$BACKUP_DIR/default-link" "$DEFAULT_LINK"
    fi

    # Restaurer les fichiers du site
    if (( HAD_WEB_ROOT )); then
        rm -rf "$WEB_ROOT"
        cp -a "$BACKUP_DIR/webroot" "$WEB_ROOT"
    else
        rm -rf "$WEB_ROOT"
    fi

    # Vérifier l'ancienne configuration
    if nginx -t >/dev/null 2>&1; then
        if systemctl reload nginx >/dev/null 2>&1; then
            log_info "Ancienne configuration Nginx restaurée"
        else
            log_error "Impossible de recharger l'ancienne configuration"
        fi
    else
        log_error "La configuration Nginx restaurée est invalide"
    fi

    log_warn "Restauration terminée"
}

# Nettoyer les fichiers temporaires
cleanup() {
    local exit_code=$?

    if (( exit_code != 0 && CHANGES_APPLIED )); then
        rollback
    fi

    rm -rf "$BACKUP_DIR"
    exit "$exit_code"
}

trap cleanup EXIT

# Rendre le template sans remplacer les variables Nginx comme $uri
# shellcheck disable=SC2016
envsubst '${SITE_PORT} ${SITE_NAME} ${WEB_ROOT}' \
    < "$TEMPLATE_FILE" > "$CANDIDATE"

# Détecter les changements de configuration
CONFIG_CHANGED=0

if [[ ! -f "$SITE_CONFIG" ]] || ! cmp -s "$CANDIDATE" "$SITE_CONFIG"; then
    CONFIG_CHANGED=1
fi

# Détecter les changements de contenu
CONTENT_CHANGED=0

if [[ ! -d "$WEB_ROOT" ]]; then
    CONTENT_CHANGED=1
elif [[ -n "$(rsync -ani --delete --delete-excluded --exclude='.gitkeep' \
    --chown="$DEPLOY_USER:www-data" \
    --chmod=D2755,F644 \
    "$SITE_SOURCE/" "$WEB_ROOT/")" ]]; then
    CONTENT_CHANGED=1
fi

# Vérifier le lien symbolique du site
SITE_LINK_CHANGED=0

if [[ ! -L "$SITE_LINK" ]] ||
   [[ "$(readlink "$SITE_LINK" 2>/dev/null || true)" != "$SITE_CONFIG" ]]; then
    SITE_LINK_CHANGED=1
fi

# Vérifier si le site par défaut est activé
DEFAULT_CHANGED=0

if [[ -e "$DEFAULT_LINK" || -L "$DEFAULT_LINK" ]]; then
    DEFAULT_CHANGED=1
fi

# Aucun changement : ne pas recharger Nginx
if (( ! CONFIG_CHANGED && ! CONTENT_CHANGED &&
      ! SITE_LINK_CHANGED && ! DEFAULT_CHANGED )); then
    log_info "Le site $SITE_NAME est déjà à jour. Aucun rechargement nécessaire."
    exit 0
fi

# Sauvegarder la configuration existante
if [[ -e "$SITE_CONFIG" || -L "$SITE_CONFIG" ]]; then
    cp -a "$SITE_CONFIG" "$BACKUP_DIR/site-config"
    HAD_SITE_CONFIG=1
fi

# Sauvegarder le lien du site
if [[ -e "$SITE_LINK" || -L "$SITE_LINK" ]]; then
    cp -a "$SITE_LINK" "$BACKUP_DIR/site-link"
    HAD_SITE_LINK=1
fi

# Sauvegarder le lien du site par défaut
if [[ -e "$DEFAULT_LINK" || -L "$DEFAULT_LINK" ]]; then
    cp -a "$DEFAULT_LINK" "$BACKUP_DIR/default-link"
    HAD_DEFAULT_LINK=1
fi

# Sauvegarder le contenu actuel du site
if [[ -d "$WEB_ROOT" ]]; then
    cp -a "$WEB_ROOT" "$BACKUP_DIR/webroot"
    HAD_WEB_ROOT=1
fi

# À partir d'ici, toute erreur déclenche le rollback
CHANGES_APPLIED=1

# Créer le répertoire du site avec les bonnes permissions
if [[ ! -d "$WEB_ROOT" ]]; then
    install -d -o "$DEPLOY_USER" -g www-data -m 2755 "$WEB_ROOT"
fi

# Déployer le contenu uniquement si nécessaire
if (( CONTENT_CHANGED )); then
    rsync -a --delete --delete-excluded --exclude='.gitkeep' \
        --chown="$DEPLOY_USER:www-data" \
        --chmod=D2755,F644 \
        "$SITE_SOURCE/" "$WEB_ROOT/"

    log_info "Contenu du site déployé"
fi

# Installer la configuration uniquement si nécessaire
if (( CONFIG_CHANGED )); then
    install -o root -g root -m 644 "$CANDIDATE" "$SITE_CONFIG"
    log_info "Configuration Nginx installée"
fi

# Activer le site
if (( SITE_LINK_CHANGED )); then
    rm -f "$SITE_LINK"
    ln -s "$SITE_CONFIG" "$SITE_LINK"
    log_info "Site $SITE_NAME activé"
fi

# Désactiver le site par défaut
if (( DEFAULT_CHANGED )); then
    rm -f "$DEFAULT_LINK"
    log_info "Site Nginx par défaut désactivé"
fi

# Tester et recharger uniquement si la configuration Nginx change
if (( CONFIG_CHANGED || SITE_LINK_CHANGED || DEFAULT_CHANGED )); then
    if ! nginx -t; then
        log_error "Test Nginx échoué. Le rollback sera exécuté."
        exit 1
    fi

    if ! systemctl reload nginx; then
        log_error "Impossible de recharger Nginx"
        exit 1
    fi

    log_info "Configuration Nginx rechargée"
elif (( CONTENT_CHANGED )); then
    log_info "Contenu modifié uniquement : aucun rechargement Nginx nécessaire"
fi

log_info "Déploiement de $SITE_NAME terminé avec succès"
