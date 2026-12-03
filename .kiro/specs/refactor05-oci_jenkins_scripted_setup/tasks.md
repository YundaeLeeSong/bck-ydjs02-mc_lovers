# Implementation Plan: refactor05-oci_jenkins_scripted_setup

## Overview

Author all new and updated committed artifacts in order, validate each one locally (syntax checks, compose config validation), and run the VM teardown/rebuild only after every artifact is reviewed and committed. The ordering ensures the VM is never left in a broken state: all files are staged in the repository first, then the single rebuild command on the VM picks them up together.

No cross-compilation is performed. The Docker build runs natively on the arm64 OCI VM.

---

## Tasks

- [x] 1. Update `devops-oci/jenkins/plugins.txt`
  - Add `configuration-as-code` to the plugin list — this is the JCasC enabler that makes all scripted configuration possible (Requirement 1.3).
  - Add `job-dsl` to the plugin list — required by JCasC's `jobs:` block for creating Pipeline jobs from the YAML (design decision, Requirement 1.9–1.10).
  - Preserve all five existing entries (`ssh-agent`, `ssh-credentials`, `credentials-binding`, `workflow-aggregator`, `timestamper`) and their comments.
  - _Requirements: 1.2, 1.3_

- [x] 2. Create the JCasC YAML (`devops-oci/docker/jenkins.yaml`)
  - [x] 2.1 Write the Jenkins system and security section
    - Set `rootUrl: https://ydjs-hub.me/` (Requirement 1.8).
    - Set `numExecutors: 1`.
    - Configure `securityRealm` as `local` with one user `admin` whose password is `${JENKINS_ADMIN_PASSWORD}` (JCasC env-var interpolation syntax) (Requirement 1.6).
    - Configure `authorizationStrategy` as `loggedInUsersCanDoAnything`.
    - _Requirements: 1.6, 1.8_
  - [x] 2.2 Write the jobs section
    - Define `pipelineJob('Deploy_Job')` with `cron('0 0 * * *')` trigger and the full Jenkinsfile content from `Deploy_Job.Jenkinsfile` inlined as a YAML multiline string (Requirement 1.9).
    - Define `pipelineJob('Reboot_Action')` with no trigger and the full Jenkinsfile content from `Reboot_Action.Jenkinsfile` inlined as a YAML multiline string (Requirement 1.10).
    - Set `sandbox(true)` on both pipeline CPS definitions.
    - _Requirements: 1.9, 1.10_

- [x] 3. Create the Groovy init script for the SSH credential (`devops-oci/docker/init.groovy.d/add-deploy-credential.groovy`)
  - Decode `MC_DEPLOY_PRIVATE_KEY_B64` from `System.getenv()` using Java's `Base64.getDecoder()`.
  - Construct a `BasicSSHUserPrivateKey` credential with ID `mc-oci-deploy-key`, username `ubuntu`, and the decoded PEM key string (Requirement 1.7).
  - Add the credential to the global credentials store only if no credential with that ID already exists (idempotent).
  - Wrap the entire script in a try/catch; log a warning and return without crashing Jenkins startup if `MC_DEPLOY_PRIVATE_KEY_B64` is absent or malformed.
  - _Requirements: 1.7_

- [x] 4. Create `devops-oci/docker/Dockerfile`
  - Start `FROM jenkins/jenkins:lts-jdk21` with no `--platform` flag (Requirement 6.1).
  - Switch to `USER root`.
  - `COPY jenkins/plugins.txt /usr/share/jenkins/ref/plugins.txt` (build context is `devops-oci/`, so relative paths work across subdirectories).
  - Run `jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt` to pre-install all plugins (Requirement 1.2).
  - `COPY docker/jenkins.yaml /var/jenkins_home/casc_configs/jenkins.yaml` (Requirement 1.5).
  - `COPY docker/init.groovy.d/ /var/jenkins_home/init.groovy.d/` (Requirement 1.7).
  - Switch back to `USER jenkins`.
  - Set `ENV CASC_JENKINS_CONFIG=/var/jenkins_home/casc_configs/jenkins.yaml` (Requirement 1.5).
  - Set `ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"` so the wizard is skipped and timezone is baked in (Requirements 1.4, 2.3).
  - _Requirements: 1.1, 1.2, 1.4, 1.5, 6.1, 6.2_

- [x] 5. Create `devops-oci/docker/.env.example`
  - Document `JENKINS_ADMIN_PASSWORD` with placeholder `changeme` and a comment explaining it sets the Jenkins admin account password (Requirement 4.2).
  - Document `MC_DEPLOY_PRIVATE_KEY_B64` with a placeholder and a comment explaining it is the output of `base64 -w0 ~/.ssh/mc-oci-deploy` (Requirement 4.3).
  - _Requirements: 4.1, 4.2, 4.3_

- [x] 6. Update `.gitignore` to exclude the real `.env`
  - Add the entry `devops-oci/docker/.env` (or `*.env` scoped to that directory) to the repository-root `.gitignore` so the secrets file is never committed (Requirement 4.4).
  - _Requirements: 4.4_

- [x] 7. Update `devops-oci/docker/compose.yaml`
  - Replace the `jenkins.image` key with a `build:` block: `context: ..` and `dockerfile: docker/Dockerfile` (Requirement 2.1, design build-context decision).
  - Remove the `ports:` entry from the `jenkins` service entirely (Requirement 2.8).
  - Add `env_file: .env` to the `jenkins` service so Compose sources secrets from the Dot_Env_File (Requirement 2.2).
  - Remove the explicit `JAVA_OPTS` from the `environment:` block of `jenkins` (it is now baked into the image via the Dockerfile `ENV`), or keep it there — both are acceptable; the Dockerfile ENV is the authoritative value and Compose can override it if needed.
  - Preserve `restart: unless-stopped`, `jenkins_home` volume, and `extra_hosts` on both services (Requirements 2.3, 2.4, 2.5, 2.6).
  - Update the comment on the `nginx` service's `extra_hosts` to reflect that it now proxies Jenkins, not `:5000`.
  - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8_

