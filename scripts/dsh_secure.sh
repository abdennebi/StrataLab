#!/usr/bin/env bash
# ==============================================================================
# dsh_secure.sh — Lancement de DeepSeek Harness sous confinement noyau nono (Landlock)
# Lancé depuis le dossier de travail de l'agent (make dsh-secure / dsh-headless-secure).
# ==============================================================================
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCAL_BIN="$(readlink -f "$HOME/.local/bin")"
export PATH="$LOCAL_BIN:$PATH"
NONO_VERSION="${NONO_VERSION:-v0.83.0}"
if ! command -v nono &>/dev/null; then
    echo "→ nono n'est pas encore installé. Installation automatique (${NONO_VERSION})..."
    curl -fsSL https://nono.sh/install.sh | NONO_VERSION="${NONO_VERSION}" sh
    export PATH="$HOME/.local/bin:$PATH"
fi

# Clé et port de Strata : fournis par l'environnement (make), sinon lus dans .env.
if [ -z "${STRATA_API_KEY:-}" ] && [ -f "$LAB_DIR/.env" ]; then
    STRATA_API_KEY="$(sed -n 's/^STRATA_API_KEY=//p' "$LAB_DIR/.env" | tail -n1)"
fi
if [ -z "${STRATA_API_KEY:-}" ]; then
    echo "STRATA_API_KEY introuvable : lancez d'abord make up (qui crée la clé dans .env)." >&2
    exit 1
fi
STRATA_BASE_URL="http://127.0.0.1:${STRATA_PORT:-1919}/v1"

export STRATA_API_KEY
export DEEPSEEK_BASE_URL="$STRATA_BASE_URL"
export DEEPSEEK_API_KEY="$STRATA_API_KEY"
export OPENAI_API_BASE="$STRATA_BASE_URL"
export OPENAI_API_KEY="$STRATA_API_KEY"
# Charge les modules natifs de dsh en place au lieu de les copier dans /tmp :
# nono refuse de charger un .so créé pendant la même session.
export NARB_DISABLE_NATIVE_CACHE=1

MODE="${1:-web}"
if [ $# -gt 0 ]; then
    shift
fi

echo "========================================================"
echo "  DeepSeek Harness (Confinement Noyau nono / Landlock)"
echo "========================================================"
echo "  - Espace de travail autorisé : $(pwd) (r+w)"
echo "  - Configuration autorisée   : $HOME/.dsh (r+w)"
echo "  - Moteur LLM Strata         : $STRATA_BASE_URL"
echo "  - Accès système sensible    : INTERDIT (~/.ssh, ~/.aws, /etc)"
echo "  - Mode d'exécution          : dsh $MODE"
echo "========================================================"

# Chemins réels (liens résolus) : nono n'autorise pas un dossier à travers un lien symbolique.
mkdir -p "$HOME/.dsh/tmp"
# nono interdit /tmp : les fichiers temporaires de dsh (sorties volumineuses) vont sous ~/.dsh.
export TMPDIR="$HOME/.dsh/tmp"
real() { readlink -f "$1"; }
exec nono run \
  --allow . \
  --allow "$(real "$HOME/.dsh")" \
  --read "$(real "$HOME/.local/bin")" \
  --read "$(real "$HOME/.local/lib")" \
  --no-rollback-prompt \
  -- \
  dsh "$MODE" "$@"
