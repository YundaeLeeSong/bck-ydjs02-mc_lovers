# Design Document

## Overview

This design enhances the OCI deployment of the mc-lovers Minecraft server so that keeping the live server current is automatic and operator-friendly, without changing the host-level runtime model. It introduces two host-bound Docker containers (Jenkins and nginx) alongside the existing host-level `screen` session `mc`, provisions Docker and swap on the ARM VM, and produces operator documentation at `devops-oci/FEEDBACK.md`.

The central design decision is the **host-binding mechanism**: because the deploy target (the `mc` screen session) is a host user process owned by `ubuntu` and is explicitly not containerized, the Jenkins container drives it via **SSH-back-to-host** using a dedicated deploy key, not via the Docker socket / Docker-outside-of-Docker (DooD) pattern from `devops-aws/`. The DooD pattern applies when Jenkins manages sibling containers; here the target is a host process, so DooD does not apply. This is stated explicitly as reference-only.

All deploy and reboot logic lives in a single host-side script (`~/deploy/mc-deploy.sh`). Jenkins jobs stay thin: they SSH to the host and invoke that script with a flag. This keeps the automation logic testable on the host independently of Jenkins and avoids duplicating stop/rollback logic across the scheduled and manual jobs.

Requirements traceability: this design satisfies Requirements 1-9 in `requirements.md`; each component below cites the requirements it fulfills.

## Architecture

```mermaid
flowchart TB
    subgraph VMHost["OCI ARM A1 VM host (Ubuntu 24.04, ubuntu user, TZ=UTC)"]
        subgraph Screen["screen session mc (host process, cwd=/home/ubuntu)"]
            MC["java Purpur 1.21.4 -Xmx1024M<br/>TCP 25565 (Java) / UDP 19132 (Bedrock)"]
        end
        Script["~/deploy/mc-deploy.sh<br/>(--deploy | --reboot)"]
        Web["Website upstream<br/>127.0.0.1:5000 (currently stopped)"]
        Certs["/etc/letsencrypt/live/ydjs-hub.me/<br/>fullchain.pem + privkey.pem"]
        Docker["Docker Engine + Compose"]
        SSHD["sshd 0.0.0.0:22"]

        subgraph Jenkins["Jenkins container (host-bound)"]
            JJob["Deploy_Job (cron 0 0 * * * UTC)<br/>Reboot_Action (manual button)"]
        end
        subgraph Nginx["nginx container (host-bound)"]
            NConf["site: ydjs-hub.me<br/>443/80"]
        end
    end

    JJob -- "ssh ubuntu@host.docker.internal<br/>mc-deploy.sh" --> SSHD
    SSHD --> Script
    Script -- "screen -S mc -X stuff 'stop\\r'<br/>then relaunch" --> Screen
    Script -- "download latest release" --> GH["github.com/.../releases/latest/download/<br/>mc-lovers-ubuntu-arm64.tar.gz"]
    Nginx -- "80/443 host ports" --> Internet["ydjs-hub.me clients"]
    Nginx -- "proxy_pass host.docker.internal:5000" --> Web
    Nginx -- "mount ro" --> Certs

    Players["Java + Bedrock players"] -- "25565 / 19132" --> MC
```

What is host vs container:

- **Host process**: the Minecraft server (`screen` session `mc`), the deploy script, the `:5000` website upstream, the TLS certs, sshd, Docker Engine.
- **Containers (host-bound, not nested)**: Jenkins and nginx. Neither runs a nested Docker daemon; neither containerizes the Minecraft server (Req 4.2, Req 4.4).
- **Steady-state invariant**: exactly two host-bound containers plus exactly one `mc` screen session (Req 4.5).

### Host-binding path (Jenkins container to host)

The Jenkins container reaches the host over SSH. The host address is `host.docker.internal`, mapped to the host gateway via `--add-host host.docker.internal:host-gateway` (Docker on Linux resolves this to the bridge gateway, typically `172.17.0.1`). sshd already listens on `0.0.0.0:22` (confirmed live), so no sshd change is needed. Fallback if `host-gateway` is unavailable: the fixed docker0 gateway `172.17.0.1`.

