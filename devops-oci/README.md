# OCI Automated Deploy: mc-lovers on the ARM A1 VM

The artifacts in this folder automate the deployment and operation of the mc-lovers Minecraft server on an **OCI** (**O**racle **C**loud **I**nfrastructure) ARM A1 VM (Ubuntu 24.04.3 LTS, aarch64, 2 vCPU, 11 GiB RAM, timezone `Etc/UTC`). A custom Jenkins container drives scheduled daily deploys and on-demand reboots by SSHing back to the VM host; a companion nginx container terminates HTTPS traffic for `ydjs-hub.me` and reverse-proxies the Jenkins UI. The Minecraft server is never containerized — it runs as a host-level `screen` session named `mc` and is never interrupted by container lifecycle events.

The document is organized by the **C4 model** abstraction tiers. The System Context section describes what the platform does and who it interacts with. The Container section decomposes it into its three runtime units and their wiring. Each container's internal modules are documented at the Component tier, and configuration artifacts, pipeline scripts, and state models at the Code tier. Operational runbooks and developer notes follow as supplementary appendices.

## System Context

The OCI automation stack is treated here as a single platform. The diagram below shows the actors and external systems that interact with it, without opening any of its internal units.

```mermaid
flowchart TB
    operator([Operator])
    players([Minecraft Players])
    cron([Jenkins cron])

    subgraph platform["OCI Automation Platform"]
        ociBox[mc-lovers stack\nJenkins + nginx + mc]
    end

    github[[GitHub Releases API]]
    browser[[ydjs-hub.me\nHTTPS]]

    operator -->|SSH port 22| ociBox
    operator -->|HTTPS port 443| browser
    browser -->|reverse proxy| ociBox
    players -->|TCP 25565 Java Edition| ociBox
    players -->|UDP 19132 Bedrock Edition| ociBox
    cron -->|cron 0 0 * * * UTC trigger| ociBox
    ociBox -.->|HTTPS download release archive| github

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef saas      fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
    class ociBox component;
    class operator,players,cron process;
    class github,browser saas;
    style platform fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
```

### External surface

| Port | Protocol | Direction | Actor | Purpose |
| --- | --- | --- | --- | --- |
| 22 | TCP | inbound | operator, Jenkins container | SSH; operator access and SSH-back-to-host deploy path |
| 80 | TCP | inbound | browser | HTTP; nginx redirects to 443 |
| 443 | TCP | inbound | browser, operator | HTTPS; nginx serves Jenkins UI via reverse proxy |
| 25565 | TCP | inbound | players | Minecraft Java Edition |
| 19132 | UDP | inbound | players | Minecraft Bedrock Edition (Geyser) |
| 8080 | TCP | internal | nginx → jenkins | Jenkins HTTP; not bound to host, internal bridge only |

## Container: Runtime Topology

The VM runs exactly three long-running processes side by side. None of them is nested inside another, and none of the containers publishes or proxies the Minecraft ports.

