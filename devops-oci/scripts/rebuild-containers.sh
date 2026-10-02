#!/usr/bin/env bash
# rebuild-containers.sh
#
# Tears down the Jenkins + nginx Compose stack, rebuilds the custom Jenkins image
# from scratch, and brings the stack back up. Run this after any change to the
# Dockerfile, plugins.txt, jenkins.yaml, or init.groovy.d scripts.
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

# Tear down all containers and remove the jenkins_home volume so the rebuild
# starts from a completely clean state (Requirement 5.3).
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
