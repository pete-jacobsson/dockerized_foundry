# Dockerized Foundry VTT

Control plane for running [Foundry Virtual Tabletop](https://foundryvtt.com/) in Docker using the [felddy/foundryvtt](https://github.com/felddy/foundryvtt-docker) image, exposing it on the internet through a **Cloudflare Tunnel**, and later attaching **sidecar services** via an in-world bridge module.

Foundry is not redistributed here. The container downloads and licenses it with your foundryvtt.com account.

**Default deployment:** Cloudflare Tunnel. No port forwarding, no public `:30000`, TLS at Cloudflare’s edge. That is the least-resistance way to play over the internet (including CGNAT / home networks).

---

## Table of contents

- [Prerequisites](#prerequisites)
- [Repository layout](#repository-layout)
- [Quick start (internet play)](#quick-start-internet-play)
- [Existing Cloudflare tunnel (dashboard)](#existing-cloudflare-tunnel-dashboard)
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

Foundry binds **`127.0.0.1:30000` only** (not the public internet). Something on the same machine—usually `cloudflared`—must proxy to that address.

Set `TUNNEL_MODE=bundled` in `.env` and use `./scripts/install.sh` with the steps above if compose should run its own `cloudflared` (`docker compose --profile bundled-tunnel up`).

---

## Existing Cloudflare tunnel (dashboard)

Use this when you **already** have a connector for another hostname (e.g. `app.petespendstomuchtimeonttrpgs.space`). One tunnel can serve **many** public hostnames; you do **not** need a second tunnel or the `bundled-tunnel` compose profile.

```text
Players --HTTPS--> Cloudflare edge <==existing tunnel==> cloudflared (already running)
                                                          --> origin URL (see below)
```

**Service URL in the dashboard depends on where `cloudflared` runs:**

| `cloudflared` runs on… | Dashboard service URL | Why |
|------------------------|-------------------------|-----|
| **The host** (systemd / bare process) | `http://127.0.0.1:30000` | Same loopback as `curl` on the host |
| **Another Docker stack** (e.g. `wfrp_cloudflared`) | `http://foundry:30000` | `127.0.0.1` inside that container is **not** the host; join Foundry to that stack’s network (`CLOUDFLARE_TUNNEL_DOCKER_NETWORK` in `.env`) |

Symptom of the wrong URL: **local `curl http://127.0.0.1:30000` works, public HTTPS returns 502**.

### 1. `.env` on this machine

```bash
TUNNEL_MODE=external
FOUNDRY_HOSTNAME=foundry.petespendstomuchtimeonttrpgs.space
```

(`FOUNDRY_HOSTNAME` must match the public hostname you add in Cloudflare so invitation links use HTTPS.)

### 2. Cloudflare Zero Trust dashboard

1. Open [Cloudflare Zero Trust](https://one.dash.cloudflare.com) → **Networks** → **Connectors** → **Cloudflare Tunnels** (wording may be **Tunnels** under Networks).
2. Open the **same tunnel** that serves `app.…` (status should be **Healthy**; that means `cloudflared` is already running somewhere on your infrastructure).
3. **Public hostnames** (or **Published applications** / **Add a public hostname**) → **Add a public hostname**:
   - **Subdomain:** `foundry`
   - **Domain:** `petespendstomuchtimeonttrpgs.space`
   - **Service type:** HTTP
   - **URL (Service):** `http://foundry:30000` if your connector is the **`wfrp_cloudflared`** container (or any Docker `cloudflared`); `http://127.0.0.1:30000` only if `cloudflared` runs on the host. Must include `http://`.

   The connector must run on the **same host** where Docker exposes Foundry on loopback. If `cloudflared` runs on a different machine, use that host’s reachable address instead (unusual for home setups).

4. Save. Cloudflare usually creates the **DNS** `CNAME` for `foundry.…` automatically. If not, in **DNS** add a CNAME `foundry` → `<tunnel-id>.cfargotunnel.com` (proxied).

No second `cloudflared` install is required if the existing connector is healthy; the new route is pushed to it within a short time.

### 3. Edge settings (same as `app` if shared rules)

For `foundry.petespendstomuchtimeonttrpgs.space`: **cache bypass** and **no JavaScript minify**.

### 4. Start Foundry here

```bash
./scripts/install.sh
```

Verify locally: `curl -sI http://127.0.0.1:30000 | head`  
Then open `https://foundry.petespendstomuchtimeonttrpgs.space`.

### New tunnel from the dashboard only?

You can **Create a tunnel** in the dashboard and run the printed `cloudflared tunnel run --token …` command—but that adds **another** connector process. Prefer **adding a hostname** to the tunnel you already use for `app.…` unless you want isolation or a different host.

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
