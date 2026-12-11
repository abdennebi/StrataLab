#!/usr/bin/env bash
set -euo pipefail

# Adresse de l'API Strata. Par défaut, le port publié sur l'hôte (image lancée seule ou en
# network_mode: host). docker-compose.yml la remplace par le nom du service sur le réseau
# interne : http://strata:8080/v1
STRATA_BASE_URL="${STRATA_BASE_URL:-http://127.0.0.1:1919/v1}"

# Strata refuse toute requête sans sa clé : make up la génère dans .env et compose la passe ici.
if [ -z "${STRATA_API_KEY:-}" ]; then
    echo "dsh-entrypoint: STRATA_API_KEY est vide ; lancez la stack avec make up (qui crée la clé dans .env)." >&2
    exit 1
fi

# Adresse d'écoute de l'interface web. dsh web refuse 0.0.0.0 et exige une
# adresse concrète. "auto" prend l'adresse du conteneur sur son réseau, ce que
# fait docker-compose.yml ; le défaut 127.0.0.1 n'expose rien hors du conteneur.
DSH_BIND_HOST="${DSH_BIND_HOST:-127.0.0.1}"
if [ "$DSH_BIND_HOST" = "auto" ]; then
    DSH_BIND_HOST="$(hostname -i | awk '{print $1}')"
fi
# Adresse publique annoncée et acceptée par le contrôle d'origine de dsh
# (ex : http://127.0.0.1:8080/ quand un relais publie le port sur l'hôte).
DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-}"
web_args=(--host "$DSH_BIND_HOST")
if [ -n "$DSH_PUBLIC_URL" ]; then
    public_authority="${DSH_PUBLIC_URL#*://}"
    public_authority="${public_authority%%/*}"
    web_args+=(--public-url "$DSH_PUBLIC_URL" --trusted-host "$public_authority")
fi

# Ensure nono state directory exists
mkdir -p /var/nono
export HOME="/home/dsh"
export DSH_HOME="/home/dsh/.dsh"
export DEEPSEEK_BASE_URL="$STRATA_BASE_URL"
export DEEPSEEK_API_KEY="$STRATA_API_KEY"
export OPENAI_API_BASE="$STRATA_BASE_URL"
export OPENAI_API_KEY="$STRATA_API_KEY"
# Les modules natifs de dsh sont chargés directement depuis /usr/local (lecture
# autorisée par nono). Sans cette variable, le chargeur les copie d'abord dans
# /tmp, et nono refuse de charger un fichier .so créé pendant la même session :
# dsh plantait au premier démarrage de chaque conteneur neuf.
export NARB_DISABLE_NATIVE_CACHE=1
# Exportées ci-dessus, ces variables (clé comprise) passent à dsh par l'environnement de
# nono, sans jamais apparaître sur une ligne de commande visible dans la liste des processus.
export STRATA_API_KEY

# Espace de travail par défaut : sans dossier Documents (absent d'un conteneur), dsh ne peut
# pas créer le premier espace de travail. stratalab.patch.yml fixe documentsDirectory ; ce lien fait
# pointer le dossier par défaut vers le projet monté.
mkdir -p /home/dsh/Documents/deepseek-harness
ln -sfn /workspace/project /home/dsh/Documents/deepseek-harness/default-workspace

# dsh importe settings.yaml à son démarrage (et le renomme en settings.yaml.imported) :
# on le recopie à chaque démarrage, avec l'adresse Strata de ce conteneur.
mkdir -p /home/dsh/.dsh
if [ -f /etc/dsh/settings.yaml ]; then
    sed -E "s#(baseURL: )https?://[^[:space:]]+/v1#\1${STRATA_BASE_URL}#" /etc/dsh/settings.yaml > /home/dsh/.dsh/settings.yaml
fi
# Les clés sont réécrites à chaque démarrage : une nouvelle clé dans .env est prise en compte.
if [ -f /etc/dsh/.credentials.yaml ]; then
    umask 077
    sed "s#__STRATA_API_KEY__#${STRATA_API_KEY}#g" /etc/dsh/.credentials.yaml > /home/dsh/.dsh/.credentials.yaml
    umask 022
fi

# Run nono with Landlock kernel sandboxing and full workspace/home access
HOME=/var/nono exec nono run \
  --allow /workspace/project \
  --allow /home/dsh \
  --read /usr/local \
  --no-rollback-prompt \
  -- \
  env HOME=/home/dsh DSH_HOME=/home/dsh/.dsh \
      node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js \
        --profile web --patch /usr/local/share/stratalab/dsh.patch.yml "${web_args[@]}" "$@"
