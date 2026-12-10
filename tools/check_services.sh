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

require_root

# Vérifier les commandes nécessaires
for cmd in systemctl curl; do
    command_exists "$cmd" || die "Commande requise introuvable : $cmd"
done

# Vérifier la configuration
[[ ${#SERVICES[@]} -gt 0 ]] || die "Aucun service configuré"
[[ "$SITE_PORT" =~ ^[0-9]+$ ]] || die "SITE_PORT invalide"
[[ -n "$SITE_NAME" ]] || die "SITE_NAME manquant"

# Construire l'URL de santé
HEALTH_URL="http://${SITE_NAME}:${SITE_PORT}/health"

# Vérifier un service
check_service() {
    local service="$1"
    local socket="${service}.socket"

    if systemctl is-active --quiet "$service"; then
        log_info "Service $service actif"
        return 0
    fi

    # Vérifier si le service fonctionne via son socket
    if systemctl is-active --quiet "$socket"; then
        log_info "Service $service opérationnel via $socket"
        return 0
    fi

    # Tenter de redémarrer le service
    log_warn "Service $service arrêté. Tentative de redémarrage"

    if systemctl restart "$service" &&
       systemctl is-active --quiet "$service"; then
        log_info "Service $service redémarré avec succès"
        return 0
    fi

    log_error "Impossible de rétablir le service $service"
    return 1
}

# Suivre les éventuelles erreurs
ERRORS=0

# Vérifier tous les services configurés
for service in "${SERVICES[@]}"; do
    if ! check_service "$service"; then
        ERRORS=1
    fi
done

# Vérifier la réponse réelle du site
HTTP_CODE="$(
    curl -sS -o /dev/null -w '%{http_code}' \
        --max-time 10 \
        --resolve "${SITE_NAME}:${SITE_PORT}:127.0.0.1" \
        "$HEALTH_URL" || true
)"

if [[ "$HTTP_CODE" == "200" ]]; then
    log_info "Site accessible : $HEALTH_URL (HTTP $HTTP_CODE)"
else
    log_error "Site indisponible : $HEALTH_URL (HTTP ${HTTP_CODE:-aucune réponse})"
    ERRORS=1
fi

# Résultat final
if (( ERRORS != 0 )); then
    log_error "Vérification terminée avec des erreurs"
    exit 1
fi

log_info "Tous les services et le site sont opérationnels"
exit 0
