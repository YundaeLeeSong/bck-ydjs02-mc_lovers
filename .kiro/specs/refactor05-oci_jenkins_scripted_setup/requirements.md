# Requirements Document

## Introduction

This spec covers the scripted teardown and rebuild of the Jenkins and nginx containers on the OCI ARM A1 VM so that no manual UI interaction is required after `docker compose up`. The current deployment relies on the stock `jenkins/jenkins:lts-jdk21` image, which forces an interactive setup wizard, manual plugin installation, manual credential entry, and manual job creation every time the `jenkins_home` volume is wiped. This refactor replaces that workflow with a custom Jenkins image baked with all plugins and a JCasC (Jenkins Configuration as Code) YAML, an updated `compose.yaml` that supplies secrets from a gitignored `.env` file, an updated nginx config that proxies Jenkins at `https://ydjs-hub.me/`, and a rebuild script that tears down and rebuilds everything in one command.

The Minecraft server (`mc` screen session, TCP 25565 / UDP 19132) is never touched. The `mc-deploy.sh`, `provision.sh`, and the two Jenkinsfiles are untouched.

## Glossary

- **Custom_Jenkins_Image**: The Docker image built from the new `devops-oci/docker/Dockerfile` that extends `jenkins/jenkins:lts-jdk21`, pre-installs all plugins, skips the setup wizard, and embeds a JCasC YAML.
- **JCasC**: Jenkins Configuration as Code — the `configuration-as-code` Jenkins plugin that reads a YAML file at startup to create users, credentials, jobs, and global settings without the UI wizard.
- **JCasC_YAML**: The YAML file embedded in the Custom_Jenkins_Image (or bind-mounted) that configures the admin user, SSH deploy credential, Jenkins URL, and two Pipeline jobs.
- **Compose_Stack**: The two-container Docker Compose stack (`jenkins`, `nginx`) defined in `devops-oci/docker/compose.yaml`, operated from the VM at `~/devops-oci/docker/`.
- **Dot_Env_File**: The `devops-oci/docker/.env` file on the VM that supplies `JENKINS_ADMIN_PASSWORD` and `MC_DEPLOY_PRIVATE_KEY_B64`. It is gitignored and never committed.
- **Dot_Env_Example**: The `devops-oci/docker/.env.example` file committed to the repository that documents all required env vars with placeholder values.
- **Nginx_Config**: The `devops-oci/nginx/ydjs-hub.me.conf` file mounted read-only into the nginx container as `/etc/nginx/conf.d/default.conf`.
- **Rebuild_Script**: The `devops-oci/scripts/rebuild-containers.sh` shell script that tears down the Compose_Stack, rebuilds the Custom_Jenkins_Image, and starts fresh.
- **Deploy_Credential**: The Jenkins SSH credential with ID `mc-oci-deploy-key`, username `ubuntu`, and the private key from the `mc-oci-deploy` keypair whose public half is already in `~ubuntu/.ssh/authorized_keys` on the VM.
- **MC_Screen_Session**: The host-level `screen` session named `mc` running the Minecraft server. It must remain untouched at all times.
- **Host_Gateway**: The IP address resolved inside a container as `host.docker.internal`, mapped to the Docker host via `--add-host host.docker.internal:host-gateway` in `compose.yaml`.

---

## Requirements

### Requirement 1: Custom Jenkins Dockerfile

**User Story:** As an operator, I want a custom Jenkins Docker image built from a committed Dockerfile, so that every plugin and configuration element is version-controlled and the container starts fully configured without the setup wizard.

#### Acceptance Criteria

