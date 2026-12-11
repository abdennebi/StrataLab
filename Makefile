# ==============================================================================
# StrataLab — Makefile
# ==============================================================================

SHELL := /bin/bash
.DEFAULT_GOAL := help

# Variables
STRATA_IMAGE ?= ghcr.io/niko1221/strata:0.2.29-cuda13
STRATA_MODEL_ID ?= qwen4-35b-a3b-compact
STRATA_PORT ?= 1919
DSH_PORT ?= 8080
REGISTRY ?= ghcr.io
OWNER ?= abdennebi
DSH_VERSION ?= 0.2.2-rc.5
PLATFORMS ?= linux/amd64
# Transmis à docker compose (ports publiés et adresse acceptée par dsh).
export STRATA_PORT
export DSH_PORT
# Répertoire du Makefile (chemin absolu), pour appeler les scripts d'où que l'on lance make.
ROOT_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
# Espace de travail de l'agent, comme dans docker-compose.yml (par défaut : ce dépôt).
PROJECT_DIR ?= $(ROOT_DIR)
PROMPT ?= Analyse le projet et liste les points clés d'architecture
# Passé par l'environnement, sans expansion par make : guillemets, $ et accents
# graves arrivent tels quels à dsh.
override PROMPT := $(value PROMPT)
export PROMPT
# Lit la clé d'API de Strata dans .env (créé par make up).
READ_KEY = sed -n 's/^STRATA_API_KEY=//p' "$(ROOT_DIR)/.env" 2>/dev/null | tail -n1

