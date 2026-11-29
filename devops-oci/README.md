# OCI Automated Deploy: mc-lovers on the ARM A1 VM

The artifacts in this folder automate the deployment and operation of the mc-lovers Minecraft server on an Oracle Cloud Infrastructure (**OCI**) ARM A1 VM (Ubuntu 24.04.3 LTS, aarch64, 2 vCPU, 11 GiB RAM, timezone `Etc/UTC`). A custom Jenkins container drives scheduled daily deploys and on-demand reboots by SSHing back to the VM host; a companion nginx container terminates HTTPS traffic for `ydjs-hub.me` and reverse-proxies the Jenkins UI. The Minecraft server itself is never containerized — it runs as a host-level `screen` session named `mc` and is never interrupted by container lifecycle events.

## Architecture

### Topology

The steady-state layout on the VM is exactly three long-running processes:

- **`mc` screen session** — the Minecraft server, launched as

  `screen -dmS mc ./mc-lovers/bin/mc-lovers` from `/home/ubuntu`. Serves Java Edition on TCP 25565 and Bedrock Edition via Geyser on UDP 19132. Heap is fixed at `-Xms1024M -Xmx1024M` by the launcher.

- **`jenkins` container** — custom image built from `docker/Dockerfile`,

  extends `jenkins/jenkins:lts-jdk21`. Pre-installs all plugins at build time, skips the setup wizard, and loads its full configuration (admin user, pipeline jobs, Jenkins URL) from a **JCasC** (**J**enkins **C**onfiguration **a**s **C**ode) YAML at startup. No host port is published; the UI is reached only through the nginx proxy.

- **`nginx` container** — stock `nginx` image, publishes host ports 80 and

  443, terminates TLS using the host's Let's Encrypt certificates (mounted read-only), and reverse-proxies all traffic to the `jenkins` container via Docker service-name DNS (`http://jenkins:8080`).

Both containers use `restart: unless-stopped` and share the Compose default bridge network. Neither publishes or proxies Minecraft ports 25565 or 19132.

### Host-binding mechanism

