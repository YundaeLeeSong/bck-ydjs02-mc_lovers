#!/usr/bin/env bash
# rebuild-containers.sh
#
# Tears down the Compose stack (jenkins, nginx-proxy, acme-companion), rebuilds
# the custom Jenkins image from scratch, and brings the stack back up. Run this
# when a full clean-slate teardown is intended. To rebuild only Jenkins without
# wiping TLS certificates, see the note above `docker compose down --volumes`.
#
# Requirements: 5.1-5.8
# Never touches the mc screen session or Minecraft ports 25565/19132 (Req 7.1, 7.2).
set -euo pipefail

# Resolve the docker/ directory relative to this script's own location so the
# script works regardless of the caller's current working directory (Requirement 5.2).
COMPOSE_DIR="$(cd "$(dirname "$0")/../docker" && pwd)"
ENV_FILE="${COMPOSE_DIR}/.env"

# Fail fast if the secrets file is absent. Running without it would start Jenkins
# with no admin password and no deploy credential (Requirement 5.8).
if [ ! -f "${ENV_FILE}" ]; then
    echo "error: ${ENV_FILE} not found." >&2
    echo "       Copy .env.example to .env and fill in the real values before rebuilding." >&2
    exit 1
fi

# Tear down all containers and remove all named volumes so the rebuild starts
# from a completely clean state (Requirement 5.3).
# WARNING: --volumes wipes all named volumes, including certs (TLS certificates
# written by acme-companion) and acme (acme.sh account and cert state). After a
# full rebuild, acme-companion re-issues the certificate automatically on startup
# (takes a few minutes, requires port 80 reachable, and counts against Let's
# Encrypt rate limits).
#
# To rebuild ONLY Jenkins (e.g., after editing Dockerfile, jenkins.yaml, or
# plugins.txt) while preserving existing TLS certs and acme state:
#   docker compose -f "${COMPOSE_DIR}/compose.yaml" build --no-cache jenkins
#   docker compose -f "${COMPOSE_DIR}/compose.yaml" stop jenkins
#   docker compose -f "${COMPOSE_DIR}/compose.yaml" rm -f jenkins
#   docker volume rm docker_jenkins_home
#   docker compose -f "${COMPOSE_DIR}/compose.yaml" up -d jenkins
#
# To preserve certs across a full teardown, back up docker_certs and docker_acme
# before running `down --volumes`, then restore them AFTER `down --volumes` and
# BEFORE `up -d` (seeding before this script would be wiped by `--volumes`).
echo "[rebuild] tearing down containers and volumes..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" down --volumes

# Rebuild the custom Jenkins image without the layer cache to pick up the latest
# base image and plugin versions (Requirement 5.4).
echo "[rebuild] rebuilding custom Jenkins image (no cache)..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" build --no-cache

# Start the stack in detached mode (Requirement 5.5).
echo "[rebuild] starting stack..."
docker compose -f "${COMPOSE_DIR}/compose.yaml" up -d

# Tail the Jenkins log for 30 seconds to confirm startup progress. The timeout
# command exits after 30 s; the `|| true` keeps set -e from treating the expected
# timeout as a failure (Requirement 5.6).
echo "[rebuild] tailing Jenkins log for 30s..."
timeout 30 docker logs -f jenkins 2>&1 || true

echo "[rebuild] done. Jenkins should be reachable at https://ydjs-hub.me/"