```mermaid
flowchart TB
    operator([Operator])
    players([Minecraft Players])
    github[[GitHub Releases API]]

    subgraph vm["OCI ARM A1 VM — ubuntu@150.136.126.93"]

        subgraph hostLayer["Host infrastructure\nsshd · Docker Engine · iptables · /etc/letsencrypt"]
            sshd[sshd\nport 22]
        end

        subgraph mcSession["mc screen session"]
            mc([mc-lovers server\nTCP 25565 · UDP 19132])
        end

        subgraph jenkinsCtr["jenkins container"]
            jenkins[Jenkins\nJCasC + plugins]
        end

        subgraph nginxCtr["nginx container"]
            nginx[nginx\nports 80/443]
        end

        jenkinsHome[(jenkins_home\nvolume)]
        tlsCerts[(Let's Encrypt\ncerts :ro)]
    end

    operator -->|SSH port 22| sshd
    operator -->|HTTPS port 443| nginx
    players -->|TCP 25565| mc
    players -->|UDP 19132| mc
    nginx -->|proxy_pass http://jenkins:8080| jenkins
    jenkins -->|ssh ubuntu@host.docker.internal\nmc-deploy.sh --deploy / --reboot| sshd
    sshd -->|exec as ubuntu| mc
    jenkins -.->|HTTPS download| github
    jenkins --- jenkinsHome
    nginx --- tlsCerts

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef database  fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef saas      fill:#F1F5F9,stroke:#64748B,stroke-width:2px,color:#111;
    class jenkins,nginx component;
    class mc,operator,players process;
    class jenkinsHome,tlsCerts database;
    class github saas;
    style vm fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style hostLayer fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style mcSession fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style jenkinsCtr fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style nginxCtr fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

Both containers use `restart: unless-stopped` and share the Compose default bridge network. The `jenkins` container deliberately omits the **DooD** (**D**ocker-**o**utside-**o**f-**D**ocker) pattern — no `/var/run/docker.sock` mount, no `docker-cli`. DooD is correct when Jenkins manages sibling containers (see Developer Notes); here the deploy target is a host process, so Jenkins reaches it through SSH only.

### End-to-end operation sequence

The sequence below shows a complete `Deploy_Job` run from cron trigger to verified server readiness, crossing all three containers and the host.

```mermaid
sequenceDiagram
    autonumber
    participant Cron as cron scheduler
    box aliceblue jenkins container
        participant JK as Jenkins
        participant SSH as ssh-agent
    end
    box aliceblue host (ubuntu)
        participant Host as ubuntu shell
        participant Script as mc-deploy.sh
    end
    box aliceblue mc screen session
        participant MC as mc server
    end
    participant GH as GitHub Releases API

    Cron->>JK: trigger Deploy_Job (0 0 * * *)
    activate JK
    JK->>SSH: load mc-oci-deploy-key
    SSH-->>JK: key loaded
    JK->>Host: ssh ubuntu@host.docker.internal mc-deploy.sh --deploy
    activate Host
    Host->>Script: exec mc-deploy.sh --deploy
    activate Script
    Script->>GH: HTTPS GET /releases/latest (follow redirect)
    GH-->>Script: resolved tag e.g. v2.0.3
    Script->>Script: compare tag vs TAG_MARKER
    alt latest already deployed
        Script-->>Host: exit 0 (no change)
    else new tag found
        Script->>GH: HTTPS download mc-lovers-ubuntu-arm64.tar.gz
        GH-->>Script: archive
        Script->>Script: validate (tar -tzf, check mc-lovers/bin/mc-lovers)
        Script->>MC: screen stuff "stop\r" (graceful stop)
        activate MC
        MC-->>Script: java child exited
        deactivate MC
        Script->>Script: swap bundle (prev -> mc-lovers.prev, new -> mc-lovers)
        Script->>MC: screen -dmS mc ./mc-lovers/bin/mc-lovers
        activate MC
        Script->>MC: poll TCP 25565 + UDP 19132 (up to 120s)
        MC-->>Script: both ports ready
        deactivate MC
        Script->>Script: advance TAG_MARKER, remove prev
        Script-->>Host: exit 0
    end
    deactivate Script
    Host-->>JK: SSH exit code
    deactivate Host
    JK-->>Cron: build result
    deactivate JK
```

### `mc` screen session (host process)

The Minecraft server runs directly on the VM as `ubuntu`, launched from `/home/ubuntu` as `screen -dmS mc ./mc-lovers/bin/mc-lovers`. It is not containerized and is never stopped by container lifecycle operations. Its heap (`-Xms1024M -Xmx1024M`) and session name (`mc`) are set by the launcher and are never altered by the deploy scripts.

#### `mc-deploy.sh` — Deploy/Reboot Logic

The single source of truth for deploying and restarting the server. All deploy logic lives here so the Jenkins jobs stay thin SSH wrappers and the script is independently testable on the host.

**`--deploy` state machine:**

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Idle

    Idle --> Resolving: --deploy flag
    Resolving --> Downloading: new tag found
    Resolving --> Idle: tag unchanged (exit 0)
    Downloading --> Validating: archive downloaded
    Downloading --> Idle: download failed (exit 1)
    Validating --> Stopping: archive valid
    Validating --> Idle: invalid archive (exit 1)
    Stopping --> Swapping: mc stopped
    Swapping --> Launching: bundle swapped
    Launching --> Verifying: mc relaunched
    Verifying --> Running: 25565 + 19132 ready
    Verifying --> RollingBack: ports not ready (timeout)
    RollingBack --> Launching: restore mc-lovers.prev
    Launching --> Verifying: relaunched from prev
    Running --> [*]
    RollingBack --> [*]: no prev bundle (exit 1)

    classDef state fill:#EEF2FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class Idle,Resolving,Downloading,Validating,Stopping,Swapping,Launching,Verifying,Running,RollingBack state
```

**`--deploy` algorithm** (steps map to state transitions above):

