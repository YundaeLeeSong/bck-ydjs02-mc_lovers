#!/usr/bin/env bash
#
# provision.sh - Base provisioning helper for the OCI ARM A1 VM (Ubuntu 24.04, aarch64).
#
# Prepares the host so the Jenkins + nginx containers (compose.yaml) can run beside
# the live Minecraft server, WITHOUT touching that server. It installs Docker Engine
# and the Compose plugin from Docker's official apt repo, adds the `ubuntu` user to the
# `docker` group, provisions a 4G swap file for OOM safety, and creates ~/deploy/ for the
# host deploy script.
#
# NON-DISRUPTIVE: this script never sends `stop` to the `mc` screen session, never kills
# the java child, and never binds Minecraft ports (25565/19132). It only prepares the base.
#
# IDEMPOTENT: every step is guarded so re-runs are safe. Already-installed Docker, an
# existing swap file, an existing group membership, and an existing ~/deploy/ are all
# detected and skipped rather than redone.
#
# Requirements: 6.1, 6.2, 7.1, 7.2, 8.1
#
# Usage:
#   ./provision.sh            # run all steps
#   ./provision.sh --help     # show usage
#
# Run as the `ubuntu` user (passwordless sudo). Docker group membership takes effect on the
# NEXT login; re-login or `newgrp docker` afterwards (see devops-oci/FEEDBACK.md).

set -euo pipefail

# --- Constants -------------------------------------------------------------------------

readonly DEPLOY_USER="ubuntu"
readonly SWAPFILE="/swapfile"
readonly SWAP_SIZE="4G"
readonly SWAPPINESS=10
readonly SYSCTL_FILE="/etc/sysctl.d/99-mc-lovers-swappiness.conf"
readonly DEPLOY_DIR="${HOME}/deploy"
readonly DOCKER_KEYRING="/etc/apt/keyrings/docker.asc"
readonly DOCKER_LIST="/etc/apt/sources.list.d/docker.list"

log()  { printf '[provision] %s\n' "$*"; }
skip() { printf '[provision] skip: %s\n' "$*"; }
die()  { printf '[provision] error: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,25p' "$0"
    exit 0
}

# --- Step 1: Docker Engine + Compose plugin (Req 6.1) ----------------------------------

install_docker() {
    if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
        skip "Docker Engine and Compose plugin already installed"
        return 0
    fi

    log "installing Docker Engine + Compose plugin from Docker's official apt repo (arm64)"

    sudo install -m 0755 -d /etc/apt/keyrings

    # Fetch the signing key only if it is not already present.
    if [ ! -f "${DOCKER_KEYRING}" ]; then
        sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "${DOCKER_KEYRING}"
        sudo chmod a+r "${DOCKER_KEYRING}"
    fi

    # Write the apt source (arch pinned to the host arch, e.g. arm64) only if missing.
    if [ ! -f "${DOCKER_LIST}" ]; then
        local arch codename
        arch="$(dpkg --print-architecture)"
        # shellcheck disable=SC1091
        codename="$(. /etc/os-release && echo "${VERSION_CODENAME}")"
        echo "deb [arch=${arch} signed-by=${DOCKER_KEYRING}] https://download.docker.com/linux/ubuntu ${codename} stable" \
            | sudo tee "${DOCKER_LIST}" >/dev/null
    fi

    sudo apt-get update
    sudo apt-get install -y \
        docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    command -v docker >/dev/null 2>&1 || die "docker not on PATH after install"
    docker compose version >/dev/null 2>&1 || die "docker compose plugin missing after install"
    log "Docker Engine + Compose plugin installed"
}

# --- Step 2: add ubuntu to the docker group (Req 6.2) ----------------------------------

add_docker_group() {
    if getent group docker | grep -qw "${DEPLOY_USER}"; then
        skip "user '${DEPLOY_USER}' already in the docker group"
        return 0
    fi
    log "adding user '${DEPLOY_USER}' to the docker group (takes effect on next login)"
    sudo usermod -aG docker "${DEPLOY_USER}"
}

# --- Step 3: swap file for OOM safety (Req 7.1, 7.2) -----------------------------------

provision_swap() {
    # Guard: an active swap file at $SWAPFILE means the whole step is already done.
    if swapon --show=NAME --noheadings 2>/dev/null | grep -qx "${SWAPFILE}"; then
        skip "swap file ${SWAPFILE} already active"
    else
        if [ ! -f "${SWAPFILE}" ]; then
            log "creating ${SWAP_SIZE} swap file at ${SWAPFILE}"
            # fallocate is fast; fall back to dd if the fs does not support it.
            if ! sudo fallocate -l "${SWAP_SIZE}" "${SWAPFILE}" 2>/dev/null; then
                local mib
                mib="$(numfmt --from=iec "${SWAP_SIZE}" | awk '{print $1/1048576}')"
                sudo dd if=/dev/zero of="${SWAPFILE}" bs=1M count="${mib%.*}" status=none
            fi
        else
            skip "swap file ${SWAPFILE} already exists (not active yet)"
        fi

        sudo chmod 600 "${SWAPFILE}"

        # mkswap is safe to skip if the file already carries a swap signature.
        if ! sudo blkid "${SWAPFILE}" 2>/dev/null | grep -q 'TYPE="swap"'; then
            sudo mkswap "${SWAPFILE}"
        fi

        sudo swapon "${SWAPFILE}"
        log "swap enabled: $(swapon --show=NAME,SIZE --noheadings | tr '\n' ' ')"
    fi

    # Persist across reboots via /etc/fstab (Req 7.2), guarded against duplicate lines.
    if ! grep -qE "^${SWAPFILE}[[:space:]]" /etc/fstab; then
        log "adding ${SWAPFILE} to /etc/fstab for reboot persistence"
        echo "${SWAPFILE} none swap sw 0 0" | sudo tee -a /etc/fstab >/dev/null
    else
        skip "/etc/fstab already has an entry for ${SWAPFILE}"
    fi

    # Keep swap as an emergency margin only: vm.swappiness=10 (Req 7).
    if [ "$(cat /proc/sys/vm/swappiness)" != "${SWAPPINESS}" ] || [ ! -f "${SYSCTL_FILE}" ]; then
        log "setting vm.swappiness=${SWAPPINESS}"
        echo "vm.swappiness=${SWAPPINESS}" | sudo tee "${SYSCTL_FILE}" >/dev/null
        sudo sysctl -w "vm.swappiness=${SWAPPINESS}" >/dev/null
    else
        skip "vm.swappiness already ${SWAPPINESS}"
    fi
}

# --- Step 4: ~/deploy/ for the host deploy script --------------------------------------

create_deploy_dir() {
    if [ -d "${DEPLOY_DIR}" ]; then
        skip "deploy directory ${DEPLOY_DIR} already exists"
        return 0
    fi
    log "creating deploy directory ${DEPLOY_DIR}"
    mkdir -p "${DEPLOY_DIR}"
}

# --- Main ------------------------------------------------------------------------------

main() {
    if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
        usage
    fi

    log "starting base provisioning (non-disruptive; the live 'mc' server is not touched)"
    install_docker
    add_docker_group
    provision_swap
    create_deploy_dir
    log "base provisioning complete"
    log "next: re-login (or 'newgrp docker'), verify 'docker run --rm hello-world', then deploy mc-deploy.sh into ${DEPLOY_DIR}"
}

main "$@"
