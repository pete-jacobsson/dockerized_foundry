# Dockerized Foundry VTT

Bash-driven lifecycle scripts and Docker Compose layout for running [Foundry Virtual Tabletop](https://foundryvtt.com/) in containers, installing marketplace modules, and building **dockerized companion services** that talk to core Foundry through a small in-world bridge module and well-defined integration boundaries.

This repository is the **control plane** around the upstream [felddy/foundryvtt](https://github.com/felddy/foundryvtt-docker) image (or a compatible substitute). Foundry itself is not redistributed here; the container downloads and licenses it using your foundryvtt.com account.

---

## Table of contents

- [Goals](#goals)
- [Prerequisites](#prerequisites)
- [Planned repository layout](#planned-repository-layout)
- [Quick start (after scripts land)](#quick-start-after-scripts-land)
- [Lifecycle scripts](#lifecycle-scripts)
- [Configuration and secrets](#configuration-and-secrets)
- [Foundry Marketplace and premium content](#foundry-marketplace-and-premium-content)
- [Dockerized modules architecture](#dockerized-modules-architecture)
- [Writing a dockerized module](#writing-a-dockerized-module)
- [Foundry API reference (for integrators)](#foundry-api-reference-for-integrators)
- [Operations](#operations)
- [Troubleshooting](#troubleshooting)
- [Legal and licensing notes](#legal-and-licensing-notes)

---

## Goals

| Goal | How this repo addresses it |
|------|-----------------------------|
| Repeatable install | `scripts/install.sh` prepares directories, env files, Compose stack, and starts Foundry |
| Clean removal | `scripts/uninstall.sh` stops containers and optionally removes data |
| Safe updates | `scripts/update.sh` pulls new images and recreates containers without ad-hoc GUI upgrades |
| Marketplace modules | Persistent `/data` volume + correct account/license binding (see below) |
| Custom dockerized integrations | Documented **sidecar + bridge module** pattern and networking conventions |

---

## Prerequisites

- **Docker** or **Podman** with Compose support (`docker compose` or `podman-compose`).
- A [foundryvtt.com](https://foundryvtt.com) account with a **purchased Foundry license**.
- Host resources appropriate for your table size (CPU/RAM depend on systems, maps, and modules; plan headroom for AV if enabled in Foundry).

Optional but recommended:

- A **stable hostname** for the Foundry container (license binding; see [Configuration](#configuration-and-secrets)).
- Reverse proxy or tunnel (Caddy, nginx, Cloudflare Tunnel) if exposing beyond localhost.

---

## Planned repository layout

Scripts and Compose files will be added alongside this README. The intended shape:

```text
dockerized_foundry/
├── README.md                 # You are here
├── scripts/
│   ├── install.sh            # First-time setup + start
│   ├── uninstall.sh          # Stop and optionally delete data
│   └── update.sh             # Pull images, recreate containers
├── compose/
│   └── compose.yaml          # Foundry + optional sidecar services
├── config/
│   └── .env.example          # Documented variables (copy to .env)
├── secrets/                  # Optional: config.json for felddy secrets mount
│   └── .gitignore
└── docs/                     # Deeper guides as the project grows
```

**Persistent data** (not committed to git) typically lives at `./data`, bind-mounted to `/data` in the Foundry container:

| Path on host | Path in container | Contents |
|--------------|-------------------|----------|
| `./data` | `/data` | Foundry user data, worlds, modules, logs, container cache |

Inside the volume, Foundry expects user content under `Data/` (for example `Data/modules`, `Data/worlds`, `Data/systems`).

---

## Quick start (after scripts land)

```bash
# 1. Copy and edit environment template
cp config/.env.example .env
# Set credentials or release URL (see Configuration)

# 2. Install and start
./scripts/install.sh

# 3. Open setup UI
# Default publish port is 30000 unless overridden in Compose
xdg-open http://localhost:30000   # or your browser
```

Until the scripts exist, you can run Foundry manually with the upstream image; the [felddy README](https://github.com/felddy/foundryvtt-docker/blob/develop/README.md) documents image tags, env vars, and volumes. This project will wrap that in opinionated defaults.

---

## Lifecycle scripts

### `scripts/install.sh`

**Purpose:** Idempotent first-time (or re-) deployment.

Planned behavior:

1. Verify Docker/Compose and required env vars (or prompt-friendly errors).
2. Create `data/`, `secrets/` (if used), and pull `compose.yaml` services.
3. Enforce **stable container hostname** (Compose `hostname:`) for license binding.
4. Start the stack detached; print URL, admin key notes, and log follow hint.
5. Optionally register a `systemd` unit or print cron-safe upgrade commands (future).

**Non-destructive by default:** will not overwrite an existing `data/` tree without an explicit flag.

### `scripts/uninstall.sh`

**Purpose:** Tear down the runtime.

Planned flags:

| Flag | Effect |
|------|--------|
| (default) | `compose down` — containers removed, **data retained** |
| `--purge-data` | Remove `./data` (worlds, modules, license cache in volume) |
| `--purge-images` | Remove pulled Foundry images (optional disk reclaim) |

### `scripts/update.sh`

**Purpose:** Upgrade Foundry via **image tag**, not the in-app updater (disabled in most container images).

Planned behavior:

1. `docker compose pull` for pinned services.
2. `docker compose up -d` with recreate.
3. Respect `FOUNDRY_VERSION` / major tag (e.g. `:14`) policy from `.env`.
4. Print pre/post version hints and link to Foundry release notes.

> **Note:** In felddy’s image, GUI “Update Software” is intentionally disabled; container updates are the supported path.

---

## Configuration and secrets

Copy `config/.env.example` to `.env` at the repo root (exact path will match the scripts). Sensitive values must **not** be committed.

### Required: how the container obtains Foundry

One of these combinations (felddy precedence order):

1. **`FOUNDRY_RELEASE_URL`** — timed download URL from [Purchased Licenses](https://foundryvtt.com/me/licenses) (OS: Node.js, “Timed URL”). Good when you avoid passing password to Compose.
2. **`FOUNDRY_USERNAME`** + **`FOUNDRY_PASSWORD`** — account download during container start.
3. **`CONTAINER_CACHE`** — pre-seeded zip in the data volume (air-gapped or CI patterns).

Optional: **`FOUNDRY_LICENSE_KEY`** if you need a specific key from a multi-license account.

### License hostname (critical)

Foundry binds the license to the **container hostname**. Set a fixed value in Compose:

```yaml
services:
  foundry:
    hostname: my-foundry-host   # must stay stable across restarts
```

If hostname changes every restart (random container ID), license verification fails after each boot.

### Configuration persistence in containers

Felddy regenerates `options.json` / `admin.txt` from environment on each start unless **`CONTAINER_PRESERVE_CONFIG=true`**. Prefer managing settings via `.env` and Compose for reproducibility.

### Secrets file (optional)

Mount `secrets/config.json` for felddy-supported keys (`foundry_username`, `foundry_password`, `foundry_license_key`, `foundry_admin_key`, etc.). See upstream [secrets table](https://github.com/felddy/foundryvtt-docker#secrets).

### Proxy and public URL

If behind a reverse proxy, set variables such as **`FOUNDRY_PROXY_SSL`**, **`FOUNDRY_PROXY_PORT`**, **`FOUNDRY_HOSTNAME`**, and optionally **`FOUNDRY_ROUTE_PREFIX`**. Match what players see in invitation links.

---

## Foundry Marketplace and premium content

### Standard (free) repository modules

After setup:

1. Log into the **setup** application (port 30000 by default).
2. **Add-on Modules → Install Module** — browse the official repository and install.
3. Enable modules per **world** in world configuration.

Installed modules live on disk at:

```text
data/Data/modules/<module-id>/
```

They persist across container recreates as long as `./data` is retained.

### Paid / premium marketplace content

Premium packages appear as **“Not Owned”** in the module browser when the **active Foundry license account** does not own the content key.

Checklist:

| Requirement | Why |
|-------------|-----|
| Same foundryvtt.com account for **license** and **purchases** | Content keys are applied per account on the website |
| Content activated on [foundryvtt.com](https://foundryvtt.com) | Premium keys are redeemed/account-linked outside the container |
| Container uses that account’s credentials or license key | Download/install authorization matches ownership |
| Persistent `data/` volume | Reinstalling the container must not wipe `Data/modules` unintentionally |

This is usually **not** a Docker-specific bug: mismatched accounts (GM bought content, host used a different license) is the most common cause. See [Foundry: Module Management](https://foundryvtt.com/article/modules/) and [Premium Content](https://foundryvtt.com/article/premium/) on the official site.

### Manual / manifest installs

For manifests outside the built-in browser:

- **Manifest URL** in the Install Module dialog (`https://…/module.json`), or
- Extract into `data/Data/modules/<id>/` with a valid `module.json`.

Use only trusted sources; unreviewed manifests carry the same risks as on a bare-metal install.

---

## Dockerized modules architecture

Foundry’s primary extension model is **JavaScript packages** (modules/systems) loaded by the Node server and browser clients. There is **no fully public HTTP CRUD API** on core Foundry for arbitrary external automation. External containers therefore integrate through one or more of:

```text
┌─────────────────────────────────────────────────────────────────┐
│                        Docker Compose network                    │
│                                                                  │
│  ┌──────────────────┐         ┌─────────────────────────────┐ │
│  │  foundry         │         │  your-service (sidecar)      │ │
│  │  felddy/foundry  │◄─HTTP──►│  Go / Python / Node / …      │ │
│  │  :30000          │  WS     │  :8080 (example)             │ │
│  └────────┬─────────┘         └─────────────────────────────┘ │
│           │                                                      │
│           │  loads                                                │
│           ▼                                                      │
│  data/Data/modules/your-bridge/   ← thin “bridge” Foundry module │
└─────────────────────────────────────────────────────────────────┘
           ▲
           │  browsers / players
           ▼
      Web clients
```

### Integration patterns

| Pattern | When to use | Pros | Cons |
|---------|-------------|------|------|
| **A. Bridge module + sidecar** (recommended here) | Custom automation, dashboards, bots | Clear trust boundary; sidecar can scale/restart independently | Requires maintaining a small in-game module |
| **B. In-process module only** | Logic fits entirely in Hooks/browser | Simplest deployment | No separate service; harder to use non-JS stacks |
| **C. REST relay + module** (e.g. [Foundry REST API Relay](https://github.com/ThreeHats/foundryvtt-rest-api-relay)) | Rich external REST surface quickly | Mature community design | Extra moving parts; understand relay security model |
| **D. File/watch mounts** | Asset pipelines, build artifacts | Easy for static packs | Not a substitute for live API access |

**Convention for this repo:** sidecar services join the same Compose project network; the bridge module calls them by **service name** (`http://your-service:8080`), not `localhost` (which would point at the browser or wrong network namespace).

### Security principles

- Do **not** expose the sidecar to the public internet without authentication.
- Treat the bridge module as **authorization gatekeeper**: validate that requests originate from Foundry (shared secret, HMAC headers, mTLS on internal network, or single-user GM-only hooks).
- Never embed foundryvtt.com passwords in sidecars; use Foundry’s **session** and **user role** checks inside the bridge (`game.user`, `game.users`).
- Prefer **GM-only** or **socket handlers that check `game.user.isGM`** for destructive operations.

---

## Writing a dockerized module

“Dockerized module” in this project means: **a Foundry module plus one or more containerized services**, wired through Compose and documented env vars.

### 1. Foundry bridge package (in `data/Data/modules/`)

Minimum viable `module.json`:

```json
{
  "id": "my-bridge",
  "title": "My Bridge",
  "version": "0.1.0",
  "compatibility": {
    "minimum": "14",
    "verified": "14"
  },
  "socket": true,
  "esmodules": ["scripts/module.js"]
}
```

Enable `"socket": true` only if you need `module.my-bridge` socket events ([module development](https://foundryvtt.com/article/module-development/)).

Example server-aware stub (`scripts/module.js`):

```javascript
const MODULE_ID = "my-bridge";
const SIDECAR_URL = "http://my-sidecar:8080"; // Compose service name

Hooks.once("init", () => {
  console.log(`${MODULE_ID} | init`);
});

Hooks.once("ready", () => {
  if (!game.user.isGM) return;

  game.settings.register(MODULE_ID, "sidecarUrl", {
    scope: "world",
    config: true,
    type: String,
    default: SIDECAR_URL
  });
});

// Illustrative: GM-only proxy from Foundry to sidecar
window.myBridgePing = async () => {
  if (!game.user.isGM) throw new Error("Forbidden");
  const url = game.settings.get(MODULE_ID, "sidecarUrl");
  const res = await fetch(`${url}/health`);
  return res.json();
};
```

Use **Hooks** for lifecycle, **game.socket** for client broadcast, and **`CONFIG.queries`** for targeted client round-trips ([sockets wiki](https://foundryvtt.wiki/en/development/api/sockets)).

### 2. Sidecar service

Add a service to `compose/compose.yaml`:

```yaml
services:
  my-sidecar:
    build: ./modules/my-bridge/sidecar   # or image: ...
    networks: [foundry_internal]
    environment:
      - BRIDGE_SHARED_SECRET=${MY_BRIDGE_SECRET}
    # Do not publish ports publicly unless required; Foundry reaches it on the internal network.

  foundry:
    networks: [foundry_internal]
    volumes:
      - ./data:/data
      # Optional: bind-mount bridge module for dev
      # - ./modules/my-bridge/foundry:/data/Data/modules/my-bridge
```

Sidecar responsibilities:

- Expose a small HTTP or WebSocket API.
- Validate `BRIDGE_SHARED_SECRET` (or similar) on every request.
- Perform heavy work (LLM calls, image processing, databases) outside the Foundry process.

### 3. Development workflow

| Task | Approach |
|------|----------|
| Hot-edit bridge JS | Set `FOUNDRY_HOT_RELOAD=true` (dev only); mount module directory |
| Pack compendiums | `docker exec -it <foundry> fvtt package workon "my-bridge"` (felddy bundles `fvtt` CLI) |
| Test sidecar | `docker compose run --rm my-sidecar pytest` (or your stack) |
| Logs | `docker compose logs -f foundry my-sidecar` |

### 4. Checklist before shipping

- [ ] `module.json` `id` matches folder name
- [ ] Compatibility block matches your Foundry major version
- [ ] Sidecar not published on `0.0.0.0` without auth
- [ ] GM / role checks on every sensitive bridge entrypoint
- [ ] Document env vars in `config/.env.example`
- [ ] World-import note: enable module in each world that needs it

---

## Foundry API reference (for integrators)

| Resource | URL |
|----------|-----|
| Public API (supported surface) | [foundryvtt.com/api](https://foundryvtt.com/api/) |
| Module development intro | [foundryvtt.com/article/module-development](https://foundryvtt.com/article/module-development/) |
| Hooks | [foundryvtt.wiki — Hooks](https://foundryvtt.wiki/en/development/api/hooks) |
| Sockets | [foundryvtt.wiki — Sockets](https://foundryvtt.wiki/en/development/api/sockets) |
| Systems & modules file layout | [Community wiki — Hosting/Docker](https://foundryvtt.wiki/en/setup/hosting/Docker) |

Prefer **PUBLIC** API symbols documented for your target version. Avoid relying on private internals that break on minor Foundry releases.

---

## Operations

### Backups

Back up the entire `./data` directory while Foundry is stopped or via filesystem snapshots. Worlds, modules, and settings live there.

### Logs

Container logs: `docker compose logs -f foundry`. Foundry application logs also land under the data volume (see felddy docs for paths).

### Resource updates

| Component | Update mechanism |
|-----------|------------------|
| Foundry application | `./scripts/update.sh` (image tag / `FOUNDRY_VERSION`) |
| Modules | In-app module updater, or replace files under `Data/modules` |
| Sidecars | `docker compose build --pull` + recreate |

### Multi-service production

For TLS and identity at the edge, place Foundry behind a reverse proxy; set `FOUNDRY_PROXY_*` and public hostname vars consistently. Felddy publishes guides for Caddy, nginx, and Cloudflare Tunnel.

---

## Troubleshooting

| Symptom | Likely cause | What to check |
|---------|--------------|---------------|
| License invalid after restart | Unstable hostname | Compose `hostname:` fixed string |
| Premium modules “Not Owned” | Account mismatch | Same account for license + marketplace keys |
| Settings reset on restart | Env regenerates config | `CONTAINER_PRESERVE_CONFIG` or manage via `.env` |
| Bridge cannot reach sidecar | Wrong URL | Use Compose **service name**, shared network |
| Module errors after Foundry upgrade | API/compatibility drift | Update `compatibility` in `module.json`, read release notes |

---

## Legal and licensing notes

- **Foundry VTT** is proprietary software; you must own a valid license. This repository does not distribute Foundry binaries.
- **Module and system packages** have their own licenses (marketplace and third-party).
- The wrapper scripts and documentation in this repo are intended to be open source; add a `LICENSE` file when you choose one.

---

## Roadmap

1. Implement `install.sh`, `uninstall.sh`, `update.sh`, and `compose/compose.yaml`.
2. Add `config/.env.example` with documented variables and safe defaults.
3. Ship a minimal **reference dockerized module** (bridge + sidecar) as a template under `modules/`.
4. Expand `docs/` with compose recipes (reverse proxy, backups, dev mounts).

Contributions and issues should describe Foundry version, image tag, and whether marketplace content is involved.