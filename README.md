# ork-truenas

Container image of [Ork](https://github.com/orkbox/ork) and its TrueNAS app catalog entry.
**Upstream Ork is not modified:** the image installs a pinned release (`ORK_VERSION`) as it is.

Status: work in progress. Goal: the TrueNAS Apps catalog (community train).

## How it runs

| | |
|---|---|
| user | uid/gid 568 (TrueNAS `apps`), Ork's single-user mode |
| init | `tini` → `ork-entrypoint` runs `server.py`, `kb.py serve` and nginx; if one stops, the container exits and restarts |
| systemd | none: `systemd-run` and `systemctl` in `/usr/local/bin` are small stand-ins (scope → run in the foreground; transient service → run detached; `is-active`/`stop` for those; everything else: no output) |
| web | nginx on `8080` → Ork on `127.0.0.1:8888`, with the proxy headers Ork expects (as upstream's install.sh) |
| data | everything in `/data`: `ork.db`, `uploads/` (projects), `knowledgebase/`, `logs/`, `home/` (harness installs and logins), `secrets/vault.key` |
| code | `/opt/ork`, read-only, not a git clone: no self-update; `ORK_UPDATE_REMOTE` lets Ork check upstream release tags and say \"pull the new image\" |

## Settings (environment)

| Variable | Default | |
|---|---|---|
| `ORK_ADMIN_USER` | `admin` | first user, created on the first start |
| `ORK_ADMIN_PASSWORD` | generated, printed once in the log | ≥ 10 characters; used only when the user does not exist |
| `ORK_TLS` | `off` | `off`: plain HTTP (nginx clears the `Secure` flag of the session cookie, else browsers drop it on `http://nas-ip`); `on`: HTTPS |
| `ORK_TLS_CERT`, `ORK_TLS_KEY` | `/data/tls/*.pem` | with `ORK_TLS=on`; a self-signed pair is generated when missing |
| `ORK_HTTP_PORT` | `8080` | nginx port inside the container |
| `TZ` | `Etc/UTC` | |

**Back up `/data/secrets/vault.key`**: without it the saved keys cannot be read.

## Not available in the container build

- Project apps (`appctl.py install`, services that stay up): they are systemd units.
- "Run as root" projects, and the separate harness / seat users (the container is the boundary).
- Per-chat and per-install memory limits (systemd properties are ignored): limit the whole app in TrueNAS instead.
- Self-update from the UI.
- To verify: remote hosts (ssh-agent and mutagen use `systemd-run`), backups to NFS.

## Build and test

CI (`.github/workflows/image.yml`) builds, runs `tests/smoke.sh`, and pushes
`ghcr.io/orkbox/ork` for amd64 and arm64: `edge` from `main`, `X.Y.Z` / `X.Y` from tags `vX.Y.Z`.

Locally: `docker build --build-arg ORK_REF=$(cat ORK_VERSION) -t ork:test . && tests/smoke.sh ork:test`

## License

Ork is AGPL-3.0 (upstream). The packaging files here follow the same license.
