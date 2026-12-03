# Implementation Plan: refactor06-containerized-tls

## Overview

Replace the hand-configured `nginx` Compose service and its host bind-mount of `/etc/letsencrypt` with the `nginx-proxy` + `acme-companion` container pair. All file edits are committed first; the VM rebuild runs only after every artifact is validated locally. The ordering mirrors the refactor05 pattern: author, validate, transfer, rebuild.

No cross-compilation is performed. The `nginxproxy/nginx-proxy` and `nginxproxy/acme-companion` images are multi-arch and pull the native `linux/arm64` layers on the OCI ARM A1 VM without a `--platform` flag.

---

## Tasks

- [x] 1. Update `devops-oci/docker/compose.yaml`
  - [x] 1.1 Remove the `nginx` service block entirely (image, container_name, restart, ports, volumes, extra_hosts).
  - [x] 1.2 Add the `nginx-proxy` service block:
    - `image: nginxproxy/nginx-proxy`
    - `container_name: nginx-proxy`
    - `restart: unless-stopped`
    - `ports: ["80:80", "443:443"]`
    - `volumes`: `/var/run/docker.sock:/tmp/docker.sock:ro`, `certs:/etc/nginx/certs`, `vhost:/etc/nginx/vhost.d`, `html:/usr/share/nginx/html`
    - _Requirements: 1.2, 1.3, 1.4_
  - [x] 1.3 Add the `acme-companion` service block:
    - `image: nginxproxy/acme-companion`
    - `container_name: acme-companion`
    - `restart: unless-stopped`
    - `volumes_from: [nginx-proxy]`
    - `volumes`: `/var/run/docker.sock:/var/run/docker.sock:ro`, `acme:/etc/acme.sh`
    - `environment.DEFAULT_EMAIL: manual20151276@gmail.com`
    - _Requirements: 1.5, 1.6, 1.7, 1.8, 1.9_
  - [x] 1.4 Add three environment variables to the `jenkins` service's `environment` block:
    - `VIRTUAL_HOST: ydjs-hub.me`
    - `VIRTUAL_PORT: "8080"`
    - `LETSENCRYPT_HOST: ydjs-hub.me`
    - Preserve all existing entries: `JAVA_OPTS`, `build`, `container_name`, `restart`, `env_file`, `volumes` (`jenkins_home`), and `extra_hosts` (`host.docker.internal:host-gateway`).
    - _Requirements: 2.1, 2.2_
  - [x] 1.5 Add the four new named volumes to the top-level `volumes` block: `certs`, `vhost`, `html`, `acme`. Preserve `jenkins_home`.
    - _Requirements: 3.1, 3.2_
  - [x] 1.6 Update the file header comment to reference refactor06 and describe the new three-service topology (nginx-proxy, acme-companion, jenkins).
  - _Requirements: 1.1 through 3.2, 8.1_

- [x] 2. Delete `devops-oci/nginx/ydjs-hub.me.conf`
  - Remove the file. The `nginx-proxy` container generates equivalent configuration from the `jenkins` container's `VIRTUAL_HOST` and `VIRTUAL_PORT` labels; the hand-written config is no longer mounted or needed.
  - _Requirements: 4.1, 4.2_

- [x] 3. Update `devops-oci/scripts/rebuild-containers.sh`
  - Add a comment block directly above the `docker compose down --volumes` line warning that this command wipes the `certs` named volume and that re-issuance occurs automatically on next startup. Include the volume-seeding command for operators who want to avoid rate-limit re-issuance:
    ```bash
    # WARNING: --volumes wipes all named volumes including certs (the TLS certificate
    # store written by acme-companion). After a full rebuild, acme-companion re-issues
    # the certificate automatically on first startup, but this takes a few minutes and
    # requires port 80 to be reachable. To avoid re-issuance against Let's Encrypt rate
    # limits, seed the certs volume first (run before this script):
    #   docker run --rm -v docker_certs:/dest -v /etc/letsencrypt:/src:ro \
    #     alpine sh -c "cp -a /src/. /dest/"
    # Then after bringing the stack up, reload nginx-proxy to pick up the seeded certs:
    #   docker compose -f "${COMPOSE_DIR}/compose.yaml" exec nginx-proxy nginx -s reload
    ```
  - Make no other changes to the script's logic, exit codes, or other comments.
  - _Requirements: 5.1, 5.2_

