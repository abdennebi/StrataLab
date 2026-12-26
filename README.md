# StrataLab

[![Build and pin](https://github.com/abdennebi/StrataLab/actions/workflows/build-publish-ghcr.yml/badge.svg)](https://github.com/abdennebi/StrataLab/actions/workflows/build-publish-ghcr.yml)
[![Lint](https://github.com/abdennebi/StrataLab/actions/workflows/lint.yml/badge.svg)](https://github.com/abdennebi/StrataLab/actions/workflows/lint.yml)
[![Strata](https://img.shields.io/badge/Strata-v0.2.44-0ab887.svg)](https://github.com/Niko1221/Strata)
[![DeepSeek Harness](https://img.shields.io/badge/DSH-v0.3.0--rc.5-blueviolet.svg)](https://github.com/deepseek-ai/deepseek-harness)
[![Kernel Landlock LSM](https://img.shields.io/badge/nono-Landlock%20Kernel%20Sandbox-success.svg)](https://nono.sh)
[![Docker AMD64](https://img.shields.io/badge/Architecture-AMD64-blue.svg)](https://github.com/abdennebi/StrataLab/pkgs/container/strata-dsh)
[![CUDA 13](https://img.shields.io/badge/NVIDIA-CUDA%2013-green.svg)](https://developer.nvidia.com/cuda-toolkit)
[![License](https://img.shields.io/badge/License-Apache%202.0-orange.svg)](LICENSE)
[![French Documentation](https://img.shields.io/badge/Lang-Français-red.svg)](README_FR.md)

**StrataLab** runs a local AI coding agent on a consumer GPU. It serves the 35-billion-parameter Mixture-of-Experts model **Qwen4-35B-A3B** on an **8 GB VRAM** card with the [Strata](https://github.com/Niko1221/Strata) inference engine, and drives it with the [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness) coding agent. The agent runs with no internet access, inside a Landlock sandbox ([nono](https://nono.sh)) and Bubblewrap namespaces.

> French documentation: [README_FR.md](README_FR.md).

## Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Quick start](#quick-start)
- [Using the agent](#using-the-agent)
- [Security model](#security-model)
- [The model and its quantization](#the-model-and-its-quantization)
- [Running a 35B model on 8 GB of VRAM](#running-a-35b-model-on-8-gb-of-vram)
- [Performance](#performance)
- [Troubleshooting](#troubleshooting)
- [Make targets](#make-targets)
- [Versions and CI](#versions-and-ci)
- [License and acknowledgements](#license-and-acknowledgements)

## Overview

- **One command**: `make up` creates the API key, starts Strata and the DSH web UI, and downloads the model on first start. `make open` opens the UI.
- **35B MoE on 8 GB of VRAM**: Strata keeps a third of the experts on the card and the rest in pinned host RAM, with a 128K-token context. About 33 tokens/s of generation on an RTX 3070 ([measurements](#performance)).
- **Isolated agent**: the agent can reach the model and its workspace, and nothing else: no internet, no host services, no files outside the project.
- **Local inference**: prompts and code never leave the machine. Strata requires an API key, generated locally and never committed.
- **Pinned and rebuilt automatically**: CI follows Strata and DSH releases, publishes the `strata-dsh` image on GHCR and pins both versions.

## Architecture

<p align="center">
  <img src="docs/images/architecture.svg" alt="StrataLab architecture: the host reaches the stack only through 127.0.0.1; dsh is attached only to the internal agents network" width="100%">
</p>

Three services run in Docker Compose. `strata` serves the model on the GPU from the official Strata image, and is the only service with internet access, used to download the model. `dsh` runs the agent and its web UI on `agents`, an internal network with no route outside. `dsh-proxy` is a minimal relay that publishes the UI on `127.0.0.1:8080`. `dsh` starts only once `strata` answers with the model loaded.

## Quick start

### Prerequisites

| Requirement | Version |
| :--- | :--- |
| OS | Linux x86_64, kernel 5.13+ (Landlock). ARM64 is not supported for now. |
| GPU | NVIDIA RTX 20 series or newer, 8 GB of VRAM or more, driver 580+ (CUDA 13). Tested on an RTX 3070 8 GB. |
| RAM | 32 GB, the tested configuration. Strata pins about 15 GB in host RAM (experts and the PLE table). |
| Docker | Docker Engine 25+, Docker Compose v2.20+ (the healthcheck uses `start_interval`), [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) |
| Disk | About 6 GB for the images and 24 GB for the model data |

### Start

```bash
git clone https://github.com/abdennebi/StrataLab.git
cd StrataLab
make up
make open
```

The first `make up` writes a random API key to `.env` (mode 600, git-ignored), then Strata downloads the model pack (about 23 GB) into the `stratalab_strata_data` volume: a few minutes on a fast link. `make up` returns once the model is loaded: under a minute on later starts.

`make open` opens the web UI with its access token. Without the token, `http://127.0.0.1:8080` answers 401.

### Stop

```bash
make down
```

The model and the agent's sessions stay in the `stratalab_strata_data` and `stratalab_dsh_data` volumes.

### Configuration

Set these in `.env` or in the environment of `make up` (see [`.env.example`](.env.example)):

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (this repository) | The agent's workspace. Must exist and be writable by UID 1000. Also used by `make dsh-secure` and `make dsh-headless-secure`. |
| `STRATA_MODEL` | `Compact` | Strata pack: `Compact` (11.5 GB, for 8 to 12 GB cards), `Balanced` (22.6 GB), `Ultra` (28.1 GB) |
| `STRATA_CONTEXT` | largest that fits | `32k`, `64k`, `128k` or a number of tokens |
| `STRATA_PARALLEL` | fitted to the card | Requests answered at the same time, 1 to 8 |
| `STRATA_VISION` | `off` | Picture reading: `off`, `on`, `gpu`, `cpu` |
| `STRATA_PORT` | `1919` | Strata's OpenAI-compatible API on `127.0.0.1` |
| `DSH_PORT` | `8080` | Port of the web UI on `127.0.0.1` |

Example: `PROJECT_DIR=~/my-project make up`.

## Using the agent

**Web UI.** Run `make open`, then give the agent a task in the chat. On a fresh install the UI opens a default workspace on `/workspace/project`, the mounted `PROJECT_DIR`. The UI also has a file explorer, a git diff viewer and the session history.

**Headless, in the container.** Same isolation as the UI:

```bash
docker exec -it -w /workspace/project dsh-web sh -c \
  'DEEPSEEK_BASE_URL=$STRATA_BASE_URL DEEPSEEK_API_KEY=$STRATA_API_KEY \
   node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js \
   --profile headless "List the files and summarize the README"'
```

**Agents on the host.** OpenCode, Pi, DSH and Hermes can use Strata directly through its API on `127.0.0.1:1919`:

```bash
make install-agents   # installs the four agents in ~/.local/bin (needs Node.js 22.19+)
make apply-configs    # writes their configs with the API key; existing files are backed up first
make test-agents      # checks that each agent answers through Strata
```

To run DSH on the host under nono, confined to `PROJECT_DIR` and `~/.dsh` (with network access):

```bash
make dsh-headless-secure PROMPT="Audit the security of src/auth"
PROJECT_DIR=~/my-project make dsh-headless-secure PROMPT="..."
make dsh-secure    # web UI on the host; run make down first, both use port 8080
```

**Other tools.** Strata's API is OpenAI- and Anthropic-compatible: point any tool at `http://127.0.0.1:1919/v1` with the key from `make key` and the model `qwen4-35b-a3b-compact`.

## Security model

<p align="center">
  <img src="docs/images/sandbox-layers.svg" alt="Four nested layers around the agent: Docker container on an internal network, nono Landlock sandbox, the dsh agent, Bubblewrap namespace per shell command" width="100%">
</p>

| Layer | What it enforces | Limits |
| :--- | :--- | :--- |
| **Network** | `dsh` is attached only to the internal `agents` network. It reaches `strata:8080`, and nothing else: no internet, no outside DNS, no host services. The UI is published on `127.0.0.1` only, through `dsh-proxy` (unprivileged, read-only). | The agent cannot install packages or fetch documentation (see below). |
| **API key** | Strata answers only requests that carry the key from `.env`. The key reaches `dsh` through its environment, never on a command line. | Anyone who can read `.env` or run `docker inspect` on this machine can read the key. |
| **Container** | `dsh` runs as UID 1000 with `cap_drop: ALL`. Both ports are published on `127.0.0.1` only. | `dsh` needs `seccomp:unconfined` and `apparmor:unconfined` for Landlock and Bubblewrap. The `strata` engine runs as root in its container, as the official image does. |
| **Landlock (`nono`)** | `dsh` is started by `nono run`: read and write on `/workspace/project` and `/home/dsh`, read on `/usr/local` and the system paths nono allows. The kernel refuses anything else. | Needs Linux 5.13+. |
| **Bubblewrap** | Each shell command of the agent runs in its own unprivileged namespaces (`bwrap`). | Runs inside the limits above, not instead of them. |
| **Supply chain** | CI pins the Strata image tag and the `strata-dsh` version. Dependabot checks Actions and the Node base image weekly. ShellCheck, Hadolint and `docker compose config` run on every pull request. | Tags are pinned, not image digests. |

**Giving the agent internet access.** If a project needs it, add the `default` network to `dsh` in a `docker-compose.override.yml`:

```yaml
services:
  dsh:
    networks:
      - agents
      - default
```

**Workspace.** The agent can read and modify everything in `PROJECT_DIR`, which defaults to this repository. The directory must already exist (the stack refuses to start otherwise) and be writable by UID 1000, the `dsh` user. If your UID is different, grant access, for example with `setfacl -R -m u:1000:rwX ~/my-project`.

## The model and its quantization

The model is [Qwen4-35B-A3B](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata) (BF16 originally) in Strata's **Compact** pack, a 11.49 GB `.strata` file (format `strata_v1.2`, run by Strata's `q4_lite` engine). Its quantization is Strata's own, not a GGUF:

- **About 2.13 bits per expert weight on average**, against 16 in the original. The precision varies: the experts used most often and the first and last layers get more bits. 64.1 % of the experts are stored at 1.81 bits per weight, 25.2 % at 2.19 bits, 7.7 % at 3.19 and 4.19 bits, and 3.1 % at 4.19 bits.
- **Quantization-aware training**: the pack was trained to work at this precision, not only rounded.
- **Side files**: the PLE lookup table in Q4 (11.52 GB, host RAM only; Strata takes the Q8_0 version, 21.76 GB, on machines with plenty of RAM), the MTP drafter (0.38 GB, `--spec 2`), and an int8 KV cache for a 131,072-token context.

Compact trades quality for size. On Strata's 36-prompt test it picks the same next token as the original model 89.3 % of the time, against 96.8 % for Balanced and 97.6 % for Ultra ([source](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata#how-close-is-each-pack-to-the-original)). Set `STRATA_MODEL` to change pack: the larger ones also spread their experts over host RAM, but on the tested machine (8 GB of VRAM, 32 GB of RAM) Balanced is not usable. It only starts with `--ram-reserve-mib 8192` (otherwise the kernel kills the engine for lack of RAM), keeps 14 % of its experts on the card and reads the PLE table from the drive, and generates about 7 tokens/s. Switching pack also needs the saved launch preset (`/data/state/strata/launch/docker.json` in the `strata_data` volume) removed, or Strata refuses to start.

**Reasoning effort.** The model accepts four levels: `off`, `low`, `high` (Strata's default when a request names none) and `xhigh`; there is no `medium`. The dsh web UI defaults to `high` and has a selector next to the model name to change it at any time. OpenCode, Pi and Hermes do not pick a level for this model, so they run at `high` (Hermes's `reasoning_effort: medium` targets OpenRouter and Nous Portal, and Strata would treat `medium` as `high` anyway). With the Compact pack, `low` is noticeably less reliable: keep it for simple questions.

## Running a 35B model on 8 GB of VRAM

Qwen4-35B-A3B is a Mixture-of-Experts model: 35 billion parameters in total, but only about 3 billion active per token. Strata's Compact pack (11.5 GB) splits the work between the GPU and host RAM. As measured on an RTX 3070 8 GB:

| Part | Where it lives |
| :--- | :--- |
| Dense layers ("trunk", 2.1 GB) and the KV cache | VRAM |
| Experts used most often: 35.6 % of them, 3.4 GB | VRAM, ranked by Strata's routing profile |
| The other experts, 4.6 GB | Pinned host RAM, streamed over PCIe |
| PLE n-gram table, 10.7 GB | Locked in host RAM |
| MTP drafter (multi-token prediction) | VRAM, about 0.8 GB with its scratch space |

The MTP drafter guesses the next tokens and the model checks them in one pass, which is where most of the generation speed comes from. The `memlock` limit and `shm_size` in `docker-compose.yml` let Strata pin that memory, as its Docker guide requires. `make monitor` shows the live memory split, speed and requests.

## Performance

Measured on an RTX 3070 8 GB (driver 580.196, PCIe 3.0 x16), Intel Core i7-10700, 32 GB of RAM, with Strata 0.2.29 (Compact pack, CUDA 13 image) and [llama-benchy](https://github.com/eugr/llama-benchy) 0.4.0. Each point is the mean of 3 runs, with the prefix cache disabled and 128 tokens generated.

| Context already in the conversation | New prompt | Time to first token | Prompt processing | Generation |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 512 | 1.5 s | 353 tokens/s | 38.2 tokens/s |
| 0 | 2,048 | 6.3 s | 327 tokens/s | 33.1 tokens/s |
| 0 | 8,192 | 22.0 s | 372 tokens/s | 34.6 tokens/s |
| 4,096 | 512 | 12.2 s | 378 tokens/s | 34.0 tokens/s |
| 4,096 | 2,048 | 15.8 s | 389 tokens/s | 34.0 tokens/s |
| 4,096 | 8,192 | 32.3 s | 380 tokens/s | 30.6 tokens/s |
| 16,384 | 512 | 43.1 s | 392 tokens/s | 33.7 tokens/s |
| 16,384 | 2,048 | 48.6 s | 379 tokens/s | 33.0 tokens/s |
| 16,384 | 8,192 | 65.4 s | 376 tokens/s | 32.7 tokens/s |

- **Generation runs at 31 to 38 tokens/s** from an empty context to 24,600 tokens, helped by the MTP drafter. Its gain depends on how predictable the text is.
- **Prompt processing runs at about 380 tokens/s**. The time to first token grows with what must be read: 6.3 s for 2,048 tokens, 65 s for 24,600. These are worst cases: in an agent session the prefix cache, on by default, avoids reading the earlier conversation again (67 % cache hits on a first agent task).
- **Compared with [FreeTokenLab](https://github.com/abdennebi/FreeTokenLab)** (FreeToken 0.2.4, NVFP4) on the same machine and protocol: generation is 30 to 50 % faster (33 against 25 tokens/s), prompt processing is about 35 % slower (380 against 600 tokens/s), and the context is four times larger (128K against 32K).

The table measures up to the first generated token, and computes prompt processing as the tokens read divided by that time. Raw results: [`docs/benchmarks/rtx3070-8gb-strata-0.2.29-compact.json`](docs/benchmarks/rtx3070-8gb-strata-0.2.29-compact.json). To measure your own machine, with the stack running: `make bench` (needs [uv](https://docs.astral.sh/uv/)).

## Troubleshooting

| Symptom | Cause and fix |
| :--- | :--- |
| `required variable STRATA_API_KEY is missing` | Docker Compose was run without the key. Use `make up`, which creates it in `.env`. |
| `make up` waits for a long time | The model is downloading or loading. `make logs` shows the progress, `make healthcheck` fails until the model answers. |
| The UI answers 401 | The URL needs the access token. Use `make open`. |
| A tool gets 401 from Strata | It sends no key or the wrong one. Get it with `make key`; after changing it, run `make up` and `make apply-configs` again. |
| `bind source path does not exist` | `PROJECT_DIR` does not exist. Create it first. |
| The agent cannot write in the project | The directory is not writable by UID 1000: `setfacl -R -m u:1000:rwX <dir>`. |
| Not enough disk space during the first start | Strata needs about 32 GB free where Docker stores volumes, during the download. |
| Port 8080 or 1919 already in use | Stop the other service, or change the port: `DSH_PORT=9090 make up`, `STRATA_PORT=1920 make up`. |
| The agent cannot reach a website | Expected: the agent has no internet access. See [Security model](#security-model). |

## Make targets

| Command | Description |
| :--- | :--- |
| `make up` | Create the API key if needed and start the stack |
| `make open` | Open the DSH web UI with its access token |
| `make down` | Stop and remove the containers (volumes are kept) |
| `make key` | Print Strata's API key |
| `make logs` | Follow the logs of the services |
| `make ps` | Show container status |
| `make monitor` | Open Strata's live monitor (model, speed, memory, requests) |
| `make healthcheck` | Check that Strata answers with the model loaded; fails otherwise |
| `make bench` | Measure performance with llama-benchy (see [Performance](#performance)) |
| `make pull` | Pull the pinned images |
| `make install-agents` | Install OpenCode, Pi, DSH and Hermes on the host |
| `make apply-configs` | Configure the host agents for Strata (backs up existing files) |
| `make test-agents` | Check that each host agent answers through Strata |
| `make dsh-secure` | Run DSH web on the host under nono, in `PROJECT_DIR` |
| `make dsh-headless-secure` | Run a headless DSH task on the host under nono, in `PROJECT_DIR` |
| `make docker-build-dsh` | Build the DSH image locally |
| `make docker-publish` | Build and push the `linux/amd64` DSH image to GHCR |
| `make clean` | Remove local `make bench` results |

## Versions and CI

<p align="center">
  <img src="docs/images/ci-pipeline.svg" alt="Version pipeline: upstream sync every 6 hours, check the Strata image and build strata-dsh, pin on main, make up pulls the pinned images" width="100%">
</p>

- `upstream-sync-release.yml` checks every 6 hours for a new Strata release or DSH npm version. If one changed, it starts a build with both versions.
- `build-publish-ghcr.yml` checks that the official Strata image exists for the version, builds the `strata-dsh` image for `linux/amd64` and pushes it to GHCR. It then pins the versions it chose in `docker-compose.yml`, the `Makefile`, `Dockerfile.dsh` and the README badges. It can also be started by hand, or by pushing a `strata-v*` or `dsh-v*` tag.
- `lint.yml` runs ShellCheck, Hadolint, `docker compose config` and a JSON check of the agent configs on every pull request and push to main.

## License and acknowledgements

- Licensed under [Apache 2.0](LICENSE).
- Built on [Strata](https://github.com/Niko1221/Strata) (MIT), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), [nono](https://nono.sh) and [llama-benchy](https://github.com/eugr/llama-benchy).
- StrataLab succeeds [FreeTokenLab](https://github.com/abdennebi/FreeTokenLab), which serves the same model with FreeToken.
