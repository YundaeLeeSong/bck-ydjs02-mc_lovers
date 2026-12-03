# Implementation Plan: refactor04-oci_scheduled_deploy

## Overview

This plan enhances the OCI deployment so the live Minecraft server is refreshed automatically once a day and can be rebooted from a Jenkins web UI, while the server stays a host-level `screen` session and two host-bound containers (Jenkins + nginx) run beside it. Work proceeds in a non-disruptive order: first author the committed artifacts under `devops-oci/` (deploy script, compose file, nginx site, Jenkins jobs), then provision the VM through the audited `deploy-exec_remote_cli` skill (swap, Docker, deploy key, containers), verify against the correctness properties without taking the live server down, and finally capture everything the operator must do in `devops-oci/FEEDBACK.md`.

Every VM interaction is dispatched via `uv run .kiro/skills/deploy-exec_remote_cli/scripts/helper.py ssh_remote_exec -f "vm-oci-arm-a1-ubuntu@150.136.126.93" -c "<cmd>"`, which appends an audit record under `logs/remote/` (Req 9.4). The live server (`screen -dmS mc`, ports 25565/19132) must remain reachable throughout setup (Req 8).

## Tasks

- [x] 1. Author the host deploy script `devops-oci/scripts/mc-deploy.sh`
  - [x] 1.1 Implement the `--deploy` path
    - Create `devops-oci/scripts/mc-deploy.sh` with `set -euo pipefail`, the constants from the design (`SESSION=mc`, `BUNDLE=~/mc-lovers`, `PREV=~/mc-lovers.prev`, `ARCHIVE=~/mc-lovers-ubuntu-arm64.tar.gz`, `TAG_MARKER=~/.mc-lovers-deployed-tag`, `LATEST_URL`, `TCP_PORT=25565`, `UDP_PORT=19132`, `READY_TIMEOUT=120`).
    - Resolve the latest release tag by following the `releases/latest` redirect; compare to `TAG_MARKER` and exit 0 with a "no change" message when equal (idempotency), leaving the server running.
    - Download to `"$ARCHIVE.tmp"` with `curl -fL --retry 3`; validate with `tar -tzf` and assert the archive contains `mc-lovers/bin/mc-lovers` before touching the live bundle; extract to `~/mc-lovers.new`.
    - Graceful stop: `screen -S mc -X stuff "stop\r"`, wait for the java child to exit within a bounded timeout, fall back to killing the java child by PID then `screen -X -S mc quit`.
    - Swap bundles keeping `PREV` for rollback; relaunch with `cd ~ && screen -dmS mc ./mc-lovers/bin/mc-lovers` (cwd `/home/ubuntu` preserved).
    - Readiness poll within `READY_TIMEOUT`: TCP connect to 25565 AND `ss -uln | grep -q ':19132'`; on success update `TAG_MARKER`, drop `PREV`, exit 0.
    - _Requirements: 1.2, 1.3, 1.4, 1.5, 1.6, 2.1, 2.2, 2.3, 2.5_

  - [x] 1.2 Implement the `--reboot` path and rollback
    - Add a `--reboot` mode that runs only the graceful-stop + relaunch + readiness steps from the current bundle (no download/extract), preserving `mc` and `-Xmx1024M`, exiting non-zero if the server does not return on 25565/19132.
    - Implement rollback used by both paths: on readiness failure of a new bundle, stop the failed server, restore `PREV` to `BUNDLE`, relaunch and verify the previous bundle, then exit non-zero; ensure every termination leaves a running server in `mc`.
    - Route errors (download/HTTP failure, bad archive) to keep the current bundle and leave the running server undisturbed, exiting non-zero.
    - _Requirements: 2.3, 2.4, 2.6, 3.2, 3.3, 3.4, 3.5_

