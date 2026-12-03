# Design Document: refactor05-oci_jenkins_scripted_setup

## Overview

The current Jenkins + nginx deployment on the OCI ARM A1 VM requires five manual operator actions after `docker compose up`: completing the setup wizard, installing plugins, entering an admin password, adding an SSH credential, and creating two Pipeline jobs. This design replaces that workflow with a fully scripted setup so that every manual action is eliminated and the entire stack can be torn down and rebuilt cleanly with one command.

The strategy is three-pronged:

1. A custom Jenkins image (`Dockerfile`) bakes all plugins and a JCasC YAML into the image at build time.
2. An updated `compose.yaml` drives secrets from a gitignored `.env` file and builds from the Dockerfile rather than pulling the stock image.
3. An updated nginx config replaces the defunct `:5000` upstream with a Jenkins proxy, and a `rebuild-containers.sh` script automates the full teardown and rebuild sequence.

Nothing else changes: `mc-deploy.sh`, `provision.sh`, both Jenkinsfiles, and the Minecraft server are untouched.

---

## Architecture

```
VM Host (arm64, Ubuntu 24.04)
│
├── screen session "mc"          ← Minecraft server (NEVER touched)
│     TCP 25565 / UDP 19132
│
├── Docker Compose Stack  ~/devops-oci/docker/
│   │
│   ├── jenkins (custom image)
│   │     build: ./Dockerfile
│   │     env:  JENKINS_ADMIN_PASSWORD, MC_DEPLOY_PRIVATE_KEY_B64, JAVA_OPTS
│   │     volume: jenkins_home:/var/jenkins_home
│   │     NOT published to host (no ports: block)
│   │     extra_hosts: host.docker.internal:host-gateway
│   │
│   └── nginx (stock image)
│         ports: 80:80, 443:443
│         volumes: /etc/letsencrypt:ro, ydjs-hub.me.conf:ro
│         extra_hosts: host.docker.internal:host-gateway
│         proxy_pass → http://host.docker.internal:8080  (Jenkins)
│
└── ~/devops-oci/docker/.env     ← gitignored, contains secrets
```

The Jenkins container is no longer reachable directly from the host on port 8080. All browser traffic reaches it via nginx over HTTPS on port 443. The nginx container resolves `host.docker.internal` to the host gateway IP, which then reaches the Jenkins container's published-to-host port... but wait — per Requirement 2.8 the `127.0.0.1:8080:8080` host binding is removed. Jenkins must therefore be reachable by nginx via a Docker network rather than the host gateway.

### Network path (nginx → Jenkins)

Both containers are in the same Compose-created Docker bridge network (`default` network in the stack). Nginx can reach Jenkins at `http://jenkins:8080` (service name DNS) instead of `http://host.docker.internal:8080`. This avoids the host-gateway round-trip and does not require exposing Jenkins to the host at all.

> **Design decision**: Use the internal service name `jenkins` rather than `host.docker.internal:8080` in the nginx `proxy_pass`, because the host-port binding is being removed. Docker Compose's default bridge network provides service-name DNS resolution between containers in the same stack.

The Jenkins container's port 8080 does NOT need to be published (`ports:`) — it is reachable within the Docker network automatically. The `ports:` entry is removed entirely from the `jenkins` service.

---

## Components and Interfaces

### 1. `devops-oci/docker/Dockerfile`

New file. Extends `jenkins/jenkins:lts-jdk21`. Build steps:

1. Switch to root to run `jenkins-plugin-cli`.
2. Run `jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt` to pre-install all plugins at build time.
3. Switch back to the `jenkins` user.
4. Copy the JCasC YAML into the image at `/var/jenkins_home/casc_configs/jenkins.yaml`.
5. Set `ENV CASC_JENKINS_CONFIG=/var/jenkins_home/casc_configs/jenkins.yaml` so JCasC finds it on startup.
6. Set `ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false"` to skip the wizard.

The `plugins.txt` is copied into the image during the build. Because the Dockerfile is in `devops-oci/docker/` and `plugins.txt` is in `devops-oci/jenkins/`, the `compose.yaml` build context must be the `devops-oci/` directory (one level up), or the Dockerfile uses a COPY with a relative path that works from that context.

