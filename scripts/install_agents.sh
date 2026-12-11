#!/usr/bin/env bash
# ==============================================================================
# install_agents.sh — Installe sur l'hôte les agents de code utilisables avec Strata
# (OpenCode, Pi, DeepSeek Harness, Hermes), dans ~/.local/bin. Ne réinstalle pas
# un agent déjà présent. Node.js 22.19+ est nécessaire pour Pi et dsh.
# ==============================================================================
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

if ! command -v node &>/dev/null || [ "$(printf '%s\n%s\n' v22.19.0 "$(node -v)" | sort -V | head -n1)" != v22.19.0 ]; then
    echo "Node.js 22.19 ou plus récent est requis pour Pi et dsh (https://nodejs.org)." >&2
    exit 1
fi

echo "1. OpenCode"
if ! command -v opencode &>/dev/null; then
    curl -fsSL https://opencode.ai/install | bash
else
    echo "   déjà installé : $(command -v opencode)"
fi

echo "2. Pi Coding Agent"
if ! command -v pi &>/dev/null; then
    npm install -g @earendil-works/pi-coding-agent
else
    echo "   déjà installé : $(command -v pi) ($(pi --version))"
fi

echo "3. DeepSeek Harness (dsh)"
if ! command -v dsh &>/dev/null; then
    npm install -g @deepseek-ai/dsh
else
    echo "   déjà installé : $(command -v dsh) ($(dsh --version))"
fi

echo "4. Hermes Agent (Nous Research)"
if ! command -v hermes &>/dev/null; then
    curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --skip-setup --non-interactive
else
    echo "   déjà installé : $(command -v hermes)"
fi

echo "Agents installés. Étape suivante : make apply-configs"