1. THE Custom_Jenkins_Image SHALL extend `jenkins/jenkins:lts-jdk21` in a committed `devops-oci/docker/Dockerfile`.
2. THE Custom_Jenkins_Image SHALL pre-install all plugins listed in `devops-oci/jenkins/plugins.txt` using `jenkins-plugin-cli` during the Docker build step, so no plugin installation is required at container startup.
3. THE Custom_Jenkins_Image SHALL include the `configuration-as-code` plugin in `devops-oci/jenkins/plugins.txt` (added alongside the existing five entries), because JCasC is the enabler for all scripted configuration.
4. THE Custom_Jenkins_Image SHALL set the JVM flag `-Djenkins.install.runSetupWizard=false` so the setup wizard is skipped on first container start.
5. THE Custom_Jenkins_Image SHALL embed a JCasC_YAML at a path recognised by the `CASC_JENKINS_CONFIG` environment variable.
6. WHEN the Custom_Jenkins_Image starts, THE JCasC_YAML SHALL create a single admin user whose username is `admin` and whose password is read from the `JENKINS_ADMIN_PASSWORD` environment variable, so the password is never hardcoded in any committed file.
7. WHEN the Custom_Jenkins_Image starts, THE JCasC_YAML SHALL register the Deploy_Credential with ID `mc-oci-deploy-key`, username `ubuntu`, and a private key decoded from the `MC_DEPLOY_PRIVATE_KEY_B64` environment variable (a base64-encoded representation of the raw PEM private key), so the key with embedded newlines is passed safely through the environment.
8. WHEN the Custom_Jenkins_Image starts, THE JCasC_YAML SHALL set the Jenkins URL to `https://ydjs-hub.me/`.
9. WHEN the Custom_Jenkins_Image starts, THE JCasC_YAML SHALL create the `Deploy_Job` Pipeline job with a `cron('0 0 * * *')` build trigger and the pipeline script inlined from `devops-oci/jenkins/Deploy_Job.Jenkinsfile`.
10. WHEN the Custom_Jenkins_Image starts, THE JCasC_YAML SHALL create the `Reboot_Action` Pipeline job with no build trigger and the pipeline script inlined from `devops-oci/jenkins/Reboot_Action.Jenkinsfile`.

---

### Requirement 2: Updated Compose Stack

**User Story:** As an operator, I want `compose.yaml` to build the custom Jenkins image and source secrets from a `.env` file, so that the stack can be rebuilt cleanly without any manual credential entry.

#### Acceptance Criteria

1. THE Compose_Stack SHALL build the `jenkins` service from the `Dockerfile` in the same `devops-oci/docker/` directory rather than pulling the stock image directly.
2. THE Compose_Stack SHALL pass `JENKINS_ADMIN_PASSWORD` and `MC_DEPLOY_PRIVATE_KEY_B64` to the `jenkins` container as environment variables sourced from the Dot_Env_File.
3. THE Compose_Stack SHALL retain `JAVA_OPTS=-Duser.timezone=UTC` on the `jenkins` service so the `Deploy_Job` cron evaluates at 00:00 UTC.
4. THE Compose_Stack SHALL retain `restart: unless-stopped` on both the `jenkins` and `nginx` services.
5. THE Compose_Stack SHALL retain the `jenkins_home` named volume so Jenkins state persists across container restarts (but is explicitly wiped by `docker compose down --volumes` during a full rebuild).
6. THE Compose_Stack SHALL retain `extra_hosts: host.docker.internal:host-gateway` on both services.
7. IF the operator has not created the Dot_Env_File before running `docker compose up`, THEN THE Compose_Stack SHALL fail to start the `jenkins` service with a clear error indicating the missing variable, rather than starting with an empty password.
8. THE Compose_Stack SHALL remove the `127.0.0.1:8080:8080` loopback port binding from the `jenkins` service, because external access to Jenkins is routed through the nginx reverse proxy and no direct host-port exposure is needed.

---

### Requirement 3: Updated Nginx Configuration

**User Story:** As an operator, I want the nginx container to reverse-proxy Jenkins at `https://ydjs-hub.me/` using the existing Let's Encrypt certificate, so that the Jenkins UI is accessible from a browser without an SSH tunnel.

#### Acceptance Criteria

1. THE Nginx_Config SHALL replace the existing `proxy_pass http://host.docker.internal:5000` directive with `proxy_pass http://host.docker.internal:8080` in the `location /` block.
2. THE Nginx_Config SHALL add a `proxy_redirect` directive so Jenkins-generated redirects (which carry the internal `http://localhost:8080` origin) are rewritten to `https://ydjs-hub.me/` before being sent to the client.
3. THE Nginx_Config SHALL set `proxy_set_header X-Forwarded-Proto https` so Jenkins knows it is operating behind TLS and does not generate plain-HTTP redirect loops.
4. THE Nginx_Config SHALL set `proxy_read_timeout` to at least 90 seconds in the `location /` block so long-running Jenkins build log streams do not time out prematurely.
5. THE Nginx_Config SHALL preserve the existing `server_name ydjs-hub.me www.ydjs-hub.me` directive, the existing TLS certificate paths under `/etc/letsencrypt/live/ydjs-hub.me/`, and the existing 80-to-443 redirect server block without modification.
6. THE Nginx_Config SHALL preserve `proxy_set_header Host $host`, `proxy_set_header X-Real-IP $remote_addr`, and `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for` in the `location /` block.