1. Resolve the latest tag by following the `releases/latest` page redirect and parsing `.../releases/tag/<tag>`. (The release asset **CDN** (**C**ontent **D**elivery **N**etwork) URL no longer carries the tag after a GitHub CDN change; the page redirect is stable.)
2. Read `~/.mc-lovers-deployed-tag`. If it matches the resolved tag, log "no change" and exit 0 without touching the server.
3. Download the archive to `~/mc-lovers-ubuntu-arm64.tar.gz.tmp`.
4. Validate: `tar -tzf` must succeed and the listing must contain `mc-lovers/bin/mc-lovers`. Abort before touching the live bundle on failure.
5. Extract to `~/mc-lovers.new`.
6. Gracefully stop `mc`: send `stop` via `screen -X stuff`, wait up to 60 s for the java child to exit, then kill by PID if needed.
7. Preserve `~/mc-lovers` as `~/mc-lovers.prev` for rollback.
8. Swap: `mv ~/mc-lovers.new/mc-lovers ~/mc-lovers`.
9. Relaunch: `screen -dmS mc ./mc-lovers/bin/mc-lovers` from `/home/ubuntu`.
10. Poll TCP 25565 and UDP 19132 for up to 120 s (5 s intervals).
11. On success: advance `TAG_MARKER`, remove `mc-lovers.prev`, promote the validated archive.
12. On failure: rollback — stop the new server, restore `mc-lovers.prev`, relaunch, verify readiness, then exit non-zero. A server is always left running in `mc` after a failed deploy.

**`--reboot` algorithm:**

1. Graceful stop (identical logic to step 6 above).
2. Relaunch from the current `~/mc-lovers` bundle.
3. Poll TCP 25565 and UDP 19132 for up to 120 s.
4. Exit 0 on success, non-zero if ports do not come up. Session name `mc`, heap flags, and `TAG_MARKER` are unchanged.

**Key constants:**

| Variable        | Value                       | Purpose               |
| --------------- | --------------------------- | --------------------- |
| `SESSION`       | `mc`                        | screen session name   |
| `BUNDLE`        | `~/mc-lovers`               | live bundle directory |
| `PREV`          | `~/mc-lovers.prev`          | rollback copy         |
| `NEW`           | `~/mc-lovers.new`           | extract staging area  |
| `TAG_MARKER`    | `~/.mc-lovers-deployed-tag` | deployed version tag  |
| `READY_TIMEOUT` | 120 s                       | readiness poll window |
| `STOP_TIMEOUT`  | 60 s                        | graceful stop window  |
| `POLL_INTERVAL` | 5 s                         | readiness poll step   |

#### `provision.sh` — Base Provisioner

Base provisioning helper for a fresh OCI ARM A1 VM. Every step is guarded so re-runs are safe. Never touches the running `mc` session.

The four guarded steps are as follows.

1. **Docker Engine + Compose plugin** — installs from Docker's official apt repository with the architecture pinned to `arm64` and the codename read from `/etc/os-release`. Skipped when `docker` and `docker compose version` already succeed.
2. **`docker` group** — adds `ubuntu` via `usermod -aG docker ubuntu`. Group membership takes effect on the _next_ login; re-login or run `newgrp docker` before using Docker without `sudo`.
3. **Swap file** — creates `/swapfile` (4 G) via `fallocate` (falls back to `dd`), sets permissions to 600, formats with `mkswap`, activates with `swapon`, appends to `/etc/fstab` for reboot persistence, and writes `vm.swappiness=10` to `/etc/sysctl.d/99-mc-lovers-swappiness.conf`. Each sub-step is guarded against duplication.
4. **`~/deploy/` directory** — creates the directory where `mc-deploy.sh` is installed on the host.

```bash
./provision.sh       # run all four steps
./provision.sh --help
```

### `jenkins` container

The `jenkins` container is built from a custom image at deploy time. It pre-installs all plugins, skips the setup wizard, and loads its full configuration from a **JCasC** (**J**enkins **C**onfiguration **a**s **C**ode) YAML on every startup. No host port is published; the UI is reachable only through the nginx reverse proxy.

The diagram below shows how JCasC and the Groovy init script configure Jenkins on first startup, inside the container boundary.

```mermaid
sequenceDiagram
    autonumber
    box aliceblue jenkins container
        participant DC  as Docker Compose
        participant JVM as Jenkins JVM
        participant CasC as configuration-as-code plugin
        participant DSL as job-dsl plugin
        participant Groovy as init.groovy.d
    end

    DC->>JVM: docker compose up -d (jenkins service)
    activate JVM
    JVM->>CasC: load CASC_JENKINS_CONFIG = /casc_configs/jenkins.yaml
    activate CasC
    CasC->>JVM: create admin user (JENKINS_ADMIN_PASSWORD)
    CasC->>JVM: set rootUrl https://ydjs-hub.me/
    CasC->>DSL: execute pipelineJob(Deploy_Job) script
    CasC->>DSL: execute pipelineJob(Reboot_Action) script
    DSL-->>CasC: jobs created
    deactivate CasC
    JVM->>Groovy: exec add-deploy-credential.groovy
    activate Groovy
    Groovy->>Groovy: decode MC_DEPLOY_PRIVATE_KEY_B64 via Base64.getDecoder()
    Groovy->>JVM: check for existing mc-oci-deploy-key credential
    alt credential absent
        Groovy->>JVM: register BasicSSHUserPrivateKey mc-oci-deploy-key (ubuntu)
    else credential present
        Groovy-->>JVM: skip (idempotent)
    end
    deactivate Groovy
    JVM-->>DC: Jenkins is fully up and running
    deactivate JVM
```

