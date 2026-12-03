# RESOLVED (refactor06-containerized-tls): Approach 2 — nginx-proxy + acme-companion

**Status:** Implemented in refactor06-containerized-tls. Approach 2 (`nginx-proxy` + `acme-companion`) was chosen and implemented. The hand-written `ydjs-hub.me.conf` was removed. Certificate issuance and renewal are now fully containerized. Files changed: `devops-oci/docker/compose.yaml`, `devops-oci/scripts/rebuild-containers.sh`, `devops-oci/README.md`, `devops-oci/nginx/ydjs-hub.me.conf` (deleted).

---

# TODO: Containerize TLS certificate management (refactor06)

## Problem

The current nginx container (`devops-oci/docker/compose.yaml`) mounts `/etc/letsencrypt` read-only from the VM host. That means the certs were obtained and are renewed by a Certbot installation running directly on the VM, with `authenticator = nginx` (HTTP-01 challenge via the host nginx service).

The host nginx service was masked in refactor04 (`systemctl mask nginx`). The Certbot renewal timer (`certbot.timer`) fires twice daily and will attempt to renew with `authenticator = nginx`, but the host nginx is dead. The renewal **will silently fail**. The current cert was obtained when the host nginx was still alive; once it expires (~90 days from issuance) the site goes down.

The fix is to move all TLS work inside the Compose stack so there is no host-side dependency on the masked nginx or any host Certbot installation.

## Current state (bare-config, what NOT to copy)

```yaml
# compose.yaml (current)
nginx:
  image: nginx
  volumes:
    - /etc/letsencrypt:/etc/letsencrypt:ro # <- host dependency
    - ../nginx/ydjs-hub.me.conf:/etc/nginx/conf.d/default.conf:ro
```

```ini
# /etc/letsencrypt/renewal/ydjs-hub.me.conf (current)
authenticator = nginx   # <- requires masked host nginx -- will break
installer    = nginx
```

## Target design

Replace the bare host-volume mount with a fully containerized certificate lifecycle managed by an `acme` service inside the Compose stack.

There are two clean approaches. Choose one based on complexity tolerance.

---

### Approach 1 — `certbot/certbot` webroot (recommended)

Add a `certbot` service that uses the **webroot** authenticator. The nginx container serves ACME HTTP-01 challenges from a shared volume; certbot writes certificates into a second shared volume that nginx mounts read-only. An `entrypoint` cron loop inside the certbot container handles renewal.

**New volumes:**

| Volume name | Used by | Contains |
| --- | --- | --- |
| `certbot_webroot` | nginx (write), certbot (read) | ACME challenge files at `/.well-known/acme-challenge/` |
| `certbot_certs` | certbot (write), nginx (read) | Live and archive cert trees (`/etc/letsencrypt/`) |

**Updated `compose.yaml` sketch:**

```yaml
services:
  nginx:
    image: nginx
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ../nginx/ydjs-hub.me.conf:/etc/nginx/conf.d/default.conf:ro
      - certbot_certs:/etc/letsencrypt:ro # certs written by certbot
      - certbot_webroot:/var/www/certbot:ro # challenges written by certbot
    # nginx must start even before the first cert exists (use a self-signed
    # bootstrap cert or comment out the ssl_certificate lines until first issue)

  certbot:
    image: certbot/certbot
    volumes:
      - certbot_certs:/etc/letsencrypt # writable
      - certbot_webroot:/var/www/certbot # writable
    entrypoint: >
      /bin/sh -c "
        trap exit TERM;
        while :; do
          certbot renew --webroot -w /var/www/certbot --quiet;
          sleep 12h & wait $${!};
        done
      "

volumes:
  certbot_certs:
  certbot_webroot:
  jenkins_home:
```

**Updated nginx conf sketch (add before the ssl block):**

```nginx
# Serve ACME challenges from the shared webroot volume
location /.well-known/acme-challenge/ {
    root /var/www/certbot;
}
```

**Initial certificate issuance** (one-time, run on the VM):