- [x] 2. Author the container and website artifacts under `devops-oci/`
  - [x] 2.1 Write `devops-oci/docker/compose.yaml`
    - Define the `jenkins` service (`jenkins/jenkins:lts-jdk21`, `jenkins_home` volume, `--add-host host.docker.internal:host-gateway` via `extra_hosts`, `JAVA_OPTS=-Duser.timezone=UTC`, UI bound to `127.0.0.1:8080`, `restart: unless-stopped`) and the `nginx` service (`nginx`, `80:80` + `443:443`, `/etc/letsencrypt` mounted read-only, the site config mounted, `extra_hosts` host-gateway, `restart: unless-stopped`).
    - Do not publish the Jenkins agent port; do not publish or proxy 25565/19132 from either container.
    - _Requirements: 4.1, 4.2, 4.5, 5.1, 5.2, 5.3, 5.5_

  - [x] 2.2 Write `devops-oci/nginx/ydjs-hub.me.conf`
    - Adapt the existing host `default` site: keep `server_name ydjs-hub.me www.ydjs-hub.me`, the 80->443 redirect, and the TLS cert paths under `/etc/letsencrypt/live/ydjs-hub.me/`.
    - Change the upstream to `proxy_pass http://host.docker.internal:5000;` (container loopback would not reach the host), preserving the `proxy_set_header` lines.
    - _Requirements: 5.3, 5.4, 5.6_

  - [x] 2.3 Write `devops-oci/jenkins/` job definitions and plugins
    - Add a `Jenkinsfile` (or job config) with two thin jobs: a scheduled Deploy_Job (`triggers { cron('0 0 * * *') }`, UTC) running `ssh ubuntu@host.docker.internal '~/deploy/mc-deploy.sh --deploy'`, and a manually triggered Reboot_Action running the same over SSH with `--reboot`, both using the SSH deploy credential.
    - Add `plugins.txt` listing the required plugins (ssh credentials/ssh-agent, workflow-aggregator, timestamper).
    - _Requirements: 1.1, 3.1, 4.3_

  - [x] 2.4 Write `devops-oci/scripts/provision.sh` and `devops-oci/README.md`
    - Provision helper: install Docker Engine + Compose from the official apt repo (arm64), add `ubuntu` to the `docker` group, create `/swapfile` (4G, `mkswap`/`swapon`, `/etc/fstab` persistence, `vm.swappiness=10`), and create `~/deploy/`; each step guarded so re-runs are safe and the running server is never touched.
    - README mirrors `devops-aws/` layout describing host-vs-container topology and how the pieces connect.
    - _Requirements: 6.1, 6.2, 7.1, 7.2, 8.1_

- [x] 3. Checkpoint - Review committed artifacts before touching the VM
  - Confirm the artifacts are internally consistent (script flags match Jenkins jobs, compose references the nginx conf path, no secrets committed). Ask the user if questions arise.

- [x] 4. Provision the VM base (non-disruptive) via the audited skill
  - [x] 4.1 Provision swap
    - Run the swap steps against the VM; verify `swapon --show` is non-empty and `/etc/fstab` has the persistent entry, without stopping the server.
    - _Requirements: 7.1, 7.2, 8.1_

  - [x] 4.2 Install Docker Engine and Compose
    - Install Docker + Compose on the VM (arm64), add `ubuntu` to the `docker` group, and verify `sudo docker run --rm hello-world` exits 0. If install fails, stop non-zero and leave the server untouched.
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 8.1_

  - [x] 4.3 Install the deploy script and confirm the live server is untouched
    - Copy `mc-deploy.sh` to `~/deploy/mc-deploy.sh` on the VM, make it executable, and confirm the `mc` session and ports 25565/19132 are still up after base provisioning.
    - _Requirements: 8.1, 8.3_

- [x] 5. Configure host-bound access and launch containers
  - [x] 5.1 Establish the SSH-back-to-host deploy path
    - Document generating the dedicated deploy keypair, installing the public key into `~ubuntu/.ssh/authorized_keys` (optionally restricted with `command=`/`from=`), and verify `ssh ubuntu@host.docker.internal` works from inside a container context (host-gateway reachable, port 22 open). Treat the private key as a secret provided as a Jenkins credential, never committed.
    - _Requirements: 4.1, 4.3_

  - [x] 5.2 Free host ports 80/443 and launch containers
    - `systemctl disable --now nginx` (and mask) on the host to free 80/443, then `docker compose up -d` to launch Jenkins + nginx; confirm both containers are running and bound as designed.
    - _Requirements: 4.5, 5.2, 5.6, 6.3_