#### `Dockerfile`

Builds the custom Jenkins image used by the `jenkins` Compose service. The build context in `compose.yaml` is set to `devops-oci/` (one level up) so `COPY` instructions reach both `docker/` and `jenkins/` subdirectories.

```text
FROM jenkins/jenkins:lts-jdk21
# No --platform: native arm64 via Docker manifest selection on the VM.

USER root
COPY jenkins/plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt

COPY docker/jenkins.yaml /var/jenkins_home/casc_configs/jenkins.yaml
COPY docker/init.groovy.d/ /var/jenkins_home/init.groovy.d/

USER jenkins
ENV CASC_JENKINS_CONFIG=/var/jenkins_home/casc_configs/jenkins.yaml
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"
```

No `docker-cli`, no `/var/run/docker.sock` mount. The container has no Docker access and needs only SSH to reach the host.

#### `compose.yaml`

Defines the two-container stack. Key design decisions:

- `jenkins` uses `build:` (not `image:`) so the image is always built from the committed `Dockerfile`.
- `env_file: .env` sources `JENKINS_ADMIN_PASSWORD` and `MC_DEPLOY_PRIVATE_KEY_B64`. Compose exits with a clear error if `.env` is absent.
- No `ports:` block on `jenkins` — the `127.0.0.1:8080:8080` loopback binding from refactor04 was removed. The UI is only reachable via nginx.
- `extra_hosts: host.docker.internal:host-gateway` on both services maps the VM's docker0 gateway inside each container for the SSH-back-to-host path.
- `jenkins_home` named volume persists Jenkins state across restarts; `docker compose down --volumes` wipes it intentionally during a full rebuild.
- `restart: unless-stopped` on both services.
- `JAVA_OPTS: "-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"` pins the controller timezone to UTC so `Deploy_Job`'s `cron('0 0 * * *')` evaluates at 00:00 UTC.

#### `jenkins.yaml` (JCasC)

JCasC YAML embedded in the image at build time. Read by the `configuration-as-code` plugin on every startup. Configures:

- `numExecutors: 1` — sufficient for the two thin SSH-wrapper jobs.
- Local security realm: one `admin` user with password `${JENKINS_ADMIN_PASSWORD}` (env-var interpolation; never hardcoded).
- `loggedInUsersCanDoAnything` with `allowAnonymousRead: false`.
- `unclassified.location.url: https://ydjs-hub.me/` — the Jenkins root URL. (Must be under `unclassified.location` in JCasC 1.55+; placing it under `jenkins.rootUrl` causes a startup failure. See Developer Notes.)
- `Deploy_Job` via `job-dsl`: `cron('0 0 * * *')`, Jenkinsfile inlined, `sandbox(true)`.
- `Reboot_Action` via `job-dsl`: no trigger, Jenkinsfile inlined, `sandbox(true)`.

The SSH deploy credential is **not** in this YAML because Docker env vars cannot carry literal newlines reliably. The **PEM** (**P**rivacy **E**nhanced **M**ail, the standard encoding format for cryptographic keys) private key is base64-encoded in `.env` and reconstructed by the Groovy init script.

#### `init.groovy.d/add-deploy-credential.groovy`

Groovy init script embedded in the image. Runs from `$JENKINS_HOME/init.groovy.d/` on every startup.

1. Reads `MC_DEPLOY_PRIVATE_KEY_B64` from `System.getenv()`.
2. If absent or empty: logs a warning and returns without crashing Jenkins.
3. Decodes via `Base64.getDecoder().decode()` to recover the PEM key with embedded newlines.
4. Checks the global credentials store for an existing `mc-oci-deploy-key` entry — idempotent across restarts.
5. If absent: creates a `BasicSSHUserPrivateKey` with ID `mc-oci-deploy-key`, username `ubuntu`, and the decoded PEM key, and registers it in the global domain.
6. The entire script is wrapped in `try/catch`; a failure logs a warning but does not crash Jenkins startup.

#### `plugins.txt`

Seven plugins pre-installed at image build time by `jenkins-plugin-cli`. Dependencies are resolved automatically.

