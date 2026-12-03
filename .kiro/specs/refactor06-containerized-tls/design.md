# Design: refactor06-containerized-tls

## Overview

This refactor replaces the single hand-configured `nginx` Compose service and its host bind-mount of `/etc/letsencrypt` with the `nginx-proxy` + `acme-companion` container pair. After this change the entire TLS certificate lifecycle (issuance, storage, renewal) runs inside the Compose stack. No host Certbot installation, no host nginx service, and no host filesystem path is required for TLS to function.

The `jenkins` service gains three environment labels that instruct `nginx-proxy` to route `ydjs-hub.me` traffic to `jenkins:8080` and instruct `acme-companion` to obtain and renew a certificate for that domain. All existing Jenkins configuration (build block, secrets, SSH-back-to-host path, `jenkins_home` volume) is preserved verbatim.

---

## Architecture

### Before (refactor05 state)

```
VM host
  /etc/letsencrypt  <-- Certbot (host) writes here; certbot.timer renews via masked nginx -- BROKEN
  |
  | bind-mount :ro
  v
[nginx container]  ports 80/443
  - mounts ydjs-hub.me.conf (hand-written)
  - proxy_pass http://jenkins:8080
  - proxy_set_header X-Forwarded-Proto https
  |
  | Docker bridge
  v
[jenkins container]  no host port
```

```
Issue: certbot.timer uses authenticator=nginx against masked host nginx.
       Renewal silently fails. Cert expires 2026-11-03.
```

### After (refactor06 target)

```
VM host
  /var/run/docker.sock  <-- shared read-only into nginx-proxy and acme-companion
  |
  | socket mount
  v
[nginx-proxy container]  ports 80/443  image: nginxproxy/nginx-proxy
  - reads labels on sibling containers via docker.sock
  - auto-generates /etc/nginx/conf.d/ for each VIRTUAL_HOST
  - handles proxy headers, timeouts, X-Forwarded-Proto automatically
  - reads TLS certs from named volume: certs:/etc/nginx/certs
  |
  | volumes_from
  |
[acme-companion container]  image: nginxproxy/acme-companion
  - watches for LETSENCRYPT_HOST labels on sibling containers via docker.sock
  - obtains and renews Let's Encrypt certs into named volume: certs:/etc/nginx/certs
  - renewal loop runs inside the container; no host timer needed
  |
  | Docker bridge + labels
  v
[jenkins container]  no host port
  - VIRTUAL_HOST=ydjs-hub.me
  - VIRTUAL_PORT=8080
  - LETSENCRYPT_HOST=ydjs-hub.me
  - all existing config unchanged
```

---

## Components and Interfaces

### compose.yaml -- service changes

#### nginx-proxy service (new)

```yaml
nginx-proxy:
  image: nginxproxy/nginx-proxy
  container_name: nginx-proxy
  restart: unless-stopped
  ports:
    - "80:80"
    - "443:443"
  volumes:
    - /var/run/docker.sock:/tmp/docker.sock:ro
    - certs:/etc/nginx/certs
    - vhost:/etc/nginx/vhost.d
    - html:/usr/share/nginx/html
```

`nginx-proxy` watches the Docker daemon for containers that expose `VIRTUAL_HOST` and `VIRTUAL_PORT` labels. When it finds the `jenkins` container it generates an nginx upstream block pointing at `jenkins:8080` on the Compose bridge network. It reads TLS certificates from the `certs` volume and serves them on port 443. Port 80 serves ACME HTTP-01 challenges (the `/.well-known/acme-challenge/` path is handled internally).

The socket is mounted at `/tmp/docker.sock` (not `/var/run/docker.sock`) inside the container. This is the path the `nginx-proxy` image reads from, as defined by its `docker-gen` configuration.

No `extra_hosts` block is needed on `nginx-proxy`. It reaches Jenkins by Docker service-name DNS on the Compose bridge, identical to the hand-written `proxy_pass`.

#### acme-companion service (new)

```yaml
acme-companion:
  image: nginxproxy/acme-companion
  container_name: acme-companion
  restart: unless-stopped
  volumes_from:
    - nginx-proxy
  volumes:
    - /var/run/docker.sock:/var/run/docker.sock:ro
    - acme:/etc/acme.sh
  environment:
    DEFAULT_EMAIL: manual20151276@gmail.com
```

