# StrataLab

[![Build and pin](https://github.com/abdennebi/StrataLab/actions/workflows/build-publish-ghcr.yml/badge.svg)](https://github.com/abdennebi/StrataLab/actions/workflows/build-publish-ghcr.yml)
[![Lint](https://github.com/abdennebi/StrataLab/actions/workflows/lint.yml/badge.svg)](https://github.com/abdennebi/StrataLab/actions/workflows/lint.yml)
[![Strata](https://img.shields.io/badge/Strata-v0.2.36-0ab887.svg)](https://github.com/Niko1221/Strata)
[![DeepSeek Harness](https://img.shields.io/badge/DSH-v0.3.0--rc.4-blueviolet.svg)](https://github.com/deepseek-ai/deepseek-harness)
[![Landlock LSM Noyau](https://img.shields.io/badge/nono-Confinement%20Noyau%20Landlock-success.svg)](https://nono.sh)
[![Docker AMD64](https://img.shields.io/badge/Architecture-AMD64-blue.svg)](https://github.com/abdennebi/StrataLab/pkgs/container/strata-dsh)
[![CUDA 13](https://img.shields.io/badge/NVIDIA-CUDA%2013-green.svg)](https://developer.nvidia.com/cuda-toolkit)
[![License](https://img.shields.io/badge/Licence-Apache%202.0-orange.svg)](LICENSE)
[![English Documentation](https://img.shields.io/badge/Lang-English-blue.svg)](README.md)

**StrataLab** fait tourner un agent de programmation IA local sur un GPU grand public. Il sert le modèle Mixture-of-Experts de 35 milliards de paramètres **Qwen4-35B-A3B** sur une carte de **8 Go de VRAM** avec le moteur d'inférence [Strata](https://github.com/Niko1221/Strata), et le pilote avec l'agent [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness). L'agent tourne sans accès à internet, dans un bac à sable Landlock ([nono](https://nono.sh)) et des namespaces Bubblewrap.

> English documentation: [README.md](README.md).

## Sommaire

- [Vue d'ensemble](#vue-densemble)
- [Architecture](#architecture)
- [Démarrage rapide](#démarrage-rapide)
- [Utiliser l'agent](#utiliser-lagent)
- [Modèle de sécurité](#modèle-de-sécurité)
- [Le modèle et sa quantification](#le-modèle-et-sa-quantification)
- [Un modèle de 35B sur 8 Go de VRAM](#un-modèle-de-35b-sur-8-go-de-vram)
- [Performances](#performances)
- [Dépannage](#dépannage)
- [Commandes make](#commandes-make)
- [Versions et CI](#versions-et-ci)
- [Licence et remerciements](#licence-et-remerciements)

## Vue d'ensemble

- **Une commande** : `make up` crée la clé d'API, démarre Strata et l'interface web de DSH, et télécharge le modèle au premier démarrage. `make open` ouvre l'interface.
- **Un MoE de 35B sur 8 Go de VRAM** : Strata garde un tiers des experts sur la carte et le reste en RAM verrouillée, avec un contexte de 128 000 tokens. Environ 33 tokens/s en génération sur une RTX 3070 ([mesures](#performances)).
- **Agent isolé** : l'agent atteint le modèle et son espace de travail, et rien d'autre : ni internet, ni les services de l'hôte, ni les fichiers hors du projet.
- **Inférence locale** : les prompts et le code ne quittent jamais la machine. Strata exige une clé d'API, générée localement et jamais commitée.
- **Versions épinglées et reconstruites automatiquement** : le CI suit les versions de Strata et de DSH, publie l'image `strata-dsh` sur GHCR et épingle les deux versions.

## Architecture

<p align="center">
  <img src="docs/images/architecture.svg" alt="Architecture de StrataLab : l'hôte n'accède à la stack que par 127.0.0.1 ; dsh n'est relié qu'au réseau interne agents" width="100%">
</p>

Trois services tournent dans Docker Compose. `strata` sert le modèle sur le GPU à partir de l'image officielle de Strata ; c'est le seul service qui accède à internet, pour télécharger le modèle. `dsh` exécute l'agent et son interface web sur `agents`, un réseau interne sans route vers l'extérieur. `dsh-proxy` est un relais minimal qui publie l'interface sur `127.0.0.1:8080`. `dsh` ne démarre qu'une fois que `strata` répond, modèle chargé.

## Démarrage rapide

### Prérequis

| Élément | Version |
| :--- | :--- |
| Système | Linux x86_64, noyau 5.13+ (Landlock). ARM64 n'est pas pris en charge pour l'instant. |
| GPU | NVIDIA RTX 20 ou plus récent, 8 Go de VRAM ou plus, pilote 580+ (CUDA 13). Testé sur une RTX 3070 8 Go. |
| RAM | 32 Go, la configuration testée. Strata verrouille environ 15 Go en RAM (experts et table PLE). |
| Docker | Docker Engine 25+, Docker Compose v2.20+ (le healthcheck utilise `start_interval`), [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) |
| Disque | Environ 6 Go pour les images et 24 Go pour les données du modèle |

### Démarrer

```bash
git clone https://github.com/abdennebi/StrataLab.git
cd StrataLab
make up
make open
```

Le premier `make up` écrit une clé d'API aléatoire dans `.env` (mode 600, ignoré par git), puis Strata télécharge le pack du modèle (environ 23 Go) dans le volume `stratalab_strata_data` : quelques minutes avec une bonne connexion. `make up` rend la main une fois le modèle chargé : moins d'une minute aux démarrages suivants.

`make open` ouvre l'interface web avec son token d'accès. Sans le token, `http://127.0.0.1:8080` répond 401.

### Arrêter

```bash
make down
```

Le modèle et les sessions de l'agent restent dans les volumes `stratalab_strata_data` et `stratalab_dsh_data`.

### Configuration

À placer dans `.env` ou dans l'environnement de `make up` (voir [`.env.example`](.env.example)) :

| Variable | Défaut | Rôle |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (ce dépôt) | Espace de travail de l'agent. Doit exister et être accessible en écriture à l'UID 1000. Sert aussi à `make dsh-secure` et `make dsh-headless-secure`. |
| `STRATA_MODEL` | `Compact` | Pack Strata : `Compact` (11,5 Go, pour les cartes de 8 à 12 Go), `Balanced` (22,6 Go), `Ultra` (28,1 Go) |
| `STRATA_CONTEXT` | le plus grand qui tient | `32k`, `64k`, `128k` ou un nombre de tokens |
| `STRATA_PARALLEL` | ajusté à la carte | Requêtes traitées en même temps, de 1 à 8 |
| `STRATA_VISION` | `off` | Lecture d'images : `off`, `on`, `gpu`, `cpu` |
| `STRATA_PORT` | `1919` | API de Strata compatible OpenAI, sur `127.0.0.1` |
| `DSH_PORT` | `8080` | Port de l'interface web sur `127.0.0.1` |

Exemple : `PROJECT_DIR=~/mon-projet make up`.

## Utiliser l'agent

**Interface web.** Lancez `make open`, puis donnez une tâche à l'agent dans le chat. Sur une installation neuve, l'interface ouvre un espace de travail par défaut sur `/workspace/project`, le `PROJECT_DIR` monté. Elle propose aussi un explorateur de fichiers, un visualiseur de diffs git et l'historique des sessions.

**En ligne de commande, dans le conteneur.** Même isolation que l'interface :

```bash
docker exec -it -w /workspace/project dsh-web sh -c \
  'DEEPSEEK_BASE_URL=$STRATA_BASE_URL DEEPSEEK_API_KEY=$STRATA_API_KEY \
   node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js \
   --profile headless "Liste les fichiers et résume le README"'
```

**Agents sur l'hôte.** OpenCode, Pi, DSH et Hermes peuvent utiliser Strata directement, via son API sur `127.0.0.1:1919` :

```bash
make install-agents   # installe les quatre agents dans ~/.local/bin (nécessite Node.js 22.19+)
make apply-configs    # écrit leurs configurations avec la clé ; les fichiers existants sont sauvegardés
make test-agents      # vérifie que chaque agent répond à travers Strata
```

Pour lancer DSH sur l'hôte sous nono, limité à `PROJECT_DIR` et `~/.dsh` (avec accès au réseau) :

```bash
make dsh-headless-secure PROMPT="Audite la sécurité de src/auth"
PROJECT_DIR=~/mon-projet make dsh-headless-secure PROMPT="..."
make dsh-secure    # interface web sur l'hôte ; faites d'abord make down, les deux utilisent le port 8080
```

**Autres outils.** L'API de Strata est compatible OpenAI et Anthropic : pointez n'importe quel outil sur `http://127.0.0.1:1919/v1`, avec la clé donnée par `make key` et le modèle `qwen4-35b-a3b-compact`.

## Modèle de sécurité

<p align="center">
  <img src="docs/images/sandbox-layers.svg" alt="Quatre couches imbriquées autour de l'agent : conteneur Docker sur un réseau interne, sandbox Landlock nono, l'agent dsh, un namespace Bubblewrap par commande shell" width="100%">
</p>

| Couche | Ce qu'elle impose | Limites |
| :--- | :--- | :--- |
| **Réseau** | `dsh` n'est relié qu'au réseau interne `agents`. Il joint `strata:8080`, et rien d'autre : ni internet, ni DNS extérieur, ni services de l'hôte. L'interface n'est publiée que sur `127.0.0.1`, via `dsh-proxy` (sans privilège, en lecture seule). | L'agent ne peut ni installer de paquets ni consulter de documentation en ligne (voir plus bas). |
| **Clé d'API** | Strata ne répond qu'aux requêtes qui portent la clé de `.env`. La clé arrive à `dsh` par son environnement, jamais sur une ligne de commande. | Quiconque peut lire `.env` ou lancer `docker inspect` sur cette machine peut lire la clé. |
| **Conteneur** | `dsh` tourne sous l'UID 1000 avec `cap_drop: ALL`. Les deux ports ne sont publiés que sur `127.0.0.1`. | `dsh` a besoin de `seccomp:unconfined` et `apparmor:unconfined` pour Landlock et Bubblewrap. Le moteur `strata` tourne en root dans son conteneur, comme dans l'image officielle. |
| **Landlock (`nono`)** | `dsh` est lancé par `nono run` : lecture et écriture sur `/workspace/project` et `/home/dsh`, lecture sur `/usr/local` et les chemins système autorisés par nono. Le noyau refuse tout le reste. | Nécessite Linux 5.13+. |
| **Bubblewrap** | Chaque commande shell de l'agent tourne dans ses propres namespaces non privilégiés (`bwrap`). | S'ajoute aux limites ci-dessus, sans les remplacer. |
| **Chaîne d'approvisionnement** | Le CI épingle le tag de l'image Strata et la version de `strata-dsh`. Dependabot vérifie chaque semaine les Actions et l'image de base Node. ShellCheck, Hadolint et `docker compose config` tournent sur chaque pull request. | Ce sont les tags qui sont épinglés, pas les digests des images. |

**Donner l'accès à internet à l'agent.** Si un projet en a besoin, ajoutez le réseau `default` à `dsh` dans un `docker-compose.override.yml` :

```yaml
services:
  dsh:
    networks:
      - agents
      - default
```

**Espace de travail.** L'agent peut lire et modifier tout `PROJECT_DIR`, qui vaut par défaut ce dépôt. Le dossier doit déjà exister (sinon la stack refuse de démarrer) et être accessible en écriture à l'UID 1000, l'utilisateur `dsh`. Si votre UID est différent, donnez-lui accès, par exemple avec `setfacl -R -m u:1000:rwX ~/mon-projet`.

## Le modèle et sa quantification

Le modèle est [Qwen4-35B-A3B](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata) (BF16 à l'origine) dans le pack **Compact** de Strata, un fichier `.strata` de 11,49 Go (format `strata_v1.2`, exécuté par le moteur `q4_lite` de Strata). Sa quantification est propre à Strata, ce n'est pas un GGUF :

- **Environ 2,13 bits par poids d'expert en moyenne**, contre 16 pour l'original. La précision varie : les experts les plus utilisés et les premières et dernières couches reçoivent plus de bits. 64,1 % des experts sont stockés à 1,81 bit par poids, 25,2 % à 2,19 bits, 7,7 % à 3,19 et 4,19 bits, et 3,1 % à 4,19 bits.
- **Entraînement conscient de la quantification** : le pack a été entraîné pour fonctionner à cette précision, pas seulement arrondi.
- **Fichiers annexes** : la table de correspondance PLE en Q4 (11,52 Go, en RAM uniquement ; Strata prend la version Q8_0, 21,76 Go, sur les machines qui ont beaucoup de RAM), le drafter MTP (0,38 Go, `--spec 2`) et un cache KV int8 pour un contexte de 131 072 tokens.

Compact échange de la qualité contre de la place. Sur le test de 36 prompts de Strata, il choisit le même token suivant que le modèle original dans 89,3 % des cas, contre 96,8 % pour Balanced et 97,6 % pour Ultra ([source](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata#how-close-is-each-pack-to-the-original)). `STRATA_MODEL` permet de changer de pack : les plus gros répartissent aussi leurs experts en RAM, mais sur la machine de test (8 Go de VRAM, 32 Go de RAM) Balanced n'est pas utilisable. Il ne démarre qu'avec `--ram-reserve-mib 8192` (sinon le noyau tue le moteur faute de RAM), garde 14 % de ses experts sur la carte, lit la table PLE sur le disque et génère environ 7 tokens/s. Changer de pack impose aussi de supprimer le preset de lancement enregistré (`/data/state/strata/launch/docker.json` dans le volume `strata_data`), sinon Strata refuse de démarrer.

**Niveau de réflexion.** Le modèle accepte quatre niveaux : `off`, `low`, `high` (le défaut de Strata quand la requête n'en indique aucun) et `xhigh` ; il n'y a pas de `medium`. L'interface web de dsh est en `high` par défaut et propose un sélecteur à côté du nom du modèle pour en changer à tout moment. OpenCode, Pi et Hermes ne choisissent pas de niveau pour ce modèle : ils tournent donc en `high` (le `reasoning_effort: medium` de Hermes vise OpenRouter et Nous Portal, et Strata traiterait de toute façon `medium` comme `high`). Avec le pack Compact, `low` est nettement moins fiable : réservez-le aux questions simples.

## Un modèle de 35B sur 8 Go de VRAM

Qwen4-35B-A3B est un modèle Mixture-of-Experts : 35 milliards de paramètres au total, mais environ 3 milliards actifs par token. Le pack Compact de Strata (11,5 Go) répartit le travail entre le GPU et la RAM de l'hôte. Mesures sur une RTX 3070 8 Go :

| Partie | Emplacement |
| :--- | :--- |
| Couches denses (« tronc », 2,1 Go) et cache KV | VRAM |
| Experts les plus sollicités : 35,6 % d'entre eux, 3,4 Go | VRAM, classés par le profil de routage de Strata |
| Les autres experts, 4,6 Go | RAM verrouillée, transmis via PCIe |
| Table PLE (n-grammes), 10,7 Go | Verrouillée en RAM |
| Brouillon MTP (prédiction de plusieurs tokens) | VRAM, environ 0,8 Go avec son espace de travail |

Le brouillon MTP devine les tokens suivants, que le modèle vérifie en une seule passe : c'est l'essentiel de la vitesse de génération. La limite `memlock` et `shm_size` dans `docker-compose.yml` permettent à Strata de verrouiller cette mémoire, comme l'exige son guide Docker. `make monitor` affiche en direct la répartition mémoire, la vitesse et les requêtes.

## Performances

Mesures sur une RTX 3070 8 Go (pilote 580.196, PCIe 3.0 x16), Intel Core i7-10700, 32 Go de RAM, avec Strata 0.2.29 (pack Compact, image CUDA 13) et [llama-benchy](https://github.com/eugr/llama-benchy) 0.4.0. Chaque point est la moyenne de 3 essais, cache de préfixe désactivé, 128 tokens générés.

| Contexte déjà présent | Nouveau prompt | Délai avant le premier token | Lecture du prompt | Génération |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 512 | 1,5 s | 353 tokens/s | 38,2 tokens/s |
| 0 | 2 048 | 6,3 s | 327 tokens/s | 33,1 tokens/s |
| 0 | 8 192 | 22,0 s | 372 tokens/s | 34,6 tokens/s |
| 4 096 | 512 | 12,2 s | 378 tokens/s | 34,0 tokens/s |
| 4 096 | 2 048 | 15,8 s | 389 tokens/s | 34,0 tokens/s |
| 4 096 | 8 192 | 32,3 s | 380 tokens/s | 30,6 tokens/s |
| 16 384 | 512 | 43,1 s | 392 tokens/s | 33,7 tokens/s |
| 16 384 | 2 048 | 48,6 s | 379 tokens/s | 33,0 tokens/s |
| 16 384 | 8 192 | 65,4 s | 376 tokens/s | 32,7 tokens/s |

- **La génération tourne entre 31 et 38 tokens/s**, d'un contexte vide jusqu'à 24 600 tokens, grâce au brouillon MTP. Son gain dépend de la prévisibilité du texte.
- **La lecture du prompt tourne à environ 380 tokens/s**. Le délai avant le premier token croît avec ce qu'il faut lire : 6,3 s pour 2 048 tokens, 65 s pour 24 600. Ce sont des pires cas : dans une session d'agent, le cache de préfixe, actif par défaut, évite de relire la conversation précédente (67 % de réussite du cache sur une première tâche d'agent).
- **Par rapport à [FreeTokenLab](https://github.com/abdennebi/FreeTokenLab)** (FreeToken 0.2.4, NVFP4), sur la même machine et avec le même protocole : la génération est 30 à 50 % plus rapide (33 contre 25 tokens/s), la lecture du prompt environ 35 % plus lente (380 contre 600 tokens/s), et le contexte quatre fois plus grand (128 000 contre 32 768 tokens).

Le tableau mesure jusqu'au premier token généré, et calcule la lecture du prompt comme le nombre de tokens lus divisé par ce délai. Résultats bruts : [`docs/benchmarks/rtx3070-8gb-strata-0.2.29-compact.json`](docs/benchmarks/rtx3070-8gb-strata-0.2.29-compact.json). Pour mesurer votre machine, stack démarrée : `make bench` (nécessite [uv](https://docs.astral.sh/uv/)).

## Dépannage

| Symptôme | Cause et solution |
| :--- | :--- |
| `required variable STRATA_API_KEY is missing` | Docker Compose a été lancé sans la clé. Utilisez `make up`, qui la crée dans `.env`. |
| `make up` attend longtemps | Le modèle se télécharge ou se charge. `make logs` montre la progression, `make healthcheck` échoue tant que le modèle ne répond pas. |
| L'interface répond 401 | L'URL doit contenir le token d'accès. Utilisez `make open`. |
| Un outil reçoit 401 de Strata | Il n'envoie pas de clé, ou pas la bonne. Obtenez-la avec `make key` ; après l'avoir changée, relancez `make up` et `make apply-configs`. |
| `bind source path does not exist` | `PROJECT_DIR` n'existe pas. Créez-le d'abord. |
| L'agent ne peut pas écrire dans le projet | Le dossier n'est pas accessible en écriture à l'UID 1000 : `setfacl -R -m u:1000:rwX <dossier>`. |
| Manque de place au premier démarrage | Strata a besoin d'environ 32 Go libres, là où Docker stocke les volumes, pendant le téléchargement. |
| Port 8080 ou 1919 déjà utilisé | Arrêtez l'autre service, ou changez le port : `DSH_PORT=9090 make up`, `STRATA_PORT=1920 make up`. |
| L'agent n'arrive pas à joindre un site web | Comportement attendu : l'agent n'a pas accès à internet. Voir [Modèle de sécurité](#modèle-de-sécurité). |

## Commandes make

| Commande | Description |
| :--- | :--- |
| `make up` | Crée la clé d'API si besoin et démarre la stack |
| `make open` | Ouvre l'interface web de DSH avec son token d'accès |
| `make down` | Arrête et supprime les conteneurs (les volumes sont conservés) |
| `make key` | Affiche la clé d'API de Strata |
| `make logs` | Suit les logs des services |
| `make ps` | Affiche l'état des conteneurs |
| `make monitor` | Ouvre le moniteur de Strata (modèle, vitesse, mémoire, requêtes) |
| `make healthcheck` | Vérifie que Strata répond, modèle chargé ; échoue sinon |
| `make bench` | Mesure les performances avec llama-benchy (voir [Performances](#performances)) |
| `make pull` | Télécharge les images épinglées |
| `make install-agents` | Installe OpenCode, Pi, DSH et Hermes sur l'hôte |
| `make apply-configs` | Configure les agents de l'hôte pour Strata (sauvegarde les fichiers existants) |
| `make test-agents` | Vérifie que chaque agent de l'hôte répond à travers Strata |
| `make dsh-secure` | Lance DSH web sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make dsh-headless-secure` | Exécute une tâche DSH headless sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make docker-build-dsh` | Construit l'image DSH localement |
| `make docker-publish` | Construit et publie l'image DSH `linux/amd64` sur GHCR |
| `make clean` | Supprime les résultats locaux de `make bench` |

## Versions et CI

<p align="center">
  <img src="docs/images/ci-pipeline.svg" alt="Chaîne des versions : synchronisation amont toutes les 6 heures, vérification de l'image Strata et build de strata-dsh, épinglage sur main, make up télécharge les images épinglées" width="100%">
</p>

- `upstream-sync-release.yml` vérifie toutes les 6 heures s'il existe une nouvelle release de Strata ou une nouvelle version npm de DSH. Si l'une a changé, il lance un build avec les deux versions.
- `build-publish-ghcr.yml` vérifie que l'image officielle de Strata existe pour la version, construit l'image `strata-dsh` pour `linux/amd64` et la publie sur GHCR. Il épingle ensuite les versions choisies dans `docker-compose.yml`, le `Makefile`, `Dockerfile.dsh` et les badges du README. Il peut aussi être lancé à la main, ou par le push d'un tag `strata-v*` ou `dsh-v*`.
- `lint.yml` exécute ShellCheck, Hadolint, `docker compose config` et une vérification JSON des configurations d'agents sur chaque pull request et chaque push sur main.

Les diagrammes sont en anglais, communs aux deux versions de la documentation.

## Licence et remerciements

- Sous licence [Apache 2.0](LICENSE).
- Construit sur [Strata](https://github.com/Niko1221/Strata) (MIT), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), [nono](https://nono.sh) et [llama-benchy](https://github.com/eugr/llama-benchy).
- StrataLab succède à [FreeTokenLab](https://github.com/abdennebi/FreeTokenLab), qui sert le même modèle avec FreeToken.