# Couleurs pour l'affichage
CYAN  := \033[36m
GREEN := \033[32m
YELLOW:= \033[33m
RED   := \033[31m
RESET := \033[0m

.PHONY: help
help: ## Affiche l'aide et la liste des commandes disponibles
	@echo -e "$(CYAN)══════════════════════════════════════════════════════════════$(RESET)"
	@echo -e "$(GREEN)  StrataLab — Commandes$(RESET)"
	@echo -e "$(CYAN)══════════════════════════════════════════════════════════════$(RESET)"
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  $(CYAN)%-22s$(RESET) %s\n", $$1, $$2}'
	@echo ""

# ==============================================================================
# 1. La stack Docker Compose
# ==============================================================================

.PHONY: env
env: ## Crée .env avec une clé d'API Strata aléatoire, s'il n'existe pas encore
	@if [ -z "$$($(READ_KEY))" ]; then \
		umask 077; printf 'STRATA_API_KEY=%s\n' "$$(openssl rand -hex 24)" >> "$(ROOT_DIR)/.env"; \
		echo -e "$(GREEN)→ Clé d'API Strata créée dans .env$(RESET)"; \
	fi

.PHONY: up
up: env ## Lance la stack (Strata + interface web DSH) ; le premier démarrage télécharge le modèle
	@echo -e "$(GREEN)→ Démarrage de la stack (Strata + DSH)...$(RESET)"
	@docker compose up -d
	@echo -e "$(GREEN)══════════════════════════════════════════════════════════════$(RESET)"
	@echo -e "$(GREEN)  API Strata         : http://127.0.0.1:$(STRATA_PORT)/v1 (clé : make key)$(RESET)"
	@echo -e "$(GREEN)  DeepSeek Harness   : make open$(RESET)"
	@echo -e "$(GREEN)══════════════════════════════════════════════════════════════$(RESET)"

.PHONY: down
down: ## Arrête et supprime les conteneurs (le modèle et les sessions restent dans les volumes)
	@docker compose down

.PHONY: open
open: ## Ouvre l'interface Web de DeepSeek Harness avec son token d'accès
	@url=$$(docker logs dsh-web 2>&1 | grep -oE 'http://[^ ]+[?]token=[A-Za-z0-9_-]+' | tail -n1); \
	[ -n "$$url" ] || { echo -e "$(RED)URL d'accès introuvable dans les logs de dsh-web. La stack tourne-t-elle ? (make up)$(RESET)" >&2; exit 1; }; \
	echo -e "$(GREEN)→ Ouverture de $$url$(RESET)"; \
	xdg-open "$$url" 2>/dev/null || sensible-browser "$$url" 2>/dev/null || open "$$url" 2>/dev/null || echo "Ouvrez $$url dans votre navigateur."

.PHONY: key
key: ## Affiche la clé d'API de Strata (pour brancher un autre outil)
	@k=$$($(READ_KEY)); [ -n "$$k" ] || { echo -e "$(RED)Pas de clé : lancez make up$(RESET)" >&2; exit 1; }; echo "$$k"

.PHONY: logs
logs: ## Suit les logs des services
	@docker compose logs -f

.PHONY: ps
ps: ## Affiche l'état des conteneurs
	@docker compose ps

.PHONY: pull
pull: ## Télécharge les images épinglées
	@docker compose pull

.PHONY: monitor
monitor: ## Ouvre le moniteur de Strata (modèle, vitesse, mémoire, requêtes)
	@docker exec -it strata-server sh -c 'STRATA_API_KEY=$$(strata launch --show-key --preset docker) strata monitor --url http://127.0.0.1:8080 --credential-env STRATA_API_KEY'

# ==============================================================================
# 2. Agents sur l'hôte (sous nono pour dsh)
# ==============================================================================

.PHONY: install-agents
install-agents: ## Installe OpenCode, Pi, DSH et Hermes sur l'hôte (~/.local/bin)
	@"$(ROOT_DIR)/scripts/install_agents.sh"

.PHONY: apply-configs
apply-configs: env ## Configure les agents de l'hôte pour Strata (sauvegarde les fichiers existants)
	@"$(ROOT_DIR)/scripts/apply_configs.sh"

.PHONY: test-agents
test-agents: ## Vérifie que chaque agent de l'hôte répond à travers Strata
	@"$(ROOT_DIR)/scripts/test_agents.sh"

.PHONY: dsh-secure
dsh-secure: ## Lance DSH Web sur l'hôte sous nono (Landlock), dans PROJECT_DIR
	@echo -e "$(GREEN)→ Lancement de DeepSeek Harness sous confinement nono (Landlock)...$(RESET)"
	@test -d "$(PROJECT_DIR)" || { echo -e "$(RED)PROJECT_DIR introuvable : $(PROJECT_DIR)$(RESET)" >&2; exit 1; }
	@cd "$(PROJECT_DIR)" && "$(ROOT_DIR)/scripts/dsh_secure.sh" web --port $(DSH_PORT)

.PHONY: dsh-headless-secure
dsh-headless-secure: ## Exécute une tâche DSH headless sous nono dans PROJECT_DIR (ex: make dsh-headless-secure PROMPT="...")
	@echo -e "$(GREEN)→ Exécution headless sécurisée avec nono...$(RESET)"
	@test -d "$(PROJECT_DIR)" || { echo -e "$(RED)PROJECT_DIR introuvable : $(PROJECT_DIR)$(RESET)" >&2; exit 1; }
	@cd "$(PROJECT_DIR)" && "$(ROOT_DIR)/scripts/dsh_secure.sh" --profile headless "$$PROMPT"

# ==============================================================================
# 3. Image DSH
# ==============================================================================

.PHONY: docker-build-dsh
docker-build-dsh: ## Construit localement l'image DSH
	@docker build --build-arg DSH_VERSION=$(DSH_VERSION) -t $(REGISTRY)/$(OWNER)/strata-dsh:$(DSH_VERSION) -f Dockerfile.dsh .

.PHONY: docker-publish
docker-publish: ## Construit et publie l'image DSH (linux/amd64) sur GHCR
	@docker buildx build --platform $(PLATFORMS) --build-arg DSH_VERSION=$(DSH_VERSION) -t $(REGISTRY)/$(OWNER)/strata-dsh:$(DSH_VERSION) -f Dockerfile.dsh --push .
	@echo -e "$(GREEN)Publication terminée : $(REGISTRY)/$(OWNER)/strata-dsh:$(DSH_VERSION)$(RESET)"

# ==============================================================================
# 4. Diagnostics
# ==============================================================================

.PHONY: bench
bench: ## Mesure les performances avec llama-benchy (lecture du prompt et génération, contexte 0 à 16k)
	@command -v uvx >/dev/null || { echo -e "$(RED)uvx introuvable : installez uv (https://docs.astral.sh/uv/)$(RESET)" >&2; exit 1; }
	@k=$$($(READ_KEY)); [ -n "$$k" ] || { echo -e "$(RED)Pas de clé : lancez make up$(RESET)" >&2; exit 1; }; \
	tok="$(ROOT_DIR)/.bench-tokenizer"; \
	docker cp -q strata-server:/data/Strata-data/packs/$(STRATA_MODEL_ID)/tokenizer-hf/. "$$tok" || { echo -e "$(RED)Tokenizer du pack introuvable : la stack tourne-t-elle ? (make up)$(RESET)" >&2; exit 1; }; \
	uvx llama-benchy@0.4.0 --base-url http://127.0.0.1:$(STRATA_PORT)/v1 --api-key "$$k" \
	  --model $(STRATA_MODEL_ID) --tokenizer "$$tok" \
	  --pp 512 2048 8192 --depth 0 4096 16384 --tg 128 --runs 3 \
	  --no-cache --latency-mode none --format json --save-result bench-results.json
	@echo -e "$(GREEN)Résultats dans bench-results.json$(RESET)"

.PHONY: healthcheck
healthcheck: ## Vérifie que Strata a chargé le modèle et répond (échoue sinon)
	@k=$$($(READ_KEY)); [ -n "$$k" ] || { echo -e "$(RED)Pas de clé : lancez make up$(RESET)" >&2; exit 1; }; \
	body=$$(curl -sf -H "Authorization: Bearer $$k" http://127.0.0.1:$(STRATA_PORT)/v1/models) || { echo -e "$(RED)Strata ne répond pas sur le port $(STRATA_PORT) (modèle en cours de chargement ?)$(RESET)" >&2; exit 1; }; \
	echo "$$body" | jq '.data[] | {id, status: .status.value, context_length}'; \
	echo "$$body" | jq -e '.data | length > 0' >/dev/null || { echo -e "$(YELLOW)Aucun modèle chargé$(RESET)" >&2; exit 1; }

.PHONY: clean
clean: ## Supprime les résultats locaux de make bench et le tokenizer copié
	@rm -f "$(ROOT_DIR)/bench-results.json"
	@rm -f "$(ROOT_DIR)"/.bench-tokenizer/*.json "$(ROOT_DIR)"/.bench-tokenizer/*.jinja "$(ROOT_DIR)"/.bench-tokenizer/*.done
	@echo -e "$(GREEN)Nettoyage terminé.$(RESET)"