| Plugin ID | Purpose |
| --- | --- |
| `ssh-agent` | Provides `sshagent {}` to load the deploy key into an ssh-agent scoped to a pipeline block |
| `ssh-credentials` | Enables the "SSH Username with private key" credential type |
| `credentials-binding` | Secure credential lookup and injection into pipeline steps |
| `workflow-aggregator` | Declarative Pipeline (`pipeline {}`) syntax support |
| `timestamper` | Prefixes build log lines with timestamps via `timestamps()` |
| `configuration-as-code` | JCasC enabler — reads `jenkins.yaml` at startup |
| `job-dsl` | Required by JCasC's `jobs:` block for creating pipeline jobs from YAML |

#### `Deploy_Job.Jenkinsfile`

Standalone reference copy of the `Deploy_Job` pipeline script. The authoritative version is inlined in `jenkins.yaml` and loaded by JCasC; this file is the readable, diffable source of record.

Fires daily at `cron('0 0 * * *')` UTC (guaranteed by `JAVA_OPTS=-Duser.timezone=UTC`), loads `mc-oci-deploy-key` into an ssh-agent, and runs:

```bash
ssh -o StrictHostKeyChecking=accept-new ubuntu@host.docker.internal \
    '~/deploy/mc-deploy.sh --deploy'
```

`StrictHostKeyChecking=accept-new` trusts the host key on first connect and pins it, preventing interactive prompts. `disableConcurrentBuilds()` prevents overlapping deploy runs.

#### `Reboot_Action.Jenkinsfile`

Standalone reference copy of the `Reboot_Action` pipeline script, inlined in `jenkins.yaml` for JCasC. Manually triggered from the Jenkins UI (no `triggers` block). Runs:

```bash
ssh -o StrictHostKeyChecking=accept-new ubuntu@host.docker.internal \
    '~/deploy/mc-deploy.sh --reboot'
```

Same credential and host-binding as `Deploy_Job`. `disableConcurrentBuilds()` prevents overlapping reboot runs.

> [!NOTE] The `jenkins/` Jenkinsfiles use a multi-line `sh """..."""` with a backslash continuation for readability. The JCasC-inlined versions in `jenkins.yaml` use single-line `sh "..."` to avoid multi-layer escaping issues. See Developer Notes for the full explanation.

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

### `nginx` container

Stock `nginx` image, publishes host ports 80 and 443, terminates TLS using the host's Let's Encrypt certificates (mounted read-only from `/etc/letsencrypt`), and reverse-proxies all traffic to the `jenkins` container via Docker service-name DNS.

#### `ydjs-hub.me.conf`

Nginx site configuration, mounted read-only as `/etc/nginx/conf.d/default.conf`. Adapted from the host's pre-existing `/etc/nginx/sites-available/default`.

The `443 ssl` server block `location /` proxies to the Jenkins container:

```nginx
proxy_pass         http://jenkins:8080;
proxy_redirect     http://jenkins:8080/ https://ydjs-hub.me/;
proxy_read_timeout 90s;
proxy_set_header   Host              $host;
proxy_set_header   X-Real-IP         $remote_addr;
proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
proxy_set_header   X-Forwarded-Proto https;
```

`proxy_redirect` rewrites Jenkins-generated redirect responses so the client receives `https://ydjs-hub.me/` URLs rather than `http://jenkins:8080/` ones. `X-Forwarded-Proto https` prevents Jenkins from generating plain-HTTP redirect loops when it detects a proxy. The `server_name`, TLS certificate paths, and 80-to-443 redirect block are preserved from Certbot's managed configuration.

> [!NOTE] As of refactor05, `ydjs-hub.me` serves the Jenkins UI. The previous `proxy_pass http://host.docker.internal:5000` website upstream has been replaced. Restoring the website requires either a separate nginx location block or a future container at port 5000.

### `rebuild-containers.sh` — Stack Lifecycle

Tears down the Jenkins + nginx Compose stack, rebuilds the custom Jenkins image from scratch, and brings the stack back up. Run this after any change to `Dockerfile`, `plugins.txt`, `jenkins.yaml`, or `init.groovy.d/` scripts.

```mermaid
flowchart TD
    start([operator invokes rebuild-containers.sh]) --> checkEnv{docker/.env\nexists?}
    checkEnv -->|no| abort[[exit 1\nprint error]]
    checkEnv -->|yes| down[docker compose down --volumes\nstop containers, wipe jenkins_home]
    down --> build[docker compose build --no-cache\nrebuild Jenkins image]
    build --> up[docker compose up -d\nstart containers detached]
    up --> tail[timeout 30 docker logs -f jenkins\ntail log for startup confirmation]
    tail --> done([Jenkins reachable at https://ydjs-hub.me/])

    classDef process fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef saas    fill:#F1F5F9,stroke:#64748B,stroke-width:1px,color:#111;
    class start,done,down,build,up,tail process;
    class abort saas;
    style checkEnv fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,color:#111;
```