`acme-companion` watches for containers that expose `LETSENCRYPT_HOST`. When it detects the `jenkins` container it uses the ACME HTTP-01 challenge path served by `nginx-proxy` to obtain a certificate from Let's Encrypt and writes it into the `certs` volume. An internal renewal loop checks for near-expiry certificates and renews them without any host-side timer. `DEFAULT_EMAIL` is the contact address sent to Let's Encrypt.

`volumes_from: [nginx-proxy]` gives `acme-companion` write access to `certs`, `vhost`, and `html` without declaring them again. The `acme` volume holds `acme.sh` state across container restarts.

The socket is mounted at `/var/run/docker.sock` inside the container (the companion image reads from this path, distinct from the `/tmp/docker.sock` path used by the proxy).

#### jenkins service -- changes only

Three environment variables are added to the existing `environment` block:

```yaml
environment:
  JAVA_OPTS: "-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"
  VIRTUAL_HOST: ydjs-hub.me
  VIRTUAL_PORT: "8080"
  LETSENCRYPT_HOST: ydjs-hub.me
```

`VIRTUAL_HOST` and `LETSENCRYPT_HOST` are read by `nginx-proxy` and `acme-companion` respectively via the Docker daemon API. `VIRTUAL_PORT` tells `nginx-proxy` which container port to route to (required because `jenkins` publishes no ports, so the heuristic fallback cannot apply). `www.ydjs-hub.me` is omitted: `nginx-proxy` serves it only if a container explicitly declares it. The domain `ydjs-hub.me` is the canonical name; `www` can be added later if needed.

All other `jenkins` service fields are unchanged: `build`, `container_name`, `restart`, `env_file`, `volumes` (`jenkins_home`), and `extra_hosts` (`host.docker.internal:host-gateway`).

#### Named volumes -- additions

```yaml
volumes:
  jenkins_home: # existing, unchanged
  certs: # TLS certificates written by acme-companion, read by nginx-proxy
  vhost: # per-vhost nginx config overrides (managed by nginx-proxy)
  html: # webroot for ACME HTTP-01 challenge files
  acme: # acme.sh state (account, certs staging) used by acme-companion
```

---

### devops-oci/nginx/ydjs-hub.me.conf -- deleted

The hand-written nginx config is no longer needed. `nginx-proxy` generates equivalent configuration automatically from the `jenkins` container's labels. The generated config includes `proxy_pass`, `proxy_set_header X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`, `X-Forwarded-Ssl`, `proxy_read_timeout`, and the upstream definition. No manual proxy header configuration is required.

---

### devops-oci/scripts/rebuild-containers.sh -- comment only

A comment block is added above the `docker compose down --volumes` line:

```bash
# WARNING: --volumes wipes all named volumes including certs (the TLS certificate
# store written by acme-companion). After a full rebuild, acme-companion will
# re-issue the certificate automatically on first startup, but this takes a few
# minutes and requires port 80 to be reachable. To avoid re-issuance against
# Let's Encrypt rate limits, seed the certs volume first:
#   docker run --rm -v docker_certs:/dest -v /etc/letsencrypt:/src:ro \
#     alpine sh -c "cp -a /src/. /dest/"
# Then restart nginx-proxy to load the seeded certs:
#   docker compose -f "${COMPOSE_DIR}/compose.yaml" restart nginx-proxy
```

No logic or exit-code changes.

---

### devops-oci/README.md -- sections updated

The following sections are updated:

1. **Container Runtime Topology diagram** -- The `nginx container` subgraph is replaced with two subgraphs: `nginx-proxy container` and `acme-companion container`. The `Let's Encrypt certs :ro` volume annotation on the host-layer box is removed and replaced with `certs (named volume)` referenced from both new containers. The `jenkins` container's new routing labels are noted in the diagram edges.

2. **Container Runtime Topology prose** -- The paragraph describing `restart: unless-stopped`, `jenkins_home`, and the `nginx` container's design decisions is updated to describe the three-container stack and the DooD note is updated to reflect that `nginx-proxy` and `acme-companion` do use the Docker socket (for label discovery and cert management), while `jenkins` still does not.

3. **`nginx` container subsection** -- Renamed to `nginx-proxy and acme-companion containers`. The `ydjs-hub.me.conf` component is removed. The subsection describes how `nginx-proxy` auto-generates configuration from labels and how `acme-companion` manages the certificate lifecycle.

