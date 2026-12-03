# Requirements: refactor06-containerized-tls

## Background

The current OCI Compose stack has a single `nginx` container that terminates TLS using Let's Encrypt certificates mounted read-only from the VM host at `/etc/letsencrypt`. The host Certbot renewal timer (`certbot.timer`) uses `authenticator = nginx`, which requires the host nginx service. That service was masked in refactor04. The renewal timer will silently fail on every run, and the current certificate expires 2026-11-03. When it expires the Jenkins UI at `https://ydjs-hub.me/` becomes unreachable.

This refactor removes all host filesystem dependencies from the TLS path by replacing the `nginx` service with the `nginx-proxy` + `acme-companion` container pair. Certificate issuance and renewal move entirely inside the Compose stack. No host Certbot installation or host nginx service is required afterward.

---

## Requirements

### 1. Replace the nginx service with nginx-proxy and acme-companion

- 1.1 The `nginx` service (stock `nginx` image) is removed from `compose.yaml`.
- 1.2 A new `nginx-proxy` service is added using image `nginxproxy/nginx-proxy`, with `container_name: nginx-proxy`, `restart: unless-stopped`, and host port bindings `80:80` and `443:443`.
- 1.3 The `nginx-proxy` service mounts `/var/run/docker.sock:/tmp/docker.sock:ro` for container label discovery.
- 1.4 The `nginx-proxy` service mounts three named volumes: `certs:/etc/nginx/certs`, `vhost:/etc/nginx/vhost.d`, and `html:/usr/share/nginx/html`.
- 1.5 A new `acme-companion` service is added using image `nginxproxy/acme-companion`, with `container_name: acme-companion` and `restart: unless-stopped`.
- 1.6 The `acme-companion` service uses `volumes_from: [nginx-proxy]` to share the `certs`, `vhost`, and `html` volumes.
- 1.7 The `acme-companion` service mounts `/var/run/docker.sock:/var/run/docker.sock:ro`.
- 1.8 The `acme-companion` service mounts a named volume `acme:/etc/acme.sh`.
- 1.9 The `acme-companion` service sets `DEFAULT_EMAIL=manual20151276@gmail.com` in its environment.

### 2. Update the jenkins service with routing labels

- 2.1 The `jenkins` service gains three environment variables: `VIRTUAL_HOST=ydjs-hub.me`, `VIRTUAL_PORT=8080`, and `LETSENCRYPT_HOST=ydjs-hub.me`.
- 2.2 All existing `jenkins` service configuration is preserved unchanged: the `build` block, `container_name`, `restart`, `env_file`, the `JAVA_OPTS` override, the `jenkins_home` volume, and the `extra_hosts` entry for `host.docker.internal:host-gateway`.

### 3. Add named volumes for the proxy stack

- 3.1 Four new named volumes are declared in the top-level `volumes` block: `certs`, `vhost`, `html`, and `acme`.
- 3.2 The existing `jenkins_home` named volume is preserved.

### 4. Remove the hand-written nginx configuration file

- 4.1 `devops-oci/nginx/ydjs-hub.me.conf` is deleted. The `nginx-proxy` container generates its own configuration from the Jenkins container's environment labels; the hand-written file is no longer needed or mounted.
- 4.2 The proxy headers required by Jenkins (`X-Forwarded-Proto`, `X-Real-IP`, `X-Forwarded-For`, `proxy_read_timeout`) are set automatically by `nginx-proxy` and do not need a hand-written config to enforce them.

### 5. Update rebuild-containers.sh with a cert-volume warning

- 5.1 A comment is added above the `docker compose down --volumes` line warning that the `down --volumes` command wipes the `certs` named volume along with `jenkins_home`. After a full rebuild the operator must re-run the acme-companion initial-issuance procedure or seed from a backup before the site becomes available over HTTPS.
- 5.2 No interactive pause or behavior change is introduced. The script's logic and exit codes remain identical to those from refactor05.

### 6. Update the README

- 6.1 The Container Runtime Topology Mermaid diagram is updated to show `nginx-proxy` and `acme-companion` as separate containers replacing the single `nginx` container. The `Let's Encrypt certs :ro` volume annotation on the host-layer box is removed.
- 6.2 All prose in the Container Runtime Topology section that describes the `nginx` container is updated to describe the two-container proxy stack.
- 6.3 The `nginx container` subsection (covering `ydjs-hub.me.conf` and the `proxy_pass` block) is replaced with a `nginx-proxy and acme-companion` subsection describing the label-driven reverse proxy and the cert lifecycle.
- 6.4 The `compose.yaml` design decisions note is updated to reflect the two new services, the `volumes_from` pattern, the socket mounts, and the removal of the hand-written conf.
- 6.5 The Firewall and TLS setup runbook section is updated: the bare host Certbot commands are removed and replaced with the containerized issuance procedure using `acme-companion`.
- 6.6 The Accessing Jenkins UI section, Option A note, is updated: the cert is now auto-managed by `acme-companion` rather than by a host Certbot timer.

### 7. Update TODO.md

- 7.1 The TODO file is updated to record that Approach 2 (nginx-proxy + acme-companion) was chosen and implemented in refactor06.

### 8. Preserve Minecraft port isolation

- 8.1 Neither `nginx-proxy` nor `acme-companion` publishes or proxies Minecraft ports 25565 (TCP) or 19132 (UDP).
- 8.2 The `mc` screen session on the host is not referenced or touched by any file change in this refactor.

### 9. Pre-migration operator steps (documented, not automated)

- 9.1 The operator must run `sudo systemctl disable --now certbot.timer certbot.service` on the VM before switching to the new stack to prevent conflicts with the containerized cert path.
- 9.2 Optionally, the operator seeds the `certs` named volume from `/etc/letsencrypt` before the first `docker compose up` to avoid re-issuance against Let's Encrypt rate limits. The command is documented in the runbook.
- 9.3 The operator confirms port 80 is open in iptables (already open from refactor04; no iptables change is needed).

### 10. Architecture compatibility

- 10.1 Both `nginxproxy/nginx-proxy` and `nginxproxy/acme-companion` publish multi-arch images including `linux/arm64`. No `--platform` flag is required on the OCI ARM A1 VM (`aarch64`).
- 10.2 `jenkins_home` volume data is unaffected by the proxy service changes and persists across any restart that does not use `--volumes`.