The script resolves `COMPOSE_DIR` relative to its own location via `dirname "$0"` — it works from any working directory. Never references `screen`, port 25565, or port 19132. Safe to run while the `mc` session is active.

```bash
# on the VM, from any directory:
~/devops-oci/scripts/rebuild-containers.sh
```

The rebuild wipes `jenkins_home` and recreates it from JCasC. All manual UI changes to jobs or credentials are lost on rebuild — make them in `jenkins.yaml` instead.

## Secrets and Credentials

No secrets are committed to the repository. The runtime secrets model is:

| Secret | Storage | How it reaches Jenkins |
| --- | --- | --- |
| Jenkins admin password | `docker/.env` (gitignored), `JENKINS_ADMIN_PASSWORD` | JCasC `${JENKINS_ADMIN_PASSWORD}` env-var interpolation |
| Deploy private key | `docker/.env` (gitignored), base64-encoded in `MC_DEPLOY_PRIVATE_KEY_B64` | Groovy init script decodes and registers as `mc-oci-deploy-key` credential |
| Deploy public key | `~ubuntu/.ssh/authorized_keys` on the VM host | SSH authentication for SSH-back-to-host calls from Jenkins |

The `jenkins_home` Docker volume, the `~/.mc-lovers-deployed-tag` marker, and the downloaded release archive are runtime state generated on the VM and are not committed.

> [!NOTE] `ssh-copy-id` always fails on this VM — the VM enforces public-key authentication only, so `ssh-copy-id` has no password fallback. Always append the public key directly: `cat ~/.ssh/mc-oci-deploy.pub >> ~/.ssh/authorized_keys`

The deploy key can be optionally restricted in `authorized_keys` so it may only run the deploy script from the Docker bridge network. Add the following prefix on the same line as the key material (replace `AAAA...` with the actual public key):

```text
command="~/deploy/mc-deploy.sh ${SSH_ORIGINAL_COMMAND#* }",from="172.17.0.0/16",no-agent-forwarding,no-port-forwarding,no-x11-forwarding,no-pty ssh-ed25519 AAAA... mc-oci-deploy
```

`from="172.17.0.0/16"` limits use to the docker bridge subnet. `command=` forces the deploy script; Jenkins passes only the flag (`--deploy` or `--reboot`) and the forced command runs the script with it. Keep the existing operator SSH key on a separate, unrestricted `authorized_keys` line.

## Operator Runbook

### First-time provisioning

Run once on a fresh VM (safe to re-run on an existing VM):

```bash
# 1. Transfer the provisioner to the VM
scp -i ~/.ssh/<your-key> devops-oci/scripts/provision.sh ubuntu@150.136.126.93:~/

# 2. Run it
ssh -i ~/.ssh/<your-key> ubuntu@150.136.126.93 'bash ~/provision.sh'

# 3. Re-login for docker group membership to take effect, then verify:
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
# (copy from .env.example and fill in; see Secrets and credentials section)

# 3. Run the rebuild script
ssh -i ~/.ssh/vm-oci-arm-a1-ubuntu@150.136.126.93.key \
    ubuntu@150.136.126.93 '~/devops-oci/scripts/rebuild-containers.sh'
```

### Accessing the Jenkins UI

Jenkins publishes no host port. The `jenkins` container's port 8080 is not bound
to the VM's network interface (`HostConfig.PortBindings` is `{}`), so
`http://150.136.126.93:8080` does not work. There are two ways in.

**Option A — HTTPS via nginx (primary path)**

Open `https://ydjs-hub.me/` in a browser. The nginx container terminates TLS and
reverse-proxies to `jenkins:8080` on the Docker bridge network. Log in with the
credentials in `docker/.env` on the VM (`admin` / value of `JENKINS_ADMIN_PASSWORD`).

This requires DNS for `ydjs-hub.me` to resolve to `150.136.126.93` and the Let's
Encrypt certificate to be valid. If either condition fails, use Option B.

**Option B — SSH tunnel to the Docker bridge IP (fallback)**

The Jenkins container's bridge IP is `172.18.0.3` (verify with
`docker inspect jenkins --format '{{.NetworkSettings.Networks.docker_default.IPAddress}}'`
on the VM). Forward a local port through SSH directly to that IP:

```bash
# Run on your laptop, keep the terminal open:
ssh -i ~/.ssh/vm-oci-arm-a1-ubuntu@150.136.126.93.key \
    -L 9090:172.18.0.3:8080 \
    -N ubuntu@150.136.126.93
```