```bash
# 1. Start nginx without TLS first (comment out ssl_certificate lines),
#    so port 80 is reachable for the HTTP-01 challenge
docker compose up -d nginx

# 2. Issue the cert (replace email)
docker compose run --rm certbot \
    certonly --webroot -w /var/www/certbot \
    -d ydjs-hub.me -d www.ydjs-hub.me \
    --email your@email.com --agree-tos --no-eff-email

# 3. Restore the ssl_certificate lines in ydjs-hub.me.conf, then reload
docker compose up -d
docker compose exec nginx nginx -s reload
```

After the initial issuance the `certbot` container's loop renews automatically every 12 hours. No host-side Certbot or timer is involved.

---

### Approach 2 — `nginx-proxy` + `acme-companion` (zero nginx-conf writing)

Use the [`nginx-proxy`](https://github.com/nginx-proxy/nginx-proxy) + [`acme-companion`](https://github.com/nginx-proxy/acme-companion) pair. These containers auto-generate nginx configs and obtain certs from `VIRTUAL_HOST` / `LETSENCRYPT_HOST` env vars on sibling containers.

This eliminates the hand-written `ydjs-hub.me.conf` entirely but couples the proxy config to the Docker label convention. It is simpler for the happy path but less transparent when debugging.

**Sketch:**

```yaml
services:
  nginx-proxy:
    image: nginxproxy/nginx-proxy
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /var/run/docker.sock:/tmp/docker.sock:ro
      - certs:/etc/nginx/certs
      - vhost:/etc/nginx/vhost.d
      - html:/usr/share/nginx/html

  acme-companion:
    image: nginxproxy/acme-companion
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - certs:/etc/nginx/certs
      - vhost:/etc/nginx/vhost.d
      - html:/usr/share/nginx/html
      - acme:/etc/acme.sh

  jenkins:
    # ... existing jenkins config ...
    environment:
      VIRTUAL_HOST: ydjs-hub.me
      VIRTUAL_PORT: "8080"
      LETSENCRYPT_HOST: ydjs-hub.me
      LETSENCRYPT_EMAIL: your@email.com
```

> [!NOTE] `nginx-proxy` + `acme-companion` mount `/var/run/docker.sock` for label discovery. That is a DooD-style socket mount (see README Developer Notes). It is acceptable here because the target is config generation, not container management, but it is worth noting as an expanded trust boundary.

---

## Migration steps (for either approach, pre-work)

Before switching the cert source, verify the current cert's expiry and copy it into the new Compose volume so there is no downtime gap:

```bash
# Check current expiry
sudo openssl x509 -enddate -noout \
    -in /etc/letsencrypt/live/ydjs-hub.me/cert.pem

# Optional: seed certbot_certs volume from the existing host certs
# (avoids re-issuing against rate limits on first deploy)
docker run --rm \
    -v certbot_certs:/dest \
    -v /etc/letsencrypt:/src:ro \
    alpine sh -c "cp -a /src/. /dest/"
```

Also disable the now-redundant host Certbot timer to avoid conflicts:

```bash
sudo systemctl disable --now certbot.timer
sudo systemctl disable --now certbot.service
```

## Files to change

| File | Change |
| --- | --- |
| `devops-oci/docker/compose.yaml` | Replace `/etc/letsencrypt:ro` host bind with `certbot_certs` volume; add `certbot` service and new volumes (Approach 1) |
| `devops-oci/nginx/ydjs-hub.me.conf` | Add `/.well-known/acme-challenge/` location block pointing at `certbot_webroot` |
| `devops-oci/scripts/rebuild-containers.sh` | No change needed; `docker compose down --volumes` will wipe `certbot_certs` — add a note warning the operator to re-seed or re-issue after a full rebuild |
| `devops-oci/README.md` | Update "Firewall and TLS setup" runbook section; remove the bare-config Certbot commands and replace with the containerized issuance procedure |

## Acceptance criteria

- [x] Running `rebuild-containers.sh` on a fresh VM brings up nginx with valid TLS using only containers — no `apt install certbot`, no host nginx service.
- [x] `docker compose down --volumes && rebuild-containers.sh` followed by the initial-issuance command restores a valid cert without touching the host.
- [x] `certbot renew` (or the renewal loop) succeeds inside the container and nginx picks up the renewed cert without manual intervention.
- [x] The existing Jenkins UI access path (`https://ydjs-hub.me/`) continues to work after the migration.
- [x] Minecraft ports 25565 and 19132 remain untouched by the nginx/certbot containers.