The deploy target is a host `screen` session owned by `ubuntu`, not a Docker container. The correct pattern is therefore **SSH-back-to-host**: the Jenkins container SSHes to `ubuntu@host.docker.internal` (which resolves to the VM's docker0 gateway via `extra_hosts: host.docker.internal:host-gateway` in `compose.yaml`) and runs `~/deploy/mc-deploy.sh` on the host directly.

The alternative — **DooD** (**D**ocker-**o**utside-**o**f-**D**ocker, mounting `/var/run/docker.sock` into Jenkins) — applies when Jenkins manages sibling containers. It is used in `devops-aws/` where the deploy target is an application container. It does not apply here because there are no sibling containers to manage; mounting the socket would add host Docker access with no benefit. See the Developer Notes section for a full side-by-side comparison.

`host.docker.internal` is resolved via `/etc/hosts` (injected by Docker's `extra_hosts` mechanism), not DNS. `nslookup host.docker.internal` inside a container returns NXDOMAIN — that is expected and does not affect SSH, which reads `/etc/hosts` first. The docker0 bridge gateway on this VM is `172.17.0.1`; if `host-gateway` mapping is ever unavailable, use `ubuntu@172.17.0.1` directly as a fallback.

Verified on the live VM (non-disruptive, no `mc` session touched): `nc -z host.docker.internal 22` from inside a throwaway `busybox` container succeeds; sshd returns `SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.16`.

### Network and ports

| Port | Protocol | Direction | Owner | Purpose |
| --- | --- | --- | --- | --- |
| 22 | TCP | inbound | host sshd | SSH access and SSH-back-to-host from Jenkins |
| 80 | TCP | inbound | nginx container | HTTP, redirects to 443 |
| 443 | TCP | inbound | nginx container | HTTPS; Jenkins UI via reverse proxy |
| 25565 | TCP | inbound | host Java process | Minecraft Java Edition |
| 19132 | UDP | inbound | host Java process | Minecraft Bedrock Edition (Geyser) |
| 8080 | TCP | internal | jenkins container | Jenkins HTTP; not bound to host |

## Folder layout

### `scripts/` — Host-side automation

#### `mc-deploy.sh`

The single source of truth for deploying and restarting the Minecraft server. It runs on the VM host as `ubuntu`, invoked over SSH by the Jenkins pipeline jobs. All deploy logic lives here so the Jenkins jobs stay thin and the script is independently testable on the host.

**`--deploy` algorithm:**

1. Resolve the latest release tag by following the `releases/latest` page

   redirect and parsing the resulting `.../releases/tag/<tag>` URL. (The asset URL no longer carries the tag in its path after a GitHub CDN change; the page redirect is the stable source.)

2. Compare the resolved tag against `~/.mc-lovers-deployed-tag`. If they

   match, log "no change" and exit 0 without touching the server.

3. Download the release archive to `~/mc-lovers-ubuntu-arm64.tar.gz.tmp`.
4. Validate: `tar -tzf` must succeed and the listing must contain

   `mc-lovers/bin/mc-lovers`. Abort on any validation failure before the live bundle is touched.

5. Extract to `~/mc-lovers.new`.
6. Gracefully stop `mc`: send `stop` via `screen -X stuff`, wait up to

   60 seconds for the java child to exit, then kill by PID if needed.

7. Preserve the current bundle for rollback: `mv ~/mc-lovers ~/mc-lovers.prev`.
8. Swap: `mv ~/mc-lovers.new/mc-lovers ~/mc-lovers`.
9. Relaunch: `screen -dmS mc ./mc-lovers/bin/mc-lovers` from `/home/ubuntu`.
10. Poll TCP 25565 and UDP 19132 for up to 120 seconds (5-second intervals).
11. On success: advance `~/.mc-lovers-deployed-tag`, remove `mc-lovers.prev`,

    promote the validated archive.

12. On failure: rollback — stop the new server, restore `mc-lovers.prev` to

    `mc-lovers`, relaunch, verify readiness, then exit non-zero. A server is always left running in `mc` after a failed deploy.

**`--reboot` algorithm:**

1. Graceful stop (same logic as above).
2. Relaunch from the current `~/mc-lovers` bundle.
3. Poll TCP 25565 and UDP 19132 for up to 120 seconds.
4. Exit 0 on success, non-zero if the server does not return in time.

   Session name `mc`, heap flags, and `TAG_MARKER` are unchanged.

**Key constants** (defined at the top of the script):

| Variable        | Value                       | Purpose               |
| --------------- | --------------------------- | --------------------- |
| `SESSION`       | `mc`                        | screen session name   |
| `BUNDLE`        | `~/mc-lovers`               | live bundle directory |
| `PREV`          | `~/mc-lovers.prev`          | rollback copy         |
| `NEW`           | `~/mc-lovers.new`           | extract staging       |
| `TAG_MARKER`    | `~/.mc-lovers-deployed-tag` | deployed version tag  |
| `READY_TIMEOUT` | 120s                        | readiness poll window |
| `STOP_TIMEOUT`  | 60s                         | graceful stop window  |

#### `provision.sh`

Base provisioning helper for a fresh OCI ARM A1 VM. Run once (or re-run safely — every step is guarded). Never touches the running `mc` session.

Steps performed:

1. **Docker Engine + Compose plugin** — installs from Docker's official apt

   repository with the architecture pinned to `arm64` and the codename read from `/etc/os-release`. Skipped if `docker` and `docker compose version` already succeed.

2. **`docker` group** — adds `ubuntu` to the `docker` group via

   `usermod -aG docker ubuntu`. Group membership takes effect on the _next_ login; re-login or run `newgrp docker` before using Docker without `sudo`.

3. **Swap file** — creates `/swapfile` (4G) via `fallocate` (falls back to

   `dd`), sets permissions to 600, formats with `mkswap`, activates with `swapon`, appends to `/etc/fstab` for reboot persistence, and writes `vm.swappiness=10` to `/etc/sysctl.d/99-mc-lovers-swappiness.conf`. Each sub-step is guarded against duplication.

4. **`~/deploy/` directory** — creates the directory where `mc-deploy.sh`

   is installed on the host.

Usage:

```bash
./provision.sh       # run all steps
./provision.sh --help
```

#### `rebuild-containers.sh`

Tears down the Jenkins + nginx Compose stack, rebuilds the custom Jenkins image from scratch, and brings the stack back up. Run this after any change to `Dockerfile`, `plugins.txt`, `jenkins.yaml`, or `init.groovy.d/` scripts.

Behavior:

1. Resolves `COMPOSE_DIR` relative to the script's own location via

   `dirname "$0"` — works regardless of the caller's working directory.

2. Checks that `docker/.env` exists; exits non-zero with a clear error if

   absent (prevents starting Jenkins with no password or deploy credential).

3. Runs `docker compose down --volumes` — removes containers and wipes the

   `jenkins_home` volume for a fully clean rebuild.

4. Runs `docker compose build --no-cache` — fetches the latest base image

   and plugin versions.

5. Runs `docker compose up -d`.
6. Tails the Jenkins container log for 30 seconds

   (`timeout 30 docker logs -f jenkins 2>&1 || true`) to confirm startup.

Never references `screen`, port 25565, or port 19132. Safe to run while the `mc` session is active.

```bash
# on the VM, from any directory:
~/devops-oci/scripts/rebuild-containers.sh
```

### `docker/` — Container image and orchestration

#### `Dockerfile`

Builds the custom Jenkins image used by the `jenkins` Compose service.

```text
FROM jenkins/jenkins:lts-jdk21
# No --platform flag: native arm64 image via Docker manifest selection on the VM.

USER root
COPY jenkins/plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt

COPY docker/jenkins.yaml /var/jenkins_home/casc_configs/jenkins.yaml
COPY docker/init.groovy.d/ /var/jenkins_home/init.groovy.d/

USER jenkins
ENV CASC_JENKINS_CONFIG=/var/jenkins_home/casc_configs/jenkins.yaml
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"
```

The build context in `compose.yaml` is set to `devops-oci/` (one level up) so the `COPY` instructions can reach both `docker/` and `jenkins/` subdirectories without symlinks.

No `docker-cli`, no `docker-compose`, no `/var/run/docker.sock` mount. The Jenkins container has no Docker access — it only needs SSH to reach the host.

#### `compose.yaml`

Defines the two-container stack. Key design decisions:

- `jenkins` service uses `build:` (not `image:`) so the custom image is

  always built from the committed `Dockerfile`.

- `env_file: .env` sources `JENKINS_ADMIN_PASSWORD` and

  `MC_DEPLOY_PRIVATE_KEY_B64` at runtime from the gitignored secrets file. Compose exits with a clear error if `.env` is absent.

- No `ports:` block on `jenkins` — the UI is reachable only through nginx on

  port 443. The `127.0.0.1:8080:8080` loopback binding from refactor04 has been removed.

- `extra_hosts: host.docker.internal:host-gateway` on both services maps the

  host gateway inside each container for the SSH-back-to-host path.

- `jenkins_home` named volume persists Jenkins state across restarts.

  `docker compose down --volumes` wipes it intentionally during a full rebuild.

- `restart: unless-stopped` on both services.
- `JAVA_OPTS: "-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"`

  pins the controller timezone to UTC so `Deploy_Job`'s `cron('0 0 * * *')` evaluates at 00:00 UTC.

#### `jenkins.yaml`

**JCasC** YAML embedded in the custom Jenkins image at build time. Read by the `configuration-as-code` plugin on every startup. Configures:

- `numExecutors: 1` — one executor is sufficient for the two thin SSH-wrapper

  jobs.

- Local security realm: one `admin` user whose password is

  `${JENKINS_ADMIN_PASSWORD}` (env-var interpolation; never hardcoded).

- `loggedInUsersCanDoAnything` authorization strategy with

  `allowAnonymousRead: false`.

- `unclassified.location.url: https://ydjs-hub.me/` — the Jenkins root URL.

  (Must be under `unclassified.location` in JCasC 1.55+; placing it under `jenkins.rootUrl` causes a startup failure. See Developer Notes.)

- `Deploy_Job` pipeline job via `job-dsl`: `cron('0 0 * * *')` trigger,

  Jenkinsfile content inlined, `sandbox(true)`.

- `Reboot_Action` pipeline job via `job-dsl`: no trigger, Jenkinsfile content

  inlined, `sandbox(true)`.

The SSH deploy credential (`mc-oci-deploy-key`) is **not** defined in this YAML. Docker env vars cannot carry literal newlines reliably, so the PEM private key is base64-encoded in `.env` and reconstructed by the Groovy init script below.

#### `init.groovy.d/add-deploy-credential.groovy`

Groovy init script embedded in the custom Jenkins image. Runs on every Jenkins startup from `$JENKINS_HOME/init.groovy.d/`.

Behavior:

1. Reads `MC_DEPLOY_PRIVATE_KEY_B64` from `System.getenv()`.
2. If absent or empty: logs a warning and returns without crashing Jenkins.
3. Decodes via `Base64.getDecoder().decode()` to recover the PEM private key

   with embedded newlines.

4. Checks the global credentials store for an existing credential with ID

   `mc-oci-deploy-key` — idempotent across restarts.

5. If not present: creates a `BasicSSHUserPrivateKey` credential with

   ID `mc-oci-deploy-key`, username `ubuntu`, and the decoded PEM key, and adds it to the global domain.

6. The entire script is wrapped in `try/catch`; a failure logs a warning

   but does not crash Jenkins startup.

#### `.env.example`

Committed template for the gitignored `docker/.env` secrets file. Copy to `.env` and fill in real values before running `rebuild-containers.sh`.

```bash
# JENKINS_ADMIN_PASSWORD - password for the Jenkins admin account (JCasC).
# Choose a strong password. Never commit the real value.
JENKINS_ADMIN_PASSWORD=changeme

# MC_DEPLOY_PRIVATE_KEY_B64 - base64-encoded (single line) private key for
# the mc-oci-deploy SSH keypair. Generate with:
#   base64 -w0 ~/.ssh/mc-oci-deploy
# The public key must be in ~ubuntu/.ssh/authorized_keys on the VM.
MC_DEPLOY_PRIVATE_KEY_B64=<base64-encoded-private-key-here>
```

### `nginx/` — HTTPS reverse proxy

#### `ydjs-hub.me.conf`

Nginx site configuration, mounted read-only into the `nginx` container as `/etc/nginx/conf.d/default.conf`. Adapted from the host's pre-existing `/etc/nginx/sites-available/default`.

The `443 ssl` server block `location /` proxies all traffic to the Jenkins container:

```nginx
proxy_pass         http://jenkins:8080;
proxy_redirect     http://jenkins:8080/ https://ydjs-hub.me/;
proxy_read_timeout 90s;
proxy_set_header   Host              $host;
proxy_set_header   X-Real-IP         $remote_addr;
proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
proxy_set_header   X-Forwarded-Proto https;
```

`proxy_redirect` rewrites Jenkins-generated redirect responses so the client receives `https://ydjs-hub.me/` URLs rather than internal `http://jenkins:8080/` ones. `X-Forwarded-Proto https` prevents Jenkins from generating plain-HTTP redirect loops when it sees itself behind a proxy.

The `server_name ydjs-hub.me www.ydjs-hub.me`, TLS certificate paths (`/etc/letsencrypt/live/ydjs-hub.me/`), and 80-to-443 redirect block are preserved from the host's Certbot-managed configuration.

> [!NOTE] As of refactor05, `ydjs-hub.me` serves the Jenkins UI. The previous `proxy_pass http://host.docker.internal:5000` website upstream has been replaced. Restoring the website requires either a separate nginx location block or a future container at port 5000.

### `jenkins/` — CI pipeline jobs

#### `plugins.txt`

Seven plugins pre-installed at image build time by `jenkins-plugin-cli`. Dependencies are resolved automatically.

| Plugin ID | Purpose |
| --- | --- |
| `ssh-agent` | Provides `sshagent {}` to load the deploy key into an ssh-agent scoped to a pipeline block |
| `ssh-credentials` | Enables the "SSH Username with private key" credential type |
| `credentials-binding` | Secure credential lookup and injection into pipeline steps |
| `workflow-aggregator` | Declarative Pipeline (`pipeline {}`) syntax support |
| `timestamper` | Prefixes build log lines with timestamps via `timestamps()` |
| `configuration-as-code` | JCasC enabler: reads `jenkins.yaml` at startup |
| `job-dsl` | Required by JCasC's `jobs:` block for creating pipeline jobs from YAML |

#### `Deploy_Job.Jenkinsfile`

Standalone reference copy of the `Deploy_Job` pipeline script. The authoritative version is inlined in `docker/jenkins.yaml` and loaded by JCasC; this file serves as a readable, diffable source of record.

The job fires daily at `cron('0 0 * * *')` UTC (UTC guaranteed by `JAVA_OPTS=-Duser.timezone=UTC`), loads the `mc-oci-deploy-key` credential into an ssh-agent, and runs:

```bash
ssh -o StrictHostKeyChecking=accept-new ubuntu@host.docker.internal \
    '~/deploy/mc-deploy.sh --deploy'
```

`StrictHostKeyChecking=accept-new` trusts the host key on the first connection and pins it, so the job is never blocked by an interactive prompt. `disableConcurrentBuilds()` prevents overlapping deploy runs.

#### `Reboot_Action.Jenkinsfile`

Standalone reference copy of the `Reboot_Action` pipeline script, inlined in `jenkins.yaml` for JCasC.

Manually triggered from the Jenkins UI (no `triggers` block). Runs:

```bash
ssh -o StrictHostKeyChecking=accept-new ubuntu@host.docker.internal \
    '~/deploy/mc-deploy.sh --reboot'
```

Same credential and host-binding as `Deploy_Job`. `disableConcurrentBuilds()` prevents overlapping reboot runs.

> [!NOTE] The Jenkinsfile sources in `jenkins/` use a multi-line `sh """..."""` with a backslash continuation for readability. The JCasC-inlined versions in `jenkins.yaml` use single-line `sh "..."` to avoid multi-layer escaping issues. See Developer Notes for the full explanation.

## How the pieces connect

The startup and operation sequence proceeds as follows.

1. `scripts/provision.sh` prepares the host: Docker Engine and the Compose

   plugin, the `ubuntu` docker group membership, a 4G `/swapfile` with `vm.swappiness=10`, and `~/deploy/`. It never touches the live `mc` session.

2. `scripts/mc-deploy.sh` is copied to `~/deploy/mc-deploy.sh` and made

   executable. All deploy and reboot logic lives here; the Jenkins jobs are thin SSH wrappers that call this script with a flag.

3. The SSH deploy keypair (`mc-oci-deploy`) is created on the VM:

   ```bash
   ssh-keygen -t ed25519 -C "mc-oci-deploy" -f ~/.ssh/mc-oci-deploy -N ""
   cat ~/.ssh/mc-oci-deploy.pub >> ~/.ssh/authorized_keys
   ```

   The public key grants SSH access from inside the Jenkins container back to the host as `ubuntu`. The private key is base64-encoded and placed in `docker/.env` as `MC_DEPLOY_PRIVATE_KEY_B64`.

4. `docker/.env` is created from `.env.example` on the VM (never committed):

   ```bash
   cp docker/.env.example docker/.env
   # then edit JENKINS_ADMIN_PASSWORD and MC_DEPLOY_PRIVATE_KEY_B64
   ```

5. `scripts/rebuild-containers.sh` performs the full container lifecycle:

   tears down the stack, rebuilds the custom Jenkins image (which bakes in `plugins.txt`, `jenkins.yaml`, and `init.groovy.d/`), and starts the stack. On first startup, JCasC creates the admin user and both pipeline jobs; the Groovy init script creates the `mc-oci-deploy-key` SSH credential.

6. **Daily at 00:00 UTC**, `Deploy_Job` fires: Jenkins SSHes to

   `ubuntu@host.docker.internal` and runs `mc-deploy.sh --deploy`. If the latest GitHub release tag matches the deployed tag, the server is left running unchanged. If a new tag is found, the new bundle is downloaded, validated, swapped in, and the server is restarted with readiness verification. Failed deploys roll back to the previous bundle automatically.

7. **On demand**, an operator triggers `Reboot_Action` from

   `https://ydjs-hub.me/`: Jenkins SSHes to the host and runs `mc-deploy.sh --reboot`, which gracefully stops and relaunches the current bundle without downloading anything.

8. The `nginx` container terminates HTTPS at port 443 and reverse-proxies all

   traffic to the `jenkins` container on the Docker bridge network at `http://jenkins:8080`. No host port is published for Jenkins directly.

## Secrets and credentials

No secrets are committed to the repository. The runtime secrets model is:

| Secret | Where it lives | How it reaches Jenkins |
| --- | --- | --- |
| Jenkins admin password | `docker/.env` (gitignored), `JENKINS_ADMIN_PASSWORD` | JCasC `${JENKINS_ADMIN_PASSWORD}` interpolation |
| Deploy private key | `docker/.env` (gitignored), base64-encoded in `MC_DEPLOY_PRIVATE_KEY_B64` | Groovy init script decodes and registers as `mc-oci-deploy-key` |
| Deploy public key | `~ubuntu/.ssh/authorized_keys` on the VM host | SSH authentication for SSH-back-to-host |

The `jenkins_home` Docker volume, the `~/.mc-lovers-deployed-tag` marker, and the downloaded release archive are runtime state generated on the VM and are not committed.

> [!NOTE]
> `ssh-copy-id` always fails on this VM — the VM enforces public-key authentication only, so `ssh-copy-id` has no password fallback. Always append the public key directly: `cat ~/.ssh/mc-oci-deploy.pub >> ~/.ssh/authorized_keys`

The deploy key can be optionally restricted in `authorized_keys` so it may only be used to run the deploy script and only from the Docker bridge network. Add the following prefix on the same line as the key material (replace `AAAA...` with the actual public key):

```text
command="~/deploy/mc-deploy.sh ${SSH_ORIGINAL_COMMAND#* }",from="172.17.0.0/16",no-agent-forwarding,no-port-forwarding,no-x11-forwarding,no-pty ssh-ed25519 AAAA... mc-oci-deploy
```

`from="172.17.0.0/16"` limits use to the docker bridge subnet. `command=` forces the deploy script; Jenkins passes only the flag (`--deploy` or `--reboot`) and the forced command runs the script with it. Keep the existing operator SSH key on a separate, unrestricted `authorized_keys` line.

## Operator runbook

### First-time provisioning

Run once on a fresh VM (safe to re-run on an existing VM):

```bash
# 1. Transfer the script to the VM
scp -i ~/.ssh/<your-key> devops-oci/scripts/provision.sh ubuntu@150.136.126.93:~/

# 2. Run it
ssh -i ~/.ssh/<your-key> ubuntu@150.136.126.93 'bash ~/provision.sh'

# 3. Re-login for docker group membership to take effect
# Then verify:
docker run --rm hello-world
```

After provisioning, create the SSH deploy keypair and install the public key:

```bash
# Generate (run on the VM)
ssh-keygen -t ed25519 -C "mc-oci-deploy" -f ~/.ssh/mc-oci-deploy -N ""

# Install the public key (direct append; ssh-copy-id does not work on this VM)
cat ~/.ssh/mc-oci-deploy.pub >> ~/.ssh/authorized_keys

# Optional: restrict the key to the deploy script and docker bridge only.
# Edit ~/.ssh/authorized_keys and prefix the mc-oci-deploy line:
# command="~/deploy/mc-deploy.sh ${SSH_ORIGINAL_COMMAND#* }",from="172.17.0.0/16",no-agent-forwarding,no-port-forwarding,no-x11-forwarding,no-pty
# (see Secrets and credentials section for the full line format)

# Encode the private key for docker/.env
base64 -w0 ~/.ssh/mc-oci-deploy
# Paste the output as MC_DEPLOY_PRIVATE_KEY_B64 in docker/.env
```

### Deploying or rebuilding the container stack

After any change to `Dockerfile`, `plugins.txt`, `jenkins.yaml`, `init.groovy.d/`, `compose.yaml`, or `ydjs-hub.me.conf`:

```bash
# 1. Transfer updated files from the repo to the VM
scp -i ~/.ssh/vm-oci-arm-a1-ubuntu@150.136.126.93.key \
    devops-oci/docker/Dockerfile \
    devops-oci/docker/jenkins.yaml \
    devops-oci/docker/compose.yaml \
    ubuntu@150.136.126.93:~/devops-oci/docker/

# 2. Ensure docker/.env exists on the VM with real values
# (copy from .env.example and fill in; see Secrets section)

# 3. Run the rebuild script
ssh -i ~/.ssh/vm-oci-arm-a1-ubuntu@150.136.126.93.key \
    ubuntu@150.136.126.93 '~/devops-oci/scripts/rebuild-containers.sh'
```

The rebuild wipes `jenkins_home` and recreates it from JCasC. All manual UI changes to jobs or credentials are lost on rebuild — make them in `jenkins.yaml` instead.

### Firewall and TLS setup

The VM uses `iptables` directly (not `ufw`). The _required_ ingress rules are:

```bash
# Bedrock UDP and Minecraft TCP
sudo iptables -I INPUT -p udp --dport 19132 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 25565 -j ACCEPT
# HTTP and HTTPS for nginx
sudo iptables -I INPUT 5 -p tcp --dport 80  -j ACCEPT
sudo iptables -I INPUT 5 -p tcp --dport 443 -j ACCEPT
# Persist across reboots
sudo apt install iptables-persistent -y
sudo netfilter-persistent save
```

TLS certificates are managed by Certbot. The certificates auto-renew via a systemd timer installed by Certbot. To issue or renew manually:

```bash
sudo certbot --nginx -d ydjs-hub.me -d www.ydjs-hub.me
sudo certbot renew --dry-run   # verify the renewal timer works
```

After editing the nginx site config:

```bash
docker exec nginx nginx -t       # validate inside the container
docker compose -f ~/devops-oci/docker/compose.yaml restart nginx
```

### Manual Minecraft server operations

The Minecraft server runs in a detached `screen` session. Common operations:

```bash
# Attach to the running session
screen -r mc

# Detach without stopping (press inside the session)
# Ctrl+A, then D

# List all screen sessions
screen -ls

# Kill the session from outside (graceful stop first is preferred)
screen -X -S mc quit

# Hard reset: download and run the latest bundle from scratch
rm -rf mc-lovers mc-lovers.prev mc-lovers.new mc-lovers-ubuntu-arm64.tar.gz*
wget https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz
tar -xzvf mc-lovers-ubuntu-arm64.tar.gz
sudo apt install -y screen
screen -X -S mc quit 2>/dev/null || true
screen -dmS mc ./mc-lovers/bin/mc-lovers

# Soft reset: restart the already-extracted bundle
screen -X -S mc quit 2>/dev/null || true
screen -dmS mc ./mc-lovers/bin/mc-lovers

# Verify ports after restart
ss -tulnp | grep 25565   # Java Edition TCP
ss -tulnp | grep 19132   # Bedrock UDP

# Monitor hardware usage (CPU, RAM, swap)
htop
```

### Verifying live state

```bash
# Container status
docker ps

# Jenkins startup log (last 50 lines)
docker logs jenkins --tail 50

# nginx config validation
docker exec nginx nginx -t

# Screen session
screen -ls

# Port check
ss -tulnp | grep -E '25565|19132|80|443'

# Jenkins API health check (replace password as needed)
curl -sI -u admin:<password> https://ydjs-hub.me/api/json
```

## Developer notes

### SSH-back-to-host vs Docker-outside-of-Docker

Two distinct Jenkins deployment patterns are used across this project. The choice depends on what Jenkins's deploy target is.

**DooD** mounts `/var/run/docker.sock` from the host into the Jenkins container, giving Jenkins full control of the host Docker daemon. Used in `devops-aws/` where the deploy target is a sibling application container — Jenkins issues `docker build`, `docker stop`, and `docker run` as host-level operations. This requires `docker-cli` (and optionally `docker-compose`) installed inside the Jenkins image; mounting the socket alone is not enough.

**SSH-back-to-host** (this folder) requires no socket mount and no Docker tooling in the Jenkins image. The Jenkins container SSHes to the host user and runs a shell script. It is correct here because the deploy target is a host `screen` session, not a container. Privilege is narrower: the deploy key can be scoped with `command=` and `from=` in `authorized_keys`.

Side-by-side comparison:

| Dimension | devops-aws (DooD) | devops-oci (SSH-back-to-host) |
| --- | --- | --- |
| Deploy target | Docker container (backend) | Host process (screen session) |
| Jenkins accesses host via | `/var/run/docker.sock` mount | SSH keypair |
| docker-cli in image | _Required_ | Not needed |
| docker-compose in image | _Required_ | Not needed |
| Jenkins port on host | Published (9090:8080) | Not published (nginx proxies) |
| Jenkins UI access | Direct on port 9090 | Via nginx HTTPS on 443 |
| Setup wizard | Skipped via JAVA_OPTS | Skipped via JAVA_OPTS + JCasC |
| Plugin install | Build-time | Build-time |
| Job/credential config | Manual UI | JCasC YAML + Groovy init script |
| Host privilege | Full Docker daemon | SSH to one user, script-limited |

If the OCI setup ever needs Jenkins to manage Docker containers (for example, to containerize the website upstream), the pattern would evolve to a hybrid: add `/var/run/docker.sock` and `docker-cli` back alongside the existing SSH path. The Minecraft deploy path would remain SSH-based.

### JCasC rootUrl placement (JCasC 1.55+)

In JCasC plugin version 1.55 and later, `rootUrl` is not a valid attribute under the `jenkins:` block. Placing it there produces the startup error:

```text
Invalid configuration elements for type: class jenkins.model.Jenkins : rootUrl.
```

The correct path is under `unclassified.location`:

```yaml
# Wrong (pre-1.55):
jenkins:
  rootUrl: "https://ydjs-hub.me/"

# Correct (1.55+):
unclassified:
  location:
    url: "https://ydjs-hub.me/"
```

### JCasC inlined pipeline escaping

Jenkinsfile content inlined in `jenkins.yaml` passes through three layers of processing: YAML block scalar, Job DSL `script('''...''')` single-quoted string, and Groovy `sh "..."`. Multi-line `sh """..."""` with a backslash line continuation (`\\\\` in the YAML, `\\` in the Groovy string, `\` to the shell) does not survive this chain intact. The shell receives a literal backslash-space rather than a continuation, so the host argument on the second line is treated as a separate bare word, `MC_HOST` expands to empty, and SSH reports "hostname contains invalid characters".

The fix is to place the entire `ssh` command on a single line:

```groovy
# Wrong (multi-line, breaks in JCasC-inlined context):
sh """
    ssh -o StrictHostKeyChecking=accept-new \\
        ${MC_HOST} '~/deploy/mc-deploy.sh --reboot'
"""

# Correct (single-line):
sh "ssh -o StrictHostKeyChecking=accept-new ${MC_HOST} '~/deploy/mc-deploy.sh --reboot'"
```

The standalone `jenkins/` Jenkinsfiles use the multi-line form for readability — they are never processed by Job DSL, so the escaping is correct in that context.

### Deployment history

**refactor04-oci_scheduled_deploy** established the foundational host configuration: installed Docker 29.8.1 and Compose v5.5.1, provisioned 4G swap, installed `mc-deploy.sh`, launched the Jenkins and nginx containers using the stock `jenkins/jenkins:lts-jdk21` image, and confirmed the `--deploy`, `--reboot`, and rollback paths. Jenkins was configured manually through the setup wizard (admin user `jaehoonsong`, plugins installed via UI, jobs created via UI, deploy credential pasted via UI). nginx reverse-proxied to `host.docker.internal:5000` (a website upstream that was not running).

Fixed during refactor04: `resolve_latest_tag` was rewritten after GitHub changed the release asset CDN URL to a signed blob that no longer carries the tag in its path. The fix parses the `/releases/latest` page redirect instead. Backup of the original: `~/deploy/mc-deploy.sh.bak.6_1`.

**refactor05-oci_jenkins_scripted_setup** replaced all manual Jenkins configuration with code. Changes made (commits `3e325b9`, `399ec84`, `c26009c`):

- `plugins.txt` — added `configuration-as-code` and `job-dsl` (7 plugins

  total).

- `docker/Dockerfile` — new custom Jenkins image; bakes in plugins, JCasC

  YAML, and Groovy init script; skips the setup wizard.

- `docker/jenkins.yaml` — JCasC YAML: admin user via env var, Jenkins URL,

  `Deploy_Job` and `Reboot_Action` inlined.

- `docker/init.groovy.d/add-deploy-credential.groovy` — decodes

  `MC_DEPLOY_PRIVATE_KEY_B64` and registers `mc-oci-deploy-key` on startup.

- `docker/compose.yaml` — `image:` replaced with `build:` block; loopback

  port binding on 8080 removed; `env_file: .env` added.

- `docker/.env.example` — committed secrets template.
- `nginx/ydjs-hub.me.conf` — `proxy_pass` changed from

  `host.docker.internal:5000` to `jenkins:8080`; `proxy_redirect`, `proxy_read_timeout 90s`, and `X-Forwarded-Proto https` added.

- `scripts/rebuild-containers.sh` — new one-command rebuild script.
- `.gitignore` — `devops-oci/docker/.env` excluded; negation rules for

  `init.groovy.d/` added to override a conflicting `*.d` pattern.

Bugs found and fixed during the live rebuild:

- JCasC `rootUrl` placed under `jenkins:` instead of `unclassified.location`

  (fix: commit `399ec84`).

- Inlined `sh """..."""` multi-line continuation broke `MC_HOST` expansion

  (fix: commit `c26009c`; see the escaping note above).

After refactor05, the Jenkins admin identity changed from `jaehoonsong` (manual wizard) to `admin` (JCasC). The admin password is set via `JENKINS_ADMIN_PASSWORD` in `docker/.env` on the VM.

## Current live state

The following snapshot reflects the state after the refactor05 rebuild and the successful Reboot_Action verification run.

```text
VM:              ubuntu@150.136.126.93  OCI ARM A1, Ubuntu 24.04.3, aarch64
screen session:  1761611.mc (Detached)
java pid:        (relaunched by Reboot_Action; check with pgrep -f mc-lovers)
server:          purpur-1.21.4-2416.jar, -Xms1024M -Xmx1024M
TCP 25565:       LISTEN
UDP 19132:       UNCONN
TAG_MARKER:      v2.0.2
swap:            /swapfile 4G active, vm.swappiness=10
docker:          29.8.1, Compose v5.5.1
jenkins image:   custom (built from docker/Dockerfile)
containers:      jenkins (Up), nginx (Up)
nginx TLS:       cert CN=ydjs-hub.me, Let's Encrypt (from /etc/letsencrypt)
nginx upstream:  http://jenkins:8080 (service-name DNS)
jenkins admin:   admin  (password in docker/.env on VM)
jenkins URL:     https://ydjs-hub.me/
jenkins jobs:    Deploy_Job (cron 0 0 * * *), Reboot_Action (manual)
jenkins cred:    mc-oci-deploy-key (SSH Username with private key, username: ubuntu)
```

## Rollback

**Container stack rollback (to refactor04 state):** revert `compose.yaml` to use `image: jenkins/jenkins:lts-jdk21` instead of the `build:` block, restore the `127.0.0.1:8080:8080` port binding, revert `nginx/ydjs-hub.me.conf` to proxy `host.docker.internal:5000`, and run `rebuild-containers.sh`. The manual Jenkins configuration steps from refactor04 (wizard, plugins, credential, jobs) would need to be repeated.

**Minecraft deploy rollback:** handled automatically by `mc-deploy.sh` when the new bundle fails readiness verification. The previous bundle is restored from `~/mc-lovers.prev` and the server is relaunched before the script exits non-zero. No operator action is required for in-flight deploy rollbacks.

**Destroying and recreating everything from scratch:**

```bash
docker compose -f ~/devops-oci/docker/compose.yaml down --volumes
# Then run rebuild-containers.sh to bring it back up from code
~/devops-oci/scripts/rebuild-containers.sh
```

The `mc` screen session and the Minecraft server are fully independent of the Compose stack and are not affected by any `docker compose down/up`.