- [x] 4. Update `devops-oci/README.md`
  - [x] 4.1 Container Runtime Topology diagram:
    - Remove the `nginxCtr` subgraph (`nginx container`) and the `tlsCerts` database node (`Let's Encrypt certs :ro`).
    - Add two new subgraphs: `nginxProxyCtr` (`nginx-proxy container`) and `acmeCtr` (`acme-companion container`).
    - Add a `certs` named-volume node and connect it from both new containers.
    - Change the `nginx -->|proxy_pass http://jenkins:8080| jenkins` edge to `nginxProxy -->|VIRTUAL_HOST label routing| jenkins`.
    - Adjust classDef and style entries to cover the two new subgraphs.
    - _Requirements: 6.1_
  - [x] 4.2 Container Runtime Topology prose:
    - Replace all references to `nginx` service with `nginx-proxy` and `acme-companion`.
    - Update the two-container stack statement to three-container.
    - Update the DooD note: add a sentence that `nginx-proxy` and `acme-companion` do mount the Docker socket (for label discovery and cert management), but `jenkins` does not -- this is an intentional, narrowly scoped use of the socket distinct from giving Jenkins Docker management authority.
    - _Requirements: 6.2_
  - [x] 4.3 Rename the `### nginx container` subsection to `### nginx-proxy and acme-companion containers`:
    - Remove the `ydjs-hub.me.conf` component documentation.
    - Add documentation for `nginx-proxy` (label-driven auto-config, cert volume, socket path `/tmp/docker.sock`, port bindings).
    - Add documentation for `acme-companion` (`volumes_from` sharing, `acme` volume, socket path `/var/run/docker.sock`, `DEFAULT_EMAIL`, renewal loop).
    - _Requirements: 6.3_
  - [x] 4.4 Update the `compose.yaml` design decisions note in the `jenkins container` subsection:
    - Remove the note about no `ports:` on `jenkins` being the entry point for the hand-written `ydjs-hub.me.conf`.
    - Add notes on: the two new proxy services, `volumes_from` sharing, the socket mount path asymmetry (`/tmp/docker.sock` vs `/var/run/docker.sock`), the new named volumes, and removal of the hand-written conf mount.
    - _Requirements: 6.4_
  - [x] 4.5 Firewall and TLS setup runbook:
    - Remove the bare `sudo certbot --nginx` and `sudo certbot renew --dry-run` commands.
    - Add: (1) pre-migration step to disable host certbot timer and service; (2) optional volume-seeding procedure to avoid rate-limit re-issuance; (3) first-startup sequence (bring stack up, `acme-companion` issues cert automatically); (4) post-rebuild re-issuance note.
    - Update `docker exec nginx nginx -t` to `docker exec nginx-proxy nginx -t`.
    - Update `docker compose ... restart nginx` to `docker compose ... exec nginx-proxy nginx -s reload`.
    - _Requirements: 6.5_
  - [x] 4.6 Accessing Jenkins UI, Option A:
    - Replace the note "This requires ... and the Let's Encrypt certificate to be valid" with a note that the cert is auto-managed by `acme-companion` and will be valid after the first successful ACME issuance following stack startup.
    - _Requirements: 6.6_
  - [x] 4.7 Deployment history:
    - Append a `refactor06-containerized-tls` history entry summarizing the approach chosen (Approach 2, nginx-proxy + acme-companion) and the files changed.

- [x] 5. Update `devops-oci/TODO.md`
  - Prepend a resolved-status note at the top of the file recording that Approach 2 (nginx-proxy + acme-companion) was chosen and implemented in refactor06.
  - Mark the acceptance criteria checkboxes as completed.
  - _Requirements: 7.1_

- [x] 6. Local validation before VM deployment
  - Run `docker compose -f devops-oci/docker/compose.yaml config` to validate the Compose YAML syntax. Confirm no errors and that all five named volumes appear in the output.
  - Confirm `devops-oci/nginx/ydjs-hub.me.conf` is absent from git tracking (`git status` shows it as deleted).
  - Confirm `rebuild-containers.sh` still passes `shellcheck` (optional) and contains the new warning comment.
  - Verify `compose.yaml` has no reference to `image: nginx` (the removed service).