> **Design decision**: Set the Compose build `context` to `..` (the `devops-oci/` directory) so the Dockerfile can COPY both `docker/jenkins.yaml` (JCasC) and `jenkins/plugins.txt` with straightforward relative paths.

### 2. `devops-oci/docker/jenkins.yaml` (JCasC YAML, committed)

New file. Configures Jenkins via the `configuration-as-code` plugin on every start. Contains:

- **Jenkins system**: root URL set to `https://ydjs-hub.me/`, number of executors (1 is sufficient for two thin SSH jobs).
- **Security realm**: `local` security realm with one user `admin` whose password is `${JENKINS_ADMIN_PASSWORD}` (JCasC interpolates env vars with `${VAR}` syntax).
- **Authorization strategy**: `loggedInUsersCanDoAnything` (only the admin user exists, so this is effectively admin-only access).
- **Credentials**: one SSH username with private key credential:
  - `id`: `mc-oci-deploy-key`
  - `username`: `ubuntu`
  - `privateKey`: decoded from `${MC_DEPLOY_PRIVATE_KEY_B64}` via a JCasC `$decodeBase64` secret interpolator, or via a Groovy init script if the JCasC version does not support base64 decode natively.

  > **Tricky point — private key with newlines**: Environment variables cannot carry literal newlines reliably across Docker env injection. The chosen approach is to store the key as a single-line base64 string in `.env` (`MC_DEPLOY_PRIVATE_KEY_B64`) and decode it in a Jenkins init Groovy script (`devops-oci/docker/init.groovy.d/ add-deploy-credential.groovy`) that runs at startup, rather than relying on JCasC's `$decodeBase64` (which is not universally available across all JCasC plugin versions). The Groovy script decodes the base64 env var, reconstructs the PEM string, and creates the credential if it does not already exist.

- **Jobs**: two `pipelineJob` definitions using the `jobDsl` or `jobs` section of JCasC (via the `job-dsl` plugin) referencing the inlined Jenkinsfile content. Because Job DSL is a separate plugin dependency and adds complexity, the simpler approach is to inline the job definitions using JCasC's native `jobs` block with the `definition` type set to `cps` (Groovy CPS pipeline script). This requires only the `workflow-aggregator` plugin (already in `plugins.txt`) and `configuration-as-code`.

  ```yaml
  jobs:
    - script: |
        pipelineJob('Deploy_Job') {
          triggers { cron('0 0 * * *') }
          definition {
            cps {
              script(readFileFromWorkspace('path/to/Deploy_Job.Jenkinsfile'))
              sandbox(true)
            }
          }
        }
  ```

  However, `readFileFromWorkspace` is a Job DSL feature and requires the `job-dsl` plugin. The safer, dependency-free alternative is to inline the Jenkinsfile content directly in the JCasC YAML as a multi-line string literal. The Jenkinsfile content is static and committed, so inlining it in the YAML is acceptable and avoids the Job DSL dependency.

  > **Design decision**: Inline the Jenkinsfile content in `jenkins.yaml` as YAML multiline strings. Add `job-dsl` to `plugins.txt` as the enabler for the `jobs:` section of JCasC. This is the canonical JCasC job creation path and requires only one additional plugin.

- **Credentials store**: defined under `credentials > system > domainCredentials`.

### 3. `devops-oci/docker/init.groovy.d/add-deploy-credential.groovy`

New file (alternative/complement to JCasC credential block). Runs once at Jenkins startup from the `$JENKINS_HOME/init.groovy.d/` directory. Decodes `MC_DEPLOY_PRIVATE_KEY_B64` from the environment, builds a `BasicSSHUserPrivateKey` credential object, and adds it to the global credentials store only if a credential with ID `mc-oci-deploy-key` does not already exist. This is the reliable path for multi-line secrets.

> **Design decision**: Use the Groovy init script for the SSH credential and let JCasC handle everything else (admin user, Jenkins URL, jobs). The Groovy script is the well-established Jenkins pattern for injecting secrets that cannot be expressed as single-line env vars.

The Groovy script is copied into the image at `$JENKINS_HOME/init.groovy.d/` by the Dockerfile.