Then open `http://localhost:9090/` in a browser. The tunnel stays open as long as
the `ssh` process runs; close it with Ctrl+C when done.

> [!NOTE]
> If the container is recreated by `rebuild-containers.sh`, its bridge IP may
> change. Re-run the `docker inspect` command on the VM to get the current IP
> before opening a new tunnel. Option A (nginx) is unaffected by IP changes.

### Firewall and TLS setup

The VM uses `iptables` directly (not `ufw`). The _required_ ingress rules:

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

TLS certificates are managed by Certbot and auto-renew via a systemd timer. To issue or renew manually:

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
# Detach without stopping (press inside the session): Ctrl+A, then D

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

# Monitor hardware usage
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

## Developer Notes

### SSH-back-to-host vs Docker-outside-of-Docker

Two distinct Jenkins deployment patterns are used across this project. The choice depends on what Jenkins's deploy target is.

DooD mounts `/var/run/docker.sock` from the host into the Jenkins container, giving Jenkins full control of the host Docker daemon. Used in `devops-aws/` where the deploy target is a sibling application container — Jenkins issues `docker build`, `docker stop`, and `docker run` as host-level operations. This requires `docker-cli` (and optionally `docker-compose`) installed inside the Jenkins image; mounting the socket alone is not enough.

**SSH-back-to-host** (this folder) requires no socket mount and no Docker tooling in the Jenkins image. The Jenkins container SSHes to the host user and runs a shell script. It is correct here because the deploy target is a host `screen` session, not a container. Privilege is narrower: the deploy key can be scoped with `command=` and `from=` in `authorized_keys`.

The two topologies differ structurally in how Jenkins reaches its target:

**DooD topology (AWS — `devops-aws/`):** Jenkins manages sibling containers through the host Docker daemon socket.

```mermaid
flowchart LR
    subgraph ec2["AWS EC2 VM"]
        subgraph jenkinsCtr["jenkins container"]
            jk["Jenkins\ndocker-cli installed"]
        end
        sock[("docker.sock")]
        dockerd["Docker daemon\nhost process"]
        subgraph appCtr["app container"]
            app["application\nbackend"]
        end
    end

    jk -->|"mount /var/run/docker.sock"| sock
    sock -->|"forwarded to"| dockerd
    dockerd -->|"docker stop / run app"| app

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef database  fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class jk,app,dockerd component;
    class sock database;
    style ec2 fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style jenkinsCtr fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style appCtr fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

**SSH-back-to-host topology (OCI — `devops-oci/`):** Jenkins reaches a host process over SSH. No Docker socket access.

```mermaid
flowchart LR
    subgraph ociVm["OCI ARM A1 VM"]
        subgraph jenkinsCtr["jenkins container"]
            jk["Jenkins\nno docker-cli\nno socket mount"]
        end
        hosts[("/etc/hosts\nhost.docker.internal\n= 172.17.0.1")]
        subgraph hostLayer["host (ubuntu)"]
            sshd["sshd\nport 22"]
            script["mc-deploy.sh\n--deploy / --reboot"]
        end
        subgraph mcSession["mc screen session"]
            mc(["mc-lovers server"])
        end
    end

    jk -->|"SSH ubuntu@host.docker.internal"| hosts
    hosts -->|"resolves to 172.17.0.1"| sshd
    sshd -->|"exec as ubuntu"| script
    script -->|"screen stop / relaunch"| mc

    classDef component fill:#EFF6FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    classDef process   fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,color:#111;
    classDef database  fill:#FAF5FF,stroke:#4F46E5,stroke-width:1px,color:#111;
    class jk,sshd,script component;
    class mc process;
    class hosts database;
    style ociVm fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#111;
    style jenkinsCtr fill:#EFF6FF,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style hostLayer fill:#EFF6FF,stroke:#2563EB,stroke-width:1px,stroke-dasharray:5 5,color:#111;
    style mcSession fill:#F0FDFA,stroke:#0D9488,stroke-width:1px,stroke-dasharray:5 5,color:#111;
```

`host.docker.internal` is resolved via `/etc/hosts` (injected by Docker's `extra_hosts` mechanism), not DNS. `nslookup host.docker.internal` inside a container returns NXDOMAIN — that is expected and does not affect SSH, which reads `/etc/hosts` first. The docker0 bridge gateway on this VM is `172.17.0.1`; if `host-gateway` mapping is ever unavailable, use `ubuntu@172.17.0.1` directly as a fallback.

Verified on the live VM (non-disruptive, no `mc` session touched): `nc -z host.docker.internal 22` from inside a throwaway `busybox` container succeeds; sshd returns `SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.16`.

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

In JCasC plugin version 1.55 and later, `rootUrl` is not a valid attribute under the `jenkins:` block. Placing it there produces:

```text
Invalid configuration elements for type: class jenkins.model.Jenkins : rootUrl.
```

The correct path is under `unclassified.location`:

```yaml
# Wrong (pre-1.55 syntax, causes startup failure):
jenkins:
  rootUrl: "https://ydjs-hub.me/"

