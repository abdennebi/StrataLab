#!/usr/bin/env bash
# ==============================================================================
# test_agents.sh — Vérifie que chaque agent de l'hôte répond à travers Strata
# Prérequis : la stack tourne (make up) et les configurations sont appliquées
# (make apply-configs). Chaque agent reçoit une consigne courte ; le script
# signale ceux qui échouent sans s'arrêter au premier.
# ==============================================================================
set -uo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
if [ -z "${STRATA_API_KEY:-}" ] && [ -f "$LAB_DIR/.env" ]; then
    STRATA_API_KEY="$(sed -n 's/^STRATA_API_KEY=//p' "$LAB_DIR/.env" | tail -n1)"
fi
export STRATA_API_KEY="${STRATA_API_KEY:-}"
STRATA_BASE_URL="http://127.0.0.1:${STRATA_PORT:-1919}/v1"
# dsh en mode headless ne lit pas settings.yaml : il prend l'adresse et la clé dans l'environnement.
export DEEPSEEK_BASE_URL="$STRATA_BASE_URL" DEEPSEEK_API_KEY="$STRATA_API_KEY"
export OPENAI_API_BASE="$STRATA_BASE_URL" OPENAI_API_KEY="$STRATA_API_KEY"
export NARB_DISABLE_NATIVE_CACHE=1
TIMEOUT="${AGENT_TIMEOUT:-300}"
failed=0

run() {
    local name="$1"; shift
    echo "== $name"
    if out=$(timeout "$TIMEOUT" "$@" 2>&1) && grep -qi "ok" <<<"$out"; then
        echo "   OK : $(tail -n1 <<<"$out" | cut -c1-80)"
    else
        echo "   ÉCHEC"; tail -n5 <<<"$out" | sed 's/^/   /'
        failed=1
    fi
}

run "Pi"       pi -p "Réponds uniquement par : PI OK"
run "dsh"      dsh --profile headless "Réponds uniquement par : DSH OK"
run "Hermes"   hermes -z "Réponds uniquement par : HERMES OK"
run "OpenCode" opencode run "Réponds uniquement par : OPENCODE OK"

if [ "$failed" -eq 0 ]; then echo "Tous les agents répondent."; else echo "Au moins un agent a échoué." >&2; fi
exit "$failed"