### 4. `devops-oci/docker/compose.yaml` (updated)

Changes from the current version:

| Section | Current | New |
| --- | --- | --- |
| `jenkins.image` | `jenkins/jenkins:lts-jdk21` | removed |
| `jenkins.build` | absent | `{ context: .., dockerfile: docker/Dockerfile }` |
| `jenkins.ports` | `127.0.0.1:8080:8080` | removed entirely |
| `jenkins.environment` | `JAVA_OPTS` only | `JAVA_OPTS`, `JENKINS_ADMIN_PASSWORD`, `MC_DEPLOY_PRIVATE_KEY_B64` (all via `env_file: .env`) |
| `nginx.extra_hosts` comment | refers to `:5000` | updated |

The `env_file: .env` directive causes Compose to fail with a clear error if `.env` is absent, satisfying Requirement 2.7.

The `jenkins_home` volume, `extra_hosts`, and `restart: unless-stopped` are preserved on both services.

### 5. `devops-oci/nginx/ydjs-hub.me.conf` (updated)

Changes to the `location /` block inside the `443 ssl` server:

```nginx
location / {
    proxy_pass         http://jenkins:8080;
    proxy_redirect     http://jenkins:8080/ https://ydjs-hub.me/;
    proxy_read_timeout 90s;
    proxy_set_header   Host $host;
    proxy_set_header   X-Real-IP $remote_addr;
    proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto https;
}
```

Note: `proxy_pass` uses the Docker service name `jenkins` (internal DNS), not `host.docker.internal:8080`, because the host-port binding is removed.

The `server_name`, TLS directives, and 80→443 redirect server block are unchanged.

### 6. `devops-oci/docker/.env.example` (new, committed)

```
# JENKINS_ADMIN_PASSWORD — password for the Jenkins admin account created by JCasC.
# Choose a strong password. Never commit the real value.
JENKINS_ADMIN_PASSWORD=changeme

# MC_DEPLOY_PRIVATE_KEY_B64 — base64-encoded (single line, no wrapping) private key
# for the mc-oci-deploy SSH keypair. Generate with:
#   base64 -w0 ~/.ssh/mc-oci-deploy
# The corresponding public key must already be in ~ubuntu/.ssh/authorized_keys on the VM.
MC_DEPLOY_PRIVATE_KEY_B64=<base64-encoded-private-key-here>
```

### 7. `devops-oci/scripts/rebuild-containers.sh` (new)

```bash
#!/usr/bin/env bash
set -euo pipefail

COMPOSE_DIR="$(cd "$(dirname "$0")/../docker" && pwd)"
ENV_FILE="${COMPOSE_DIR}/.env"

if [ ! -f "${ENV_FILE}" ]; then
    echo "error: ${ENV_FILE} not found. Copy .env.example to .env and fill in secrets." >&2
    exit 1
fi

echo "[rebuild] tearing down containers and volumes..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" down --volumes

echo "[rebuild] rebuilding custom Jenkins image (no cache)..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" build --no-cache

echo "[rebuild] starting stack..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" up -d

echo "[rebuild] tailing Jenkins log for 30s..."
timeout 30 docker logs -f jenkins 2>&1 || true

echo "[rebuild] done. Jenkins should be reachable at https://ydjs-hub.me/"
```

---

## Data Models

### `.env` file schema

| Variable | Type | Constraint | Purpose |
| --- | --- | --- | --- |
| `JENKINS_ADMIN_PASSWORD` | string | non-empty | Jenkins admin account password |
| `MC_DEPLOY_PRIVATE_KEY_B64` | string | valid base64, decodes to OpenSSH PEM | SSH private key for deploy credential |

### JCasC YAML structure (top-level keys)

```
jenkins:
  systemMessage
  numExecutors
  rootUrl
  securityRealm (local)
  authorizationStrategy (loggedInUsersCanDoAnything)

credentials:
  system:
    domainCredentials:
      - credentials:
          - basicSSHUserPrivateKey (id: mc-oci-deploy-key)
            [OR: handled by Groovy init script]

jobs:
  - script: |
      pipelineJob('Deploy_Job') { ... }
  - script: |
      pipelineJob('Reboot_Action') { ... }
```