---

### Requirement 4: Env Var Documentation

**User Story:** As an operator, I want a committed `.env.example` file that documents every required environment variable, so that I know exactly what to populate in the real `.env` before running the stack.

#### Acceptance Criteria

1. THE Dot_Env_Example SHALL be committed at `devops-oci/docker/.env.example` and SHALL list every environment variable consumed by the Compose_Stack with a placeholder value and a comment explaining each variable's purpose.
2. THE Dot_Env_Example SHALL document `JENKINS_ADMIN_PASSWORD` with a placeholder such as `changeme` and a comment explaining it sets the Jenkins admin account password.
3. THE Dot_Env_Example SHALL document `MC_DEPLOY_PRIVATE_KEY_B64` with a placeholder and a comment explaining that the value is the output of `base64 -w0 ~/.ssh/mc-oci-deploy` (single-line base64 encoding of the private key).
4. THE `devops-oci/docker/.env` real secrets file SHALL be listed in `.gitignore` so it is never committed to the repository.

---

### Requirement 5: Rebuild Script

**User Story:** As an operator, I want a single shell script that tears down the existing containers and volumes, rebuilds the image, and starts the stack fresh, so that a full clean rebuild requires no manual Docker commands.

#### Acceptance Criteria

1. THE Rebuild_Script SHALL be committed at `devops-oci/scripts/rebuild-containers.sh` and SHALL be executable (`chmod +x`).
2. WHEN invoked, THE Rebuild_Script SHALL change into the `~/devops-oci/docker/` directory before running any `docker compose` commands, so it works regardless of the current working directory.
3. WHEN invoked, THE Rebuild_Script SHALL run `docker compose down --volumes` to stop containers and remove the `jenkins_home` volume so the rebuild is fully clean.
4. WHEN invoked, THE Rebuild_Script SHALL run `docker compose build --no-cache` to rebuild the Custom_Jenkins_Image from scratch, ensuring the latest base image and plugin versions are fetched.
5. WHEN invoked, THE Rebuild_Script SHALL run `docker compose up -d` to start the stack in detached mode after the build completes.
6. WHEN invoked, THE Rebuild_Script SHALL tail the Jenkins container log for 30 seconds after startup to confirm that Jenkins reaches the ready state, then exit.
7. THE Rebuild_Script SHALL never send any command to the MC_Screen_Session and SHALL never touch Minecraft ports 25565 or 19132.
8. IF the Dot_Env_File does not exist in the expected location, THEN THE Rebuild_Script SHALL print a clear error message and exit non-zero before running any `docker compose` command.

---

### Requirement 6: Build Portability

**User Story:** As an operator, I want the Docker build to run natively on the OCI ARM A1 VM, so that no cross-compilation or build infrastructure outside the VM is required.

#### Acceptance Criteria

1. THE Dockerfile SHALL not specify a `--platform` flag or any explicit architecture constraint, so Docker on the arm64 VM builds a native arm64 image without emulation.
2. THE Custom_Jenkins_Image base tag `jenkins/jenkins:lts-jdk21` SHALL resolve to the arm64 variant automatically on an arm64 host via Docker's standard manifest selection.

---

### Requirement 7: Non-Disruption of the Minecraft Server

**User Story:** As an operator, I want every scripted operation in this refactor to leave the Minecraft server uninterrupted, so that players experience no downtime during a Jenkins/nginx rebuild.

#### Acceptance Criteria

1. THE Rebuild_Script SHALL not issue any `screen` command, `kill`, or `stop` directed at the MC_Screen_Session.
2. THE Rebuild_Script SHALL not modify port bindings for TCP 25565 or UDP 19132.
3. THE Compose_Stack SHALL not publish or proxy TCP 25565 or UDP 19132 from any container.
4. THE Dockerfile SHALL not contain any instruction that installs, configures, or interacts with the Minecraft server.