# Correct (1.55+):
unclassified:
  location:
    url: "https://ydjs-hub.me/"
```

### JCasC inlined pipeline escaping

Jenkinsfile content inlined in `jenkins.yaml` passes through three layers: YAML block scalar, Job DSL `script('''...''')` single-quoted string, and Groovy `sh "..."`. Multi-line `sh """..."""` with a backslash line continuation (`\\\\` in the YAML, `\\` in the Groovy string, `\` to the shell) does not survive this chain. The shell receives a literal backslash-space rather than a continuation, so the host argument on the second line is treated as a separate bare word, `MC_HOST` expands to empty, and SSH reports "hostname contains invalid characters".

The fix is to place the entire `ssh` command on a single line:

```groovy
// Wrong (multi-line, breaks in JCasC-inlined context):
sh """
    ssh -o StrictHostKeyChecking=accept-new \\
        ${MC_HOST} '~/deploy/mc-deploy.sh --reboot'
"""

// Correct (single-line):
sh "ssh -o StrictHostKeyChecking=accept-new ${MC_HOST} '~/deploy/mc-deploy.sh --reboot'"
```

The standalone `jenkins/` Jenkinsfiles use the multi-line form for readability — they are never processed by Job DSL so the escaping is correct in that context.

### Deployment history

**refactor04-oci_scheduled_deploy** (commits before `3e325b9`) established the foundational host configuration: installed Docker 29.8.1 and Compose v5.5.1, provisioned 4 G swap, installed `mc-deploy.sh`, launched Jenkins and nginx using the stock `jenkins/jenkins:lts-jdk21` image, and confirmed the `--deploy`, `--reboot`, and rollback paths. Jenkins was configured manually through the setup wizard (admin user `jaehoonsong`, plugins via UI, jobs via UI, deploy credential pasted via UI). nginx reverse-proxied to `host.docker.internal:5000` (a website upstream that was not running).

Fixed during refactor04: `resolve_latest_tag` was rewritten after GitHub changed the release asset CDN URL to a signed blob that no longer carries the tag in its path. The fix parses the `/releases/latest` page redirect instead. Backup of the original: `~/deploy/mc-deploy.sh.bak.6_1`.

**refactor05-oci_jenkins_scripted_setup** replaced all manual Jenkins configuration with code. Changes made (commits `3e325b9`, `399ec84`, `c26009c`):

- `plugins.txt` — added `configuration-as-code` and `job-dsl` (7 plugins).
- `docker/Dockerfile` — new custom Jenkins image; bakes in plugins, JCasC YAML, and Groovy init script; skips the setup wizard.
- `docker/jenkins.yaml` — JCasC YAML: admin user via env var, Jenkins URL, `Deploy_Job` and `Reboot_Action` inlined.
- `docker/init.groovy.d/add-deploy-credential.groovy` — decodes `MC_DEPLOY_PRIVATE_KEY_B64` and registers `mc-oci-deploy-key` on startup.
- `docker/compose.yaml` — `image:` replaced with `build:` block; loopback port binding on 8080 removed; `env_file: .env` added.
- `docker/.env.example` — committed secrets template.
- `nginx/ydjs-hub.me.conf` — `proxy_pass` changed from `host.docker.internal:5000` to `jenkins:8080`; `proxy_redirect`, `proxy_read_timeout 90s`, and `X-Forwarded-Proto https` added.
- `scripts/rebuild-containers.sh` — new one-command rebuild script.
- `.gitignore` — `devops-oci/docker/.env` excluded; negation rules for `init.groovy.d/` added to override a conflicting `*.d` pattern.

Bugs found and fixed during the live rebuild:

- JCasC `rootUrl` placed under `jenkins:` instead of `unclassified.location` (fix: commit `399ec84`).
- Inlined `sh """..."""` multi-line continuation broke `MC_HOST` expansion (fix: commit `c26009c`; see the escaping note above).

After refactor05, the Jenkins admin identity changed from `jaehoonsong` (manual wizard) to `admin` (JCasC). The admin password is set via `JENKINS_ADMIN_PASSWORD` in `docker/.env` on the VM.

## Current Live State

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
# Then bring it back up from code:
~/devops-oci/scripts/rebuild-containers.sh
```

The `mc` screen session and the Minecraft server are fully independent of the Compose stack and are not affected by any `docker compose down/up`.