- [x] 7. Checkpoint -- review all committed artifacts before VM teardown
  - Confirm the following artifacts are committed and correct:
    - `compose.yaml`: three services (`nginx-proxy`, `acme-companion`, `jenkins`), five named volumes, jenkins routing labels present, no `image: nginx` service.
    - `ydjs-hub.me.conf`: deleted (shows as `D` in `git status`).
    - `rebuild-containers.sh`: warning comment present above `down --volumes`.
    - `README.md`: updated diagram, prose, subsection, runbook, and Option A note.
    - `TODO.md`: Approach 2 chosen and acceptance criteria marked.
  - **Do not proceed to task 8 until this checkpoint passes.**

- [x] 8. Pre-migration operator steps on the VM
  - Disable the host Certbot timer and service to prevent conflicts:
    ```bash
    sudo systemctl disable --now certbot.timer certbot.service
    ```
  - Optionally seed the `certs` Docker named volume from the existing live certificate to avoid re-issuance on first startup:
    ```bash
    docker run --rm \
      -v docker_certs:/dest \
      -v /etc/letsencrypt:/src:ro \
      alpine sh -c "cp -a /src/. /dest/"
    ```
    (Volume name prefix `docker_` comes from the Compose project name; verify with `docker volume ls` before running.)
  - Confirm port 80 is open in iptables (already open from refactor04; `ss -tulnp | grep ':80'` shows the current nginx or nginx-proxy listener).
  - _Requirements: 9.1, 9.2, 9.3_

- [x] 9. Transfer updated files to the OCI VM and run the rebuild
  - Copy all modified files under `devops-oci/` to their corresponding paths under `~/devops-oci/` on the VM.
  - Delete `~/devops-oci/nginx/ydjs-hub.me.conf` on the VM if it exists (the conf is no longer mounted; leaving it is harmless but may cause confusion).
  - Run `~/devops-oci/scripts/rebuild-containers.sh`.
  - Confirm the 30-second log tail shows Jenkins reaching the ready state.
  - _Requirements: all (integration smoke verification)_

- [x] 10. Post-rebuild smoke verification
  - Confirm `docker ps` shows all three containers (`nginx-proxy`, `acme-companion`, `jenkins`) with status `Up`.
  - Wait for `acme-companion` to complete the ACME issuance (typically under 2 minutes). Monitor with `docker logs acme-companion -f`.
  - Open `https://ydjs-hub.me/` in a browser. Confirm the Jenkins login page loads over HTTPS with a valid certificate issued by Let's Encrypt.
  - Log in and confirm `Deploy_Job` and `Reboot_Action` are present on the dashboard.
  - Trigger `Reboot_Action` manually. Confirm it exits 0 and the Minecraft server remains accessible on TCP 25565 and UDP 19132.
  - Run `docker exec nginx-proxy nginx -t` to confirm the generated nginx config is valid.
  - Confirm `screen -ls` on the VM still shows the `mc` session.
  - _Requirements: 8.1, 8.2, 10.1, 10.2_

---

## Notes

- Tasks 1-5 are all repository file edits and can be done offline; no VM access is needed until task 8.
- Task 7 (checkpoint) must pass before task 8. A broken `compose.yaml` will leave the entire stack down.
- The `jenkins_home` volume is destroyed by `docker compose down --volumes` during the rebuild. This is intentional. All Jenkins configuration is in code (JCasC, Groovy init script) and is restored automatically by the rebuild.
- The `certs` volume is also destroyed by `--volumes`. Seeding from the host (task 8, optional) avoids re-issuance. If not seeded, `acme-companion` re-issues automatically within a few minutes of first startup, provided port 80 is reachable.
- The `nginx` directory at `devops-oci/nginx/` will be empty after deleting `ydjs-hub.me.conf`. It can be removed or kept. Keeping the empty directory is harmless; removing it avoids confusion for future contributors.
- `www.ydjs-hub.me` coverage is out of scope for this refactor. If needed, add `VIRTUAL_HOST: ydjs-hub.me,www.ydjs-hub.me` and `LETSENCRYPT_HOST: ydjs-hub.me,www.ydjs-hub.me` to the `jenkins` environment block.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1", "2", "3", "4", "5"] },
    { "id": 1, "tasks": ["6"] },
    { "id": 2, "tasks": ["7"] },
    { "id": 3, "tasks": ["8"] },
    { "id": 4, "tasks": ["9"] },
    { "id": 5, "tasks": ["10"] }
  ]
}
```