- [x] 6. Verify correctness against the live VM
  - [x] 6.1 Verify safe-deploy behavior end to end
    - Run `~/deploy/mc-deploy.sh --deploy` on the VM and confirm the server is reachable on 25565 (TCP) and 19132 (UDP listener) after it; run it a second time and confirm it reports "no change" with no restart.
    - _Requirements: 1.6, 2.2, 2.5_

  - [x] 6.2 Verify manual reboot behavior
    - Run `~/deploy/mc-deploy.sh --reboot` (the same action the Jenkins button invokes) and confirm the server returns on 25565/19132; confirm the session name `mc` and heap are preserved.
    - _Requirements: 3.2, 3.3, 3.5_

  - [x] 6.3 Property test - Server always up
    - **Property 1: Server always up**
    - **Validates: Requirements 2.6, 3.2, 8.3**
    - After deploy and reboot runs, assert exactly one `mc` screen session is running and the server is reachable on 25565/19132; assert a run never leaves the server down.

  - [x] 6.4 Property test - Rollback preserves availability
    - **Property 4: Rollback preserves availability**
    - **Validates: Requirements 2.4, 2.6**
    - Stage a deliberately bad bundle (or force a readiness failure), run `--deploy`, and assert the previous bundle is restored and left running while the run exits non-zero.

  - [x] 6.5 Property test - Topology invariant
    - **Property 5: Topology invariant**
    - **Validates: Requirements 4.4, 4.5**
    - Assert `docker ps` shows exactly the Jenkins and nginx containers and `screen -ls` shows exactly one `mc` session, and that no Minecraft server runs inside a container.

  - [x] 6.6 Property test - nginx isolation and website hosting
    - **Property 8: nginx isolation**
    - **Validates: Requirements 5.2, 5.5**
    - Assert the nginx container binds 80/443 and serves TLS from the mounted certs, and neither container binds or proxies 25565/19132; record upstream reachability if `:5000` is down.

- [x] 7. Produce operator documentation `devops-oci/FEEDBACK.md`
  - Write `devops-oci/FEEDBACK.md` describing the commands and changes executed on the VM (swap, Docker, deploy script, container launch, host nginx disable) and listing the manual operator actions: docker-group re-login, install the deploy public key, retrieve the Jenkins `initialAdminPassword` and finish setup, create/import the two jobs and confirm the `0 0 * * *` UTC cron, disable host nginx, ensure the `:5000` upstream runs, confirm DNS and OCI security-list for 80/443, and the swap fallback if provisioning was skipped. Note any step that would require stopping the server rather than doing it implicitly.
  - _Requirements: 5.7, 7.3, 8.4, 9.1, 9.2, 9.3, 9.4_

- [x] 8. Final checkpoint - Ensure all verification passes
  - Ensure the property checks pass and the live server is up; ask the user if questions arise.

## Notes

- All VM commands run through the `deploy-exec_remote_cli` skill so each interaction is audited to `logs/remote/` (Req 9.4).
- The order is deliberately non-disruptive: base provisioning (swap, Docker) and script install do not touch the `mc` session; the only host change that frees ports is disabling the already-inactive host nginx (Req 8).
- Secrets (the SSH deploy private key, Jenkins admin) are never committed; they are provided on the VM / in the Jenkins credential store per the design.
- Property tasks reference the design's correctness properties and are verified as structural checks against the live VM, consistent with the `feature` spec type.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "2.2", "2.3", "2.4"] },
    { "id": 1, "tasks": ["1.2", "2.1"] },
    { "id": 2, "tasks": ["3"] },
    { "id": 3, "tasks": ["4.1", "4.2"] },
    { "id": 4, "tasks": ["4.3"] },
    { "id": 5, "tasks": ["5.1", "5.2"] },
    { "id": 6, "tasks": ["6.1", "6.2"] },
    { "id": 7, "tasks": ["6.3", "6.4", "6.5", "6.6"] },
    { "id": 8, "tasks": ["7"] },
    { "id": 9, "tasks": ["8"] }
  ]
}
```