### File layout after this refactor

```
devops-oci/
├── docker/
│   ├── Dockerfile                    ← NEW
│   ├── jenkins.yaml                  ← NEW (JCasC YAML, committed)
│   ├── init.groovy.d/
│   │   └── add-deploy-credential.groovy  ← NEW
│   ├── compose.yaml                  ← UPDATED
│   ├── .env.example                  ← NEW (committed)
│   └── .env                          ← gitignored, on VM only
├── jenkins/
│   ├── plugins.txt                   ← UPDATED (add configuration-as-code, job-dsl)
│   ├── Deploy_Job.Jenkinsfile        ← unchanged
│   └── Reboot_Action.Jenkinsfile     ← unchanged
├── nginx/
│   └── ydjs-hub.me.conf              ← UPDATED (Jenkins proxy)
└── scripts/
    ├── mc-deploy.sh                  ← unchanged
    ├── provision.sh                  ← unchanged
    └── rebuild-containers.sh         ← NEW
```

---

## Error Handling

| Failure scenario | Behaviour |
| --- | --- |
| `.env` absent when `rebuild-containers.sh` runs | Script prints error, exits non-zero before any Docker command |
| `.env` present but `JENKINS_ADMIN_PASSWORD` empty | Compose start succeeds but JCasC fails to create the admin user; Jenkins logs show the JCasC error; operator must fix `.env` and rebuild |
| `MC_DEPLOY_PRIVATE_KEY_B64` is invalid base64 | Groovy init script catches the decode exception, logs the error to Jenkins startup log, and skips credential creation; the credential must be added manually or the operator rebuilds with a corrected `.env` |
| Plugin install fails during `docker build` | `jenkins-plugin-cli` exits non-zero, Docker build fails, the Compose stack does not start; operator investigates network connectivity or plugin name spelling |
| nginx fails to resolve `jenkins` service name | Docker Compose default network provides DNS; if the Jenkins container is not yet running when nginx starts, nginx retries on each request (default behaviour); no special handling needed |
| Jenkins startup takes longer than 30s log tail | `rebuild-containers.sh` exits after 30s regardless; the stack continues running; operator can tail manually with `docker logs -f jenkins` |

---

## Testing Strategy

Property-based testing does not apply to this feature. All deliverables are infrastructure configuration files (Dockerfile, Docker Compose YAML, nginx config, JCasC YAML) and a shell script. None has a meaningful "for all inputs" property that would be tested with a PBT library. The appropriate testing strategies are smoke tests and integration tests.

### Smoke tests (manual, on the VM after rebuild)

1. **Admin login**: open `https://ydjs-hub.me/` in a browser; confirm the Jenkins login page appears and that logging in with the credentials from `.env` succeeds.
2. **Jobs present**: confirm `Deploy_Job` and `Reboot_Action` appear on the Jenkins dashboard without any manual job creation.
3. **Deploy_Job trigger**: confirm `Deploy_Job` shows `cron('0 0 * * *')` in its configuration.
4. **Credential present**: confirm the `mc-oci-deploy-key` credential appears under Manage Jenkins → Credentials without any manual entry.
5. **Manual build**: trigger `Reboot_Action` from the UI; confirm it SSHes to the host and runs `mc-deploy.sh --reboot` successfully (server stays up, exit 0).
6. **TLS**: confirm the browser shows a valid Let's Encrypt certificate for `ydjs-hub.me`.
7. **Minecraft server**: confirm the `mc` screen session is still running and both ports respond after the rebuild (`nc -z localhost 25565`, `nc -zu localhost 19132`).

### Build-time checks

- `docker compose config` — validates the Compose YAML syntax before deploying.
- `nginx -t` inside the nginx container — validates the nginx config syntax (`docker exec nginx nginx -t`).
- `docker compose build` exit code — a non-zero exit means plugin install or COPY failed; the build log shows the exact line.

### Idempotency check

Running `rebuild-containers.sh` a second time (with the same `.env`) should produce an identical running state: same Jenkins config, same jobs, same credential. This is verified by repeating smoke tests 1–4 after a second rebuild run.