4. **`compose.yaml` design decisions note** -- Updated to document: the two new services, `volumes_from` sharing pattern, the socket mount paths (`/tmp/docker.sock` vs `/var/run/docker.sock`), the new named volumes, and the removal of the hand-written conf mount.

5. **Firewall and TLS setup runbook** -- The bare Certbot commands are replaced:
   - Pre-migration: disable host certbot timer/service.
   - Optionally seed the `certs` volume from the existing `/etc/letsencrypt` to avoid rate-limit re-issuance.
   - First startup: bring up the stack; `acme-companion` issues the cert automatically.
   - Post-rebuild re-issuance: the seeding command and `nginx-proxy` reload procedure.
   - The `docker exec nginx nginx -t` validation command is updated to `docker exec nginx-proxy nginx -t`.

6. **Accessing Jenkins UI, Option A** -- Updated to state that the cert is auto-managed by `acme-companion` rather than by a host Certbot timer.

---

### devops-oci/TODO.md -- status update

A note is prepended to the TODO file recording that Approach 2 (nginx-proxy + acme-companion) was chosen and implemented in refactor06-containerized-tls.

---

## Key Design Decisions

### Why nginx-proxy + acme-companion over certbot webroot (Approach 1 from TODO.md)

The TODO.md listed both approaches. Approach 2 was chosen because:

- Zero hand-written nginx config. The routing information lives in the `jenkins` container labels, keeping the proxy configuration co-located with the service being proxied.
- No initial cert issuance step requiring nginx to restart without TLS. `acme-companion` handles the bootstrap sequence internally.
- Renewal is fully automatic with no cron expression to maintain and no container restart needed after renewal (nginx-proxy reloads when it detects new cert files).
- Lower ongoing maintenance: adding a future service only requires adding labels to that service's definition.

The trade-off is a less transparent nginx configuration (not stored in the repo) and an expanded Docker socket trust boundary: `nginx-proxy` and `acme-companion` both mount the socket, whereas `jenkins` deliberately does not. This is documented in the DooD vs SSH-back-to-host section of the README because it represents a partial DooD pattern for the proxy layer.

### Socket mount path asymmetry

`nginx-proxy` reads from `/tmp/docker.sock` and `acme-companion` reads from `/var/run/docker.sock`. This asymmetry is intentional and is defined by the upstream image configurations, not a local decision. Using the wrong path for either image results in containers not being discovered.

### www.ydjs-hub.me coverage

The hand-written `ydjs-hub.me.conf` declared both `ydjs-hub.me` and `www.ydjs-hub.me` as server names. `nginx-proxy` only generates a vhost block for domains that appear in a container's `VIRTUAL_HOST` label. `www.ydjs-hub.me` is not added in this refactor because the ACME cert is single-domain and the Let's Encrypt rate limits apply per domain. If `www` coverage is required, `VIRTUAL_HOST=ydjs-hub.me,www.ydjs-hub.me` and `LETSENCRYPT_HOST=ydjs-hub.me,www.ydjs-hub.me` can be added to the `jenkins` service environment in a follow-up.

### rebuild-containers.sh cert-volume warning

The warning is a comment, not an interactive pause. This matches the existing script style (refactor05 established a fully automated, non-interactive rebuild flow) and keeps the script safe to run in an unattended context (cron, remote SSH session). The operator is informed at the point in the script where the data is destroyed, which is the most useful placement.

---

## Correctness Properties

| ID | Property | Testable |
| --- | --- | --- |
| CP-1 | `nginx-proxy` and `acme-companion` do not publish ports 25565 or 19132 | yes -- example (inspect compose.yaml ports) |
| CP-2 | `jenkins` service retains `extra_hosts: host.docker.internal:host-gateway` | yes -- example (inspect compose.yaml) |
| CP-3 | `jenkins_home` named volume is present in the top-level volumes block | yes -- example (inspect compose.yaml) |
| CP-4 | `acme-companion` uses `volumes_from: [nginx-proxy]` for the certs volume | yes -- example (inspect compose.yaml) |
| CP-5 | `ydjs-hub.me.conf` is absent after the change | yes -- example (file deleted) |
| CP-6 | `rebuild-containers.sh` contains a comment warning about certs volume wipe | yes -- example (grep for WARNING in script) |
