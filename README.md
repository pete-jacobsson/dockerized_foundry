# Dockerized Foundry VTT

Control plane for running [Foundry Virtual Tabletop](https://foundryvtt.com/) in Docker using the [felddy/foundryvtt](https://github.com/felddy/foundryvtt-docker) image, exposing it on the internet through a **Cloudflare Tunnel**, and later attaching **sidecar services** via an in-world bridge module.

Foundry is not redistributed here. The container downloads and licenses it with your foundryvtt.com account.

**Default deployment:** Cloudflare Tunnel. No port forwarding, no public `:30000`, TLS at Cloudflare’s edge. That is the least-resistance way to play over the internet (including CGNAT / home networks).

---

## Table of contents

- [Prerequisites](#prerequisites)
- [Repository layout](#repository-layout)
- [Quick start (internet play)](#quick-start-internet-play)
- [Lifecycle scripts](#lifecycle-scripts)
- [Configuration and secrets](#configuration-and-secrets)
- [Marketplace and premium content](#marketplace-and-premium-content)
- [Dockerized modules (sidecars)](#dockerized-modules-sidecars)
- [Writing a dockerized module](#writing-a-dockerized-module)
- [Foundry API reference](#foundry-api-reference)
- [Operations](#operations)
- [Troubleshooting](#troubleshooting)
- [Legal](#legal)

---

## Prerequisites

- Docker with Compose (`docker compose`).
- A [foundryvtt.com](https://foundryvtt.com) account with a **purchased license**.
- A **Cloudflare** account and a **domain** whose DNS Cloudflare manages (free plan is enough).
- `cloudflared` on the host **once**, to create the tunnel and DNS route ([install](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/)).

Optional later: extra CPU/RAM for large maps, A/V, and sidecars.

---

## Repository layout

```text
dockerized_foundry/
├── README.md
├── compose.yaml                          # foundry + cloudflared (+ commented sidecar)
├── .env.example                          # copy to .env
├── foundry_secrets.json.example          # copy to foundry_secrets.json
├── scripts/
│   ├── install.sh
│   ├── uninstall.sh
│   └── update.sh
├── volumes/
│   ├── foundry_data/                     # persistent Foundry user data (gitignored)
│   └── cloudflare_config/
│       ├── config.yml.example
│       └── tunnel_creds.json             # created by cloudflared (gitignored)
└── modules/                              # optional: bridge packages + sidecar builds
```

| Host path | Container | Contents |
|-----------|-----------|----------|
| `./volumes/foundry_data` | `/data` | Worlds, systems, modules, logs, download cache |
| `./volumes/cloudflare_config` | `/etc/cloudflared` | Tunnel ID, ingress, credentials |

World content lives under `volumes/foundry_data/Data/` (`modules`, `worlds`, `systems`).

---

## Quick start (internet play)

Players hit `https://<your-host>/`. The host never opens inbound ports.

```text
Players --HTTPS--> Cloudflare edge <==outbound tunnel== cloudflared --> foundry:30000
```

### 1. Environment and secrets

```bash
cp .env.example .env
cp foundry_secrets.json.example foundry_secrets.json
```

Edit `.env`: set `FOUNDRY_HOSTNAME` to the hostname players will use (e.g. `vtt.example.com`). Keep `FOUNDRY_CONTAINER_HOSTNAME` **unchanged forever** (license binding).

Edit `foundry_secrets.json`: foundryvtt.com username/password and the Foundry **setup admin** password. Prefer this file over putting the account password in Compose env. A timed download URL (`FOUNDRY_RELEASE_URL`) is an alternative if you add it to `compose.yaml` and omit password fields; see [felddy](https://github.com/felddy/foundryvtt-docker).

### 2. Cloudflare Tunnel (one time)

```bash
cloudflared tunnel login
cloudflared tunnel create \
  --credentials-file ./volumes/cloudflare_config/tunnel_creds.json vtt
```

Copy `volumes/cloudflare_config/config.yml.example` to `config.yml`. Set:

- `tunnel:` to the UUID printed by `tunnel create`
- `ingress[0].hostname` to the same value as `FOUNDRY_HOSTNAME`

```bash
cloudflared tunnel route dns vtt vtt.example.com   # your hostname
```

### 3. Cloudflare edge settings

For that hostname, **bypass cache** and **do not minify JavaScript**. Cached or minified Foundry assets commonly freeze the login screen or break WebSockets.

### 4. Start

```bash
./scripts/install.sh
# or: docker compose up --detach
```

Open `https://<FOUNDRY_HOSTNAME>`. Complete setup, create a world, install modules in the UI.

`compose.yaml` does **not** publish port 30000. That is intentional.

---

## Lifecycle scripts

| Script | Behavior |
|--------|----------|
| `./scripts/install.sh` | Creates dirs, refuses to start until `.env`, secrets, tunnel config, and `tunnel_creds.json` exist; then `compose pull` + `up -d` |
| `./scripts/uninstall.sh` | `compose down`; data kept. `--purge-data` deletes `volumes/foundry_data`. `--purge-images` removes local images |
| `./scripts/update.sh` | Pull images and recreate. **Do not** use Foundry’s in-app “Update Software” (disabled in this image) |

---

## Configuration and secrets

Sensitive values stay in `foundry_secrets.json` (gitignored). Public hostname and image pin live in `.env`.

Felddy download order: `FOUNDRY_RELEASE_URL`, else username + password, else a zip in `CONTAINER_CACHE`.

**License hostname:** Compose `hostname:` (`FOUNDRY_CONTAINER_HOSTNAME`) must be stable. A random container ID invalidates the license every restart.

**Proxy vars** (already set in Compose): `FOUNDRY_PROXY_SSL=true`, `FOUNDRY_PROXY_PORT=443`, `FOUNDRY_HOSTNAME` = public DNS name so invitation links and A/V use HTTPS.

In-app config GUI does not persist unless `CONTAINER_PRESERVE_CONFIG=true`. Prefer `.env` / secrets.

---

## Marketplace and premium content

Install free modules from **Add-on Modules → Install Module**. They persist under `volumes/foundry_data/Data/modules/` as long as that directory is kept.

Premium packages show **Not Owned** when the license account is not the account that bought the content. Use the **same** foundryvtt.com account for license download and marketplace keys; redeem keys on the website first.

Manifest URL or a trusted extract into `Data/modules/<id>/` also works.

---

## Dockerized modules (sidecars)

Long-term goal: extra containers that talk to Foundry through a thin **bridge module**, not a public Foundry REST API (there isn’t one).

```text
Compose network `foundry` (`foundry_internal`)
  foundry:30000  ◄── HTTP/WS ──►  sidecar (no published ports)
        │
        └── loads volumes/foundry_data/Data/modules/<bridge>/
Players only see Cloudflare → foundry.
```

| Pattern | Use |
|---------|-----|
| **A. Bridge + sidecar** (this repo) | Automation, bots, heavy work in Go/Python/Node |
| **B. In-process module only** | Logic fits in Foundry JS |
| **C. Community REST relay** | If you need a richer HTTP surface |
| **D. File mounts** | Asset pipelines, not live game API |

Bridge code must call `http://<compose-service-name>:port`, never `localhost` (wrong network namespace / browser).

**Do not** put sidecars on the Cloudflare ingress. Authenticate the bridge (shared secret, GM-only hooks). Never put foundryvtt.com passwords in sidecars.

Uncomment the `my-sidecar` stub in `compose.yaml` when you add `modules/<id>/`.

---

## Writing a dockerized module

Minimum `module.json` under `volumes/foundry_data/Data/modules/my-bridge/` (or bind-mount from `modules/my-bridge/foundry` in Compose):

```json
{
  "id": "my-bridge",
  "title": "My Bridge",
  "version": "0.1.0",
  "compatibility": { "minimum": "14", "verified": "14" },
  "socket": true,
  "esmodules": ["scripts/module.js"]
}
```

Call the sidecar by service name (`http://my-sidecar:8080`). Gate destructive actions with `game.user.isGM`. Enable `"socket": true` only if you use `game.socket`.

Dev: `FOUNDRY_HOT_RELOAD=true`, bind-mount the module dir, `docker exec -it <foundry> fvtt package workon "my-bridge"`.

Ship checklist: folder name = `id`; sidecar unpublished; role checks; env documented; enable the module per world.

---

## Foundry API reference

| Resource | URL |
|----------|-----|
| Public API | [foundryvtt.com/api](https://foundryvtt.com/api/) |
| Module development | [foundryvtt.com/article/module-development](https://foundryvtt.com/article/module-development/) |
| Hooks | [foundryvtt.wiki — Hooks](https://foundryvtt.wiki/en/development/api/hooks) |
| Sockets | [foundryvtt.wiki — Sockets](https://foundryvtt.wiki/en/development/api/sockets) |
| felddy image | [github.com/felddy/foundryvtt-docker](https://github.com/felddy/foundryvtt-docker) |
| Tunnel recipe | [felddy Cloudflare Tunnel](https://github.com/felddy/foundryvtt-docker/blob/develop/docs/deployment/cloudflare-tunnel/README.md) |

---

## Operations

- **Backups:** copy `volumes/foundry_data` while Foundry is stopped (or snapshot the filesystem).
- **Logs:** `docker compose logs -f foundry cloudflared`
- **Foundry app updates:** `./scripts/update.sh` (image tag `:14` tracks the latest compatible 14.x).
- **Modules:** in-app updater, or replace files under `Data/modules`.
- **Sidecars:** `docker compose build --pull` then recreate.

---

## Troubleshooting

| Symptom | Check |
|---------|--------|
| License invalid after restart | `FOUNDRY_CONTAINER_HOSTNAME` / Compose `hostname:` unchanged |
| Login freeze / JS crash over HTTPS | Cloudflare cache bypass, no JS minify |
| Invite links `http://` or wrong host | `FOUNDRY_HOSTNAME`, `FOUNDRY_PROXY_SSL`, `FOUNDRY_PROXY_PORT=443` |
| Tunnel 404 / not connecting | `config.yml` hostname vs DNS vs `.env`; `tunnel_creds.json` present |
| Premium “Not Owned” | Same account for license and purchases |
| Bridge cannot reach sidecar | Compose service name + shared `foundry` network |

---

## Legal

Foundry VTT is proprietary; you must own a license. Modules and systems have their own licenses. Wrapper scripts and docs in this repository are intended as open source; add a `LICENSE` when you choose one.

---

## Roadmap

1. Keep the tunnel stack as the supported public path.
2. Add a reference **bridge + sidecar** under `modules/`.
3. Optional LAN-only overlay (no tunnel) if you ever need it; not the default.