Authentication uses a dedicated SSH keypair used only for deploy (Req 4.3):

- Private key: stored as a Jenkins credential (SSH Username with private key), never baked into the image, never committed.
- Public key: appended to `~ubuntu/.ssh/authorized_keys` on the host (a manual operator step, Req 9.3).

This mirrors the existing operational model (the repo already reaches this VM over SSH via the `deploy-exec_remote_cli` skill) and is the minimal robust way for a container to manipulate a host user's `screen` session.

## Components and Interfaces

### 1. Host deploy script `~/deploy/mc-deploy.sh` (single source of truth)

This is the only place deploy/reboot logic lives (Req 1, Req 2, Req 3). Jenkins calls it over SSH with `--deploy` or `--reboot`. It runs as the `ubuntu` user with `cd ~` so that the relative launch (`./mc-lovers/bin/mc-lovers`) and runtime directories resolve exactly as they do today (the live session's cwd is `/home/ubuntu`, confirmed).

Constants (match live conventions, Req 1.5, Req 8.2):

- `SESSION=mc`, `HOME_DIR=/home/ubuntu`
- `BUNDLE=~/mc-lovers`, `PREV=~/mc-lovers.prev`, `ARCHIVE=~/mc-lovers-ubuntu-arm64.tar.gz`
- `TAG_MARKER=~/.mc-lovers-deployed-tag`
- `LATEST_URL=https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz`
- Heap unchanged: the bundle launcher already applies `-Xms1024M -Xmx1024M`; the script does not alter it (Req 1.5, Req 3.5).
- Ports: `TCP_PORT=25565`, `UDP_PORT=19132`; verification window `READY_TIMEOUT=120s`, poll interval `5s`.

#### `--deploy` algorithm (Req 1, Req 2)

1. **Resolve current + latest version** (idempotency, Req 2.5). Read the deployed tag from `TAG_MARKER`. Resolve the latest release tag by following the `releases/latest` redirect (`curl -sI -o /dev/null -w '%{redirect_url}'` on the latest URL, or the GitHub releases API) to obtain the resolved tag. If the resolved latest tag equals the marker, log "no change" and exit 0 without stopping the server (Req 2.5, Req 2.6).
2. **Download to a temp path** (Req 1.2). `curl -fL --retry 3 -o "$ARCHIVE.tmp" "$LATEST_URL"`. `-f` fails on HTTP errors; `--retry` guards transient failures.
3. **Validate archive integrity before touching the live bundle** (Req 2.3). `tar -tzf "$ARCHIVE.tmp" >/dev/null` must succeed and the listing must contain `mc-lovers/bin/mc-lovers`. On failure: delete the temp file, leave the running server untouched, exit non-zero (Req 2.3, Req 2.6).
4. **Extract to a staging dir** (`~/mc-lovers.new`) and confirm `~/mc-lovers.new/mc-lovers/bin/mc-lovers` exists and is executable (Req 1.3).
5. **Graceful stop of the live server** (Req 2.1). `screen -S mc -X stuff "stop$(printf '\r')"` to send the console `stop` command; then wait for the java child to exit, polling up to a bounded timeout. If it does not exit, fall back to terminating the java child by PID, then quit the screen session (`screen -X -S mc quit`). This avoids orphaning the java child (Req 2.1).
6. **Swap in the new bundle**. `mv "$BUNDLE" "$PREV"` (keep the previous bundle for rollback, Req 2.4), then `mv ~/mc-lovers.new/mc-lovers "$BUNDLE"`.
7. **Relaunch** (Req 1.4). `cd ~ && screen -dmS mc ./mc-lovers/bin/mc-lovers` (cwd `/home/ubuntu` preserved so runtime dirs `~/mclovers-server/` and `~/mclovers-resources/` are used as before, Req 1.5).
8. **Readiness verification** (Req 2.2). Poll until both are true within `READY_TIMEOUT`: TCP connect to `127.0.0.1:25565` succeeds (`bash -c 'exec 3<>/dev/tcp/127.0.0.1/25565'` or `nc -z`), and the host shows a UDP listener on 19132 (`ss -uln | grep -q ':19132'`). UDP has no connection handshake, so a bound-socket check is the correct liveness signal; this nuance is intentional.
9. **On readiness success**: update `TAG_MARKER` with the deployed tag, remove `$PREV`, promote `$ARCHIVE.tmp` to `$ARCHIVE`, exit 0 (Req 1.6).
10. **On readiness failure**: **roll back** (Req 2.4). Stop/kill the failed server, `rm -rf "$BUNDLE"`, `mv "$PREV" "$BUNDLE"`, relaunch from the previous bundle, verify it comes up, then exit non-zero with an error indication. The server is never left down (Req 2.6).

#### `--reboot` algorithm (Req 3)

Same stop + relaunch path as steps 5, 7, 8 above, from the current bundle, with no download or extract (Req 3.2). Preserves session name `mc` and heap (Req 3.5). Verifies 25565/19132 (Req 3.3) and exits non-zero if the server does not come back (Req 3.4). It does not modify `TAG_MARKER`.

### 2. Jenkins jobs (thin) and container

Two jobs, both minimal wrappers that SSH to the host and run the script (Req 1, Req 3, Req 4):

- **Deploy_Job**: scheduled trigger `0 0 * * *` with Jenkins timezone pinned to UTC, running `ssh ubuntu@host.docker.internal '~/deploy/mc-deploy.sh --deploy'` (Req 1.1). Jenkins cron granularity is one minute; "00:00 UTC daily" is the contract (second-level precision is not meaningful and not required).
- **Reboot_Action**: a manually triggered job (a button in the web UI), running `ssh ubuntu@host.docker.internal '~/deploy/mc-deploy.sh --reboot'` (Req 3.1). An authenticated operator triggers it.

Container definition (Req 4, Req 6):

- Image: `jenkins/jenkins:lts-jdk21` (multi-arch, arm64-compatible).
- `--add-host host.docker.internal:host-gateway` for the SSH-back path.
- Volume `jenkins_home:/var/jenkins_home` for persistence.
- SSH deploy private key injected as a Jenkins credential (not in the image, not committed).
- Timezone: `JAVA_OPTS=-Duser.timezone=UTC` so the cron evaluates in UTC (Req 1.1); the job cron is also authored in UTC.
- Web UI on `8080`. Exposure is restricted: bind to the host loopback (`127.0.0.1:8080:8080`) or place it behind the nginx site / an SSH tunnel, and rely on OCI security-list rules. Recommendation and manual confirmation captured in FEEDBACK.md (Req 4, Req 9.3). The Jenkins agent port `50000` is not published (single-node, no external agents).
- `restart: unless-stopped`.

### 3. nginx container

Serves the `ydjs-hub.me` website over HTTPS (Req 5), unrelated to Minecraft traffic (Req 5.5).

- Image: `nginx` (multi-arch, arm64).
- Publishes host ports `80:80` and `443:443` (Req 5.2).
- Mounts `/etc/letsencrypt` read-only to reuse existing certs (Req 5.3); no new cert issuance.
- `--add-host host.docker.internal:host-gateway`.
- Site config adapted from the existing host `default` site with one required change: **`proxy_pass` must target the host gateway, not container loopback.** Inside the container, `127.0.0.1:5000` is the container's own loopback, so the existing host config's `proxy_pass http://127.0.0.1:5000` must become `proxy_pass http://host.docker.internal:5000` (fallback `http://172.17.0.1:5000`). This is the single substantive edit versus the host config (Req 5.4).
- Does not publish or proxy 25565/19132 (Req 5.5).
- `restart: unless-stopped`.

Before this container binds 80/443, the host nginx service must be disabled/masked so the ports are free (Req 5.6). The host nginx is currently inactive, so this is low-risk; the design still requires an explicit `systemctl disable --now nginx` (and `mask` to prevent accidental restart) as a documented step.

Because the `:5000` upstream is currently stopped (confirmed: nothing listening on `:5000`, `:80`, `:443`), the site will return a bad-gateway until that app runs. This is flagged in FEEDBACK.md (Req 5.7); provisioning that app is out of scope.

### 4. Compose orchestration

`compose.yaml` defines both containers with the host-bound settings above and `restart: unless-stopped`. Rationale for Compose over ad-hoc `docker run`: declarative, reviewable, and mirrors the `devops-aws/` compose-based approach. The compose file is committed under `devops-oci/docker/`; secrets (the deploy key, Jenkins admin) are not in it.

### 5. Swap provisioning (Req 7)

The VM has 11 GiB RAM and no swap; adding the Jenkins JVM next to the Minecraft JVM raises OOM-killer risk that could kill the server. Provision a swap file as an emergency margin, not routine paging:

- Create a `4G` swap file at `/swapfile` (sized as a safety margin against transient spikes on an 11 GiB box; `2G` is an acceptable minimum). `fallocate -l 4G /swapfile`, `chmod 600`, `mkswap`, `swapon` (Req 7.1).
- Persist via an `/etc/fstab` entry (Req 7.2).
- Set `vm.swappiness=10` via `/etc/sysctl.d/` so swap is used only under pressure, keeping both JVMs in RAM in normal operation.
- If swap cannot be provisioned, FEEDBACK.md records the risk and the recommended config as a required manual action (Req 7.3).

### 6. Docker + Compose install (Req 6)

- Install Docker Engine + Compose plugin from Docker's official apt repository for Ubuntu 24.04 arm64 (Req 6.1).
- Add `ubuntu` to the `docker` group (Req 6.2). Group membership takes effect on next login; the design notes this and the operator re-login requirement in FEEDBACK.md.
- Verify with `docker run --rm hello-world` before launching the two containers (Req 6.3).
- If install fails, stop with a non-zero status without disturbing the running server (Req 6.4). Docker install does not touch the `mc` session, so the live server is unaffected (Req 8.1).

## Data Models

This is an infrastructure design, so the "data models" are the configuration and state artifacts the system reads and writes rather than in-memory types.

| Artifact | Location | Committed? | Purpose |
| --- | --- | --- | --- |
| `mc-deploy.sh` | repo `devops-oci/scripts/`; deployed to VM `~/deploy/` | Yes (script), no (VM copy) | Deploy/reboot logic (Req 1-3) |
| `compose.yaml` | repo `devops-oci/docker/` | Yes | Orchestrates both containers (Req 4, 5) |
| nginx site conf | repo `devops-oci/nginx/ydjs-hub.me.conf` | Yes | Adapted site with host-gateway upstream (Req 5) |
| Jenkins job defs | repo `devops-oci/jenkins/` (Jenkinsfile / job config + plugins list) | Yes | Deploy + Reboot jobs (Req 1, 3) |
| Deploy SSH private key | Jenkins credential store | No (secret) | Host-bound auth (Req 4.3) |
| Deploy SSH public key | VM `~ubuntu/.ssh/authorized_keys` | No | Host-bound auth (Req 4.3) |
| `TAG_MARKER` | VM `~/.mc-lovers-deployed-tag` | No (VM state) | Idempotency (Req 2.5) |
| `JENKINS_HOME` volume | VM Docker volume | No (VM state) | Jenkins persistence |
| swap `/swapfile` + fstab | VM | No (VM state) | OOM margin (Req 7) |
| `FEEDBACK.md` | repo `devops-oci/FEEDBACK.md` | Yes | Operator doc (Req 9) |

## Repository Layout (`devops-oci/`)

Mirrors the `devops-aws/` structure so both clouds read the same way:

```
devops-oci/
  README.md                      # architecture overview + how the pieces connect
  FEEDBACK.md                    # what was executed on the VM + manual operator actions (Req 9)
  docker/
    compose.yaml                 # Jenkins + nginx, host-bound, restart: unless-stopped
  jenkins/
    Jenkinsfile                  # or job-config; Deploy_Job + Reboot_Action (thin SSH wrappers)
    plugins.txt                  # ssh-agent / ssh credentials, workflow-aggregator, timestamper
  nginx/
    ydjs-hub.me.conf             # adapted site: proxy_pass -> host.docker.internal:5000
  scripts/
    mc-deploy.sh                 # host deploy/reboot script (single source of truth)
    provision.sh                 # optional: docker install + swap + directory setup helper
```

Committed vs generated-on-VM: scripts and configs are committed; runtime state (JENKINS_HOME volume, `TAG_MARKER`, swap file, installed key) is generated on the VM. No secrets are committed (mirrors the `devops-aws/` placeholder-secrets note).

## Error Handling

| Condition | Handling | Requirement |
| --- | --- | --- |
| Latest tag == deployed tag | Skip restart, exit 0, "no change" | 2.5, 2.6 |
| Download fails / HTTP error | Keep current bundle, server untouched, exit non-zero | 2.3, 2.6 |
| Archive truncated / not a tar / missing `bin/mc-lovers` | Delete temp, server untouched, exit non-zero | 2.3, 2.6 |
| Graceful `stop` times out | Kill java child by PID, then `screen -X quit`; proceed | 2.1 |
| New server not reachable on 25565/19132 within window | Restore `mc-lovers.prev`, relaunch previous, verify, exit non-zero | 2.4, 2.6 |
| Reboot fails to bring server back | Exit non-zero with error | 3.4 |
| Any deploy termination | A server is always running in `mc` | 2.6 |
| Docker install fails | Stop non-zero; live server untouched | 6.4, 8.1 |
| Setup would require stopping the server | Surface in FEEDBACK.md, do not stop implicitly | 8.4 |

## Security Considerations

- Dedicated SSH deploy key, scoped to deploy only, stored as a Jenkins credential and never committed (Req 4.3). Public key installed into `authorized_keys` as a documented manual step (Req 9.3). Consider restricting the key in `authorized_keys` with `command=`/`from=` options to the deploy script only.
- Jenkins initial admin password (`/var/jenkins_home/secrets/initialAdminPassword`) retrieval is a manual step (Req 9.3); complete the setup wizard and set a strong admin password.
- Restrict Jenkins UI exposure (loopback bind + tunnel, or behind nginx + auth, plus OCI security list). Documented in FEEDBACK.md.
- TLS certs mounted read-only; no issuance, no private-key copies in the repo (Req 5.3).
- No secrets committed; mirror the `devops-aws/` placeholder convention for any example values.
- Treat downloaded release archives as untrusted until integrity-validated (`tar -tzf` + expected member) before they replace the live bundle.

## Correctness Properties

These properties must hold for the deployment to be considered correct. Each is verified as a structural check against the live VM (see Testing Strategy).

### Property 1: Server always up

After any `--deploy` or `--reboot` run terminates, for any reason, exactly one `mc` screen session is running a reachable Minecraft server.

**Validates: Requirements 2.6, 3.2, 8.3**

### Property 2: Reachability defines success

A run reports success only if the server is reachable on TCP 25565 and a UDP listener exists on 19132.

**Validates: Requirements 2.2, 3.3**

### Property 3: Idempotency

Running `--deploy` when the latest release already matches the deployed tag causes no restart and no bundle change.

**Validates: Requirements 2.5**

### Property 4: Rollback preserves availability

If a new bundle fails readiness, the previous bundle is restored and left running, and the run exits non-zero.

**Validates: Requirements 2.4, 2.6**

### Property 5: Topology invariant

In steady state the VM runs exactly two host-bound containers (Jenkins, nginx) and exactly one host `mc` screen session; the Minecraft server is never inside a container.

**Validates: Requirements 4.4, 4.5**

### Property 6: No orphaned child

A graceful stop terminates the java child of the prior session; no stale java process from a prior session survives a restart.

**Validates: Requirements 2.1**

### Property 7: Convention preservation

Across deploy, reboot, and setup, the session name `mc`, the `-Xmx1024M` heap, and the `~/mclovers-server/` + `~/mclovers-resources/` runtime dirs are unchanged.

**Validates: Requirements 1.5, 3.5, 8.2**

### Property 8: nginx isolation

The nginx container binds 80/443 and serves the site, and never binds or proxies 25565/19132.

**Validates: Requirements 5.2, 5.5**

## Testing Strategy

All verification runs against the VM through the `deploy-exec_remote_cli` skill, which audits every interaction to `logs/remote/` (Req 9.4). Since the spec type is `feature`, property-style checks are expressed as structural verification steps run on the VM.

| Check | Method | Requirement |
| --- | --- | --- |
| Docker healthy | `docker run --rm hello-world` exit 0 | 6.3 |
| Topology invariant | `docker ps` shows exactly 2 containers AND `screen -ls` shows exactly one `mc` | 4.5 |
| Server reachable after deploy | TCP connect 25565 + `ss -uln` shows 19132, within window | 2.2, 8.3 |
| Idempotency | Run `--deploy` twice; second run reports "no change", no restart | 2.5 |
| Rollback safety | Simulate a bad bundle; assert previous bundle restored and server running | 2.4, 2.6 |
| Graceful stop, no orphan | After stop, assert no stale java child from the prior session | 2.1 |
| Schedule | Jenkins job cron is `0 0 * * *` and Jenkins TZ is UTC | 1.1 |
| Manual reboot | Trigger Reboot_Action; server returns on 25565/19132 | 3.2, 3.3 |
| nginx serves site | `curl -k https://127.0.0.1` from host resolves TLS from mounted certs; upstream reachability noted if `:5000` down | 5.1, 5.3, 5.7 |
| Host nginx freed ports | `systemctl is-enabled nginx` is masked/disabled; container binds 80/443 | 5.6 |
| Swap present + persistent | `swapon --show` non-empty; `/etc/fstab` has the entry | 7.1, 7.2 |
| Non-disruption during setup | Server stays reachable on 25565/19132 across Docker install + container launch | 8.1, 8.3 |

## Non-Goals / Out of Scope

- Containerizing the Minecraft server (it stays a host `screen` process, Req 4.4).
- Provisioning or containerizing the `:5000` website upstream app (only proxied; flagged if down, Req 5.7).
- Changing Minecraft networking/firewall (OCI security list + iptables already allow 25565/19132; confirmed live).
- Changing the JVM heap (`-Xmx1024M`) or the session name `mc` (Req 1.5, Req 8.2).
- TLS certificate issuance or renewal changes (reuse existing Let's Encrypt certs; renewal remains the host's existing certbot responsibility).

## Manual Operator Actions Preview (to be detailed in `FEEDBACK.md`)

1. Re-login (or `newgrp docker`) after the `ubuntu` user is added to the `docker` group (Req 6.2).
2. Generate the deploy keypair; install the public key into `~ubuntu/.ssh/authorized_keys`; add the private key as a Jenkins credential (Req 4.3, Req 9.3).
3. Retrieve the Jenkins `initialAdminPassword`, complete the setup wizard, set a strong admin password (Req 9.3).
4. Create the two jobs (or import the committed Jenkinsfile) and confirm the Deploy_Job cron is `0 0 * * *` in UTC.
5. `systemctl disable --now nginx` (and `mask`) on the host to free 80/443 before starting the nginx container (Req 5.6).
6. Ensure the `:5000` website upstream is running if the site should serve content (Req 5.7).
7. Confirm DNS for `ydjs-hub.me` / `www.ydjs-hub.me` points to this VM, and OCI security-list rules allow 80/443 if the site is public.
8. Confirm swap is present and persistent, or apply the recommended swap config manually if provisioning was skipped (Req 7.3).