- [x] 8. Update `devops-oci/nginx/ydjs-hub.me.conf`
  - In the `location /` block of the `443 ssl` server, replace `proxy_pass http://host.docker.internal:5000` with `proxy_pass http://jenkins:8080` (Requirement 3.1, design service-name DNS decision).
  - Add `proxy_redirect http://jenkins:8080/ https://ydjs-hub.me/` (Requirement 3.2).
  - Add `proxy_read_timeout 90s` (Requirement 3.4).
  - Add `proxy_set_header X-Forwarded-Proto https` (Requirement 3.3).
  - Preserve `proxy_set_header Host $host`, `proxy_set_header X-Real-IP $remote_addr`, and `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for` (Requirement 3.6).
  - Leave the `server_name`, TLS cert paths, and 80→443 redirect block unchanged (Requirement 3.5).
  - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6_

- [x] 9. Create `devops-oci/scripts/rebuild-containers.sh`
  - Implement the script exactly as designed in the Components and Interfaces section: resolve `COMPOSE_DIR` relative to the script's own location, check for `.env`, run `down --volumes`, `build --no-cache`, `up -d`, then tail logs for 30 seconds (Requirements 5.2, 5.3, 5.4, 5.5, 5.6, 5.8).
  - Never reference `screen`, port 25565, or port 19132 (Requirement 7.1, 7.2).
  - Make the file executable (`chmod +x`) (Requirement 5.1).
  - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.7, 5.8_

- [x] 10. Local validation before VM deployment
  - Run `docker compose -f devops-oci/docker/compose.yaml config` on a machine with Docker to validate the Compose YAML syntax. Confirm no errors.
  - Verify `devops-oci/docker/.env.example` is committed and `.env` is absent from git tracking (`git status` shows `.env` as untracked or ignored).
  - Confirm `rebuild-containers.sh` is executable in the repository (`git ls-files --stage devops-oci/scripts/rebuild-containers.sh` shows mode `100755`).

- [x] 11. Checkpoint — review all committed artifacts before VM teardown
  - Ensure all tests pass, ask the user if questions arise.
  - Confirm the following files are committed and correct before proceeding to the VM step: `plugins.txt` (7 plugins), `Dockerfile`, `jenkins.yaml`, `init.groovy.d/add-deploy-credential.groovy`, `compose.yaml` (no jenkins ports, build block present), `.env.example`, `.gitignore` (entry present), `nginx/ydjs-hub.me.conf` (jenkins proxy), `rebuild-containers.sh` (executable).
  - **Do not proceed to task 12 until this checkpoint passes.**

- [x] 12. Transfer updated files to the OCI VM and run the rebuild
  - Copy all modified files under `devops-oci/` to their corresponding paths under `~/devops-oci/` on the VM (same layout as the repository).
  - On the VM, create `~/devops-oci/docker/.env` from `.env.example`, replacing placeholders with the real `JENKINS_ADMIN_PASSWORD` and the output of `base64 -w0 ~/.ssh/mc-oci-deploy` for `MC_DEPLOY_PRIVATE_KEY_B64`.
  - Run `devops-oci/scripts/rebuild-containers.sh` on the VM.
  - Confirm the 30-second log tail shows Jenkins reaching the ready state (look for "Jenkins is fully up and running" or the JCasC completion message).
  - _Requirements: all (integration/smoke verification)_

- [x] 13. Post-rebuild smoke verification
  - Open `https://ydjs-hub.me/` in a browser; confirm the Jenkins login page loads over HTTPS with a valid Let's Encrypt certificate.
  - Log in with the admin credentials from `.env`; confirm `Deploy_Job` and `Reboot_Action` are present on the dashboard.
  - Confirm `mc-oci-deploy-key` appears under Manage Jenkins → Credentials.
  - Trigger `Reboot_Action` manually; confirm it exits 0 and the Minecraft server remains accessible on TCP 25565 and UDP 19132.
  - Run `docker exec nginx nginx -t` to confirm the nginx config is valid.
  - Confirm `screen -ls` on the VM still shows the `mc` session (Requirement 7.1–7.3).

---

## Notes

- Tasks 1–10 are all repository file edits and can be done offline; no VM access is needed until task 12.
- Task 12 (VM rebuild) must only be attempted after task 11 passes — a broken Dockerfile or missing `.env` will leave Jenkins down.
- The `jenkins_home` volume is destroyed by `docker compose down --volumes`; this is intentional and is why all configuration must be in code before the rebuild runs.
- The `JAVA_OPTS` timezone flag is baked into the Dockerfile so it survives even if `.env` does not set it. The Compose file may optionally also set it via `env_file` as an override.
- The Groovy init script runs every time Jenkins starts. The idempotency guard (check before adding the credential) prevents duplicate entries on restarts.
- Tasks marked with no `*` postfix are required; no optional test sub-tasks are present because this spec produces only configuration artifacts (no unit-testable code functions).

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1", "5", "6"] },
    { "id": 1, "tasks": ["2.1", "3", "4"] },
    { "id": 2, "tasks": ["2.2"] },
    { "id": 3, "tasks": ["7", "8", "9"] },
    { "id": 4, "tasks": ["10"] },
    { "id": 5, "tasks": ["12"] },
    { "id": 6, "tasks": ["13"] }
  ]
}
```
