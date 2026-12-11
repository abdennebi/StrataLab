#!/usr/bin/env bash
# ==============================================================================
# apply_configs.sh — Installe les configurations des agents de l'hôte pour Strata
# Les modèles de configs/ contiennent des marqueurs remplacés ici par l'adresse de
# Strata (127.0.0.1:STRATA_PORT) et la clé de .env. Un fichier existant est d'abord
# sauvegardé en <fichier>.bak-<date>.
# TARGET_HOME permet d'écrire ailleurs que dans $HOME (utilisé par les tests).
# ==============================================================================
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="${TARGET_HOME:-$HOME}"

if [ -z "${STRATA_API_KEY:-}" ] && [ -f "$LAB_DIR/.env" ]; then
    STRATA_API_KEY="$(sed -n 's/^STRATA_API_KEY=//p' "$LAB_DIR/.env" | tail -n1)"
fi
if [ -z "${STRATA_API_KEY:-}" ]; then
    echo "STRATA_API_KEY introuvable : lancez d'abord make up (qui crée la clé dans .env)." >&2
    exit 1
fi
STRATA_BASE_URL="http://127.0.0.1:${STRATA_PORT:-1919}/v1"
STAMP="$(date +%Y%m%d-%H%M%S)"

# install_config <modèle> <destination> : sauvegarde, remplace les marqueurs, mode 600.
install_config() {
    local src="$LAB_DIR/configs/$1" dst="$TARGET_HOME/$2"
    mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ]; then
        cp -p "$dst" "$dst.bak-$STAMP"
        echo "  sauvegarde : $dst.bak-$STAMP"
    fi
    sed -e "s#__STRATA_API_KEY__#${STRATA_API_KEY}#g" \
        -e "s#__STRATA_BASE_URL__#${STRATA_BASE_URL}#g" \
        -e "s#\(baseURL: \)http://127.0.0.1:[0-9]*/v1#\1${STRATA_BASE_URL}#" \
        "$src" > "$dst"
    chmod 600 "$dst"
    echo "OK  $dst"
}

echo "Configurations des agents pour Strata ($STRATA_BASE_URL)"
install_config opencode/config.json  .config/opencode/config.json
install_config pi/models.json        .pi/agent/models.json
install_config pi/settings.json      .pi/agent/settings.json
install_config dsh/settings.yaml     .dsh/settings.yaml
install_config dsh/.credentials.yaml .dsh/.credentials.yaml
install_config hermes/config.yaml    .hermes/config.yaml
echo "Configurations appliquées. Relancez make apply-configs si la clé ou STRATA_PORT change."
