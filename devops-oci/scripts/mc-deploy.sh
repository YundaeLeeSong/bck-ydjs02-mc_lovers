#!/usr/bin/env bash
#
# mc-deploy.sh - host-side deploy/reboot for the mc-lovers Minecraft server.
#
# Single source of truth for refreshing and restarting the host-level `mc`
# screen session (see devops-oci design). Jenkins jobs stay thin and invoke
# this over SSH with a flag:
#
#   mc-deploy.sh --deploy   download latest release, swap bundle, restart
#   mc-deploy.sh --reboot   restart the current bundle only, no download
#
# Runs as the `ubuntu` user with cwd `/home/ubuntu` so the relative launch
# (`./mc-lovers/bin/mc-lovers`) and runtime dirs resolve exactly as they do
# live. The bundle launcher already applies `-Xms1024M -Xmx1024M`; this script
# does not alter the heap or the session name.

set -euo pipefail

# ------------------------------------------------------------------------------
# Constants
# ------------------------------------------------------------------------------

# [Runtime conventions]
#
# These match the live server exactly and must not drift (Req 1.5, Req 8.2).
# Paths use $HOME rather than ~ so they expand correctly inside quotes and when
# the script is invoked non-interactively over SSH.
SESSION="mc"                                                    # screen session
HOME_DIR="/home/ubuntu"                                         # cwd for launch
BUNDLE="$HOME/mc-lovers"                                        # live bundle
PREV="$HOME/mc-lovers.prev"                                     # rollback copy
NEW="$HOME/mc-lovers.new"                                       # extract staging
ARCHIVE="$HOME/mc-lovers-ubuntu-arm64.tar.gz"                   # release archive
TAG_MARKER="$HOME/.mc-lovers-deployed-tag"                      # deployed tag
LATEST_URL="https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz"
LATEST_PAGE_URL="https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest"  # tag resolution

TCP_PORT=25565                                                  # Java Edition
UDP_PORT=19132                                                  # Bedrock Edition

# [Verification window]
#
# Bounded readiness poll after a (re)launch. STOP_TIMEOUT bounds the graceful
# console stop before the script falls back to killing the java child by PID.
READY_TIMEOUT=120                                               # ready poll
POLL_INTERVAL=5                                                 # poll step
STOP_TIMEOUT=60                                                 # graceful stop

# ------------------------------------------------------------------------------
# Logging
# ------------------------------------------------------------------------------

log()  { printf '[mc-deploy] %s\n' "$*"; }
err()  { printf '[mc-deploy] ERROR: %s\n' "$*" >&2; }

# ------------------------------------------------------------------------------
# Version resolution (idempotency, Req 2.5)
# ------------------------------------------------------------------------------

# [Resolve latest tag]
#
# The `releases/latest` page URL redirects to `.../releases/tag/<tag>` for the
# newest release. Following that redirect and reading the resolved location
# yields the tag without downloading the archive.
#
# [Past version]
# redirect="$(curl -fsSL -o /dev/null -w '%{url_effective}' "$LATEST_URL")"   # asset URL
# printf '%s' "$redirect" | sed -n 's#.*/releases/download/\([^/]*\)/.*#\1#p'  # download-path parse
#
# The asset URL `releases/latest/download/...` no longer redirects through a
# `/releases/download/<tag>/` path. GitHub now sends it straight to a signed
# `release-assets.githubusercontent.com` blob URL that carries no tag segment,
# so the old parse produced an empty tag and the deploy aborted. The release
# page redirect (`/releases/tag/<tag>`) is the stable place to read the tag.
resolve_latest_tag() {
    local redirect
    redirect="$(curl -fsSL -o /dev/null -w '%{url_effective}' "$LATEST_PAGE_URL")"  # page URL
    # .../releases/tag/<tag> -> <tag>
    printf '%s' "$redirect" | sed -n 's#.*/releases/tag/\([^/]*\)$#\1#p'  # tag-path parse
}

read_deployed_tag() {
    if [ -f "$TAG_MARKER" ]; then
        cat "$TAG_MARKER"
    else
        printf ''
    fi
}

# ------------------------------------------------------------------------------
# Download + validate + extract (Req 1.2, 1.3, 2.3)
# ------------------------------------------------------------------------------

# [Download to temp]
#
# `-f` fails the run on any HTTP error, `-L` follows the redirect chain, and
# `--retry 3` guards transient network failures. Downloading to `$ARCHIVE.tmp`
# keeps the previously validated archive intact until the new one is proven.
download_archive() {
    log "downloading latest release archive"
    curl -fL --retry 3 -o "$ARCHIVE.tmp" "$LATEST_URL"
}

# [Validate before touching live bundle]
#
# `tar -tzf` proves the archive is a readable gzip tar (catches truncation and
# non-tar payloads). The listing must also contain the launcher member, so a
# well-formed but wrong archive is rejected before the live bundle is swapped.
#
# [Past version]
# if ! tar -tzf "$ARCHIVE.tmp" | grep -q '^mc-lovers/bin/mc-lovers$'; then  # quiet grep
#
# Under `set -euo pipefail`, `grep -q` exits immediately once the launcher entry
# is matched near the start of the archive, sending SIGPIPE (exit 141) to `tar`
# while it lists the remaining bundled JDK runtime files. `pipefail` propagates
# 141 and causes a false validation failure. Redirecting plain `grep` output to
# `/dev/null` drains the pipe cleanly so `tar` always exits 0.
validate_archive() {
    log "validating archive integrity"
    if ! tar -tzf "$ARCHIVE.tmp" >/dev/null 2>&1; then
        rm -f "$ARCHIVE.tmp"
        err "archive is truncated or not a valid tar.gz"
        return 1
    fi
    if ! tar -tzf "$ARCHIVE.tmp" | grep '^mc-lovers/bin/mc-lovers$' >/dev/null; then  # pipe drain
        rm -f "$ARCHIVE.tmp"
        err "archive does not contain mc-lovers/bin/mc-lovers"
        return 1
    fi
}

# [Extract to staging]
#
# Extraction lands in `$NEW` so the live `$BUNDLE` is untouched until the swap.
# The launcher must exist and be executable in the extracted tree.
extract_archive() {
    log "extracting archive to staging"
    rm -rf "$NEW"
    mkdir -p "$NEW"
    tar -xzf "$ARCHIVE.tmp" -C "$NEW"
    if [ ! -x "$NEW/mc-lovers/bin/mc-lovers" ]; then
        err "extracted launcher missing or not executable"
        return 1
    fi
}

# ------------------------------------------------------------------------------
# Process control (shared by --deploy and --reboot)
# ------------------------------------------------------------------------------

# [Java child of the mc session]
#
# The server runs as a java child of the screen session. Its PID is the signal
# used to confirm a graceful stop actually terminated the process rather than
# orphaning it (Req 2.1). Empty output means no such child is running.
mc_java_pid() {
    pgrep -f 'mc-lovers/bin/mc-lovers' 2>/dev/null || true
    pgrep -f 'java.*-Xmx1024M' 2>/dev/null || true
}

session_running() {
    screen -ls 2>/dev/null | grep -q "\.${SESSION}[[:space:]]"
}

# [Graceful stop]
#
# Send the console `stop` command into the session and wait for the java child
# to exit within STOP_TIMEOUT. If it does not exit, kill the child by PID and
# quit the session so nothing is orphaned (Req 2.1).
graceful_stop() {
    if ! session_running; then
        log "no ${SESSION} session running, nothing to stop"
        return 0
    fi

    log "sending graceful stop to ${SESSION}"
    # `stuff` injects keystrokes; the carriage return submits the command.
    screen -S "$SESSION" -X stuff "stop$(printf '\r')" || true

    local waited=0
    while [ "$waited" -lt "$STOP_TIMEOUT" ]; do
        if [ -z "$(mc_java_pid)" ]; then
            log "java child exited after ${waited}s"
            # Session may linger after the child exits; quit it if present.
            screen -X -S "$SESSION" quit >/dev/null 2>&1 || true
            return 0
        fi
        sleep "$POLL_INTERVAL"
        waited=$((waited + POLL_INTERVAL))
    done

    err "graceful stop timed out, killing java child by PID"
    local pids
    pids="$(mc_java_pid)"
    if [ -n "$pids" ]; then
        # shellcheck disable=SC2086
        kill $pids 2>/dev/null || true
        sleep "$POLL_INTERVAL"
        pids="$(mc_java_pid)"
        # shellcheck disable=SC2086
        [ -n "$pids" ] && kill -9 $pids 2>/dev/null || true
    fi
    screen -X -S "$SESSION" quit >/dev/null 2>&1 || true
}

# [Relaunch]
#
# cwd `/home/ubuntu` is preserved so `./mc-lovers/bin/mc-lovers` and the runtime
# dirs (`~/mclovers-server/`, `~/mclovers-resources/`) resolve as they do live
# (Req 1.4, Req 1.5). Session name unchanged (Req 1.5, Req 3.5).
relaunch() {
    log "relaunching ${SESSION} from current bundle"
    ( cd "$HOME" && screen -dmS "$SESSION" ./mc-lovers/bin/mc-lovers )
}

# [Readiness]
#
# Success requires both editions reachable within READY_TIMEOUT (Req 2.2):
#   - TCP 25565 accepts a connection (Java Edition handshake surface).
#   - A UDP listener is bound on 19132 (Bedrock). UDP has no handshake, so a
#     bound-socket check via `ss -uln` is the correct liveness signal.
tcp_ready() {
    ( exec 3<>"/dev/tcp/127.0.0.1/${TCP_PORT}" ) >/dev/null 2>&1
}

udp_ready() {
    ss -uln 2>/dev/null | grep -q ":${UDP_PORT}\b"
}

wait_ready() {
    log "waiting for readiness on TCP ${TCP_PORT} and UDP ${UDP_PORT}"
    local waited=0
    while [ "$waited" -lt "$READY_TIMEOUT" ]; do
        if tcp_ready && udp_ready; then
            log "server reachable after ${waited}s"
            return 0
        fi
        sleep "$POLL_INTERVAL"
        waited=$((waited + POLL_INTERVAL))
    done
    err "server not reachable within ${READY_TIMEOUT}s"
    return 1
}

# ------------------------------------------------------------------------------
# Rollback (Req 2.4, Req 2.6)
# ------------------------------------------------------------------------------

# [Rollback to previous bundle]
#
# Called when a freshly swapped bundle fails readiness. The failed server is
# stopped, the broken bundle is discarded, and PREV is restored to BUNDLE and
# relaunched. Readiness of the restored bundle is verified so the run never
# leaves the server down (Req 2.6). Returns non-zero always: the caller then
# exits non-zero (Req 2.4), but a server is running in `mc` either way.
rollback() {
    err "rolling back to previous bundle"

    if [ ! -d "$PREV" ]; then
        # Nothing to restore (e.g. first-ever deploy). Best effort: relaunch
        # whatever bundle is present so the session is not left empty.
        err "no previous bundle to restore"
        graceful_stop
        [ -d "$BUNDLE" ] && relaunch
        wait_ready || err "restored server not reachable"
        return 1
    fi

    graceful_stop
    rm -rf "$BUNDLE"
    mv "$PREV" "$BUNDLE"
    relaunch

    if wait_ready; then
        log "rollback complete: previous bundle restored and running"
    else
        err "previous bundle not reachable after rollback"
    fi
    return 1
}

# ------------------------------------------------------------------------------
# --reboot path (Req 3)
# ------------------------------------------------------------------------------

# [Reboot the current bundle]
#
# Restarts the server from the currently deployed bundle with no download or
# extract: graceful stop, relaunch, readiness (design steps 5, 7, 8). Session
# name `mc` and the launcher's heap are preserved (Req 3.5); TAG_MARKER is not
# touched. Exits non-zero if the server does not return on 25565/19132
# (Req 3.4).
do_reboot() {
    log "reboot: restarting current bundle"
    graceful_stop
    relaunch
    if wait_ready; then
        log "reboot complete"
        return 0
    fi
    err "server did not return after reboot"
    return 1
}

# ------------------------------------------------------------------------------
# --deploy path (Req 1, Req 2)
# ------------------------------------------------------------------------------

do_deploy() {
    local latest deployed
    latest="$(resolve_latest_tag)"
    if [ -z "$latest" ]; then
        err "could not resolve latest release tag"
        return 1
    fi
    deployed="$(read_deployed_tag)"
    log "deployed tag='${deployed:-<none>}' latest tag='${latest}'"

    # [Idempotency]
    #
    # Latest already deployed: no restart, no bundle change, server left
    # running (Req 2.5, Req 2.6).
    if [ -n "$deployed" ] && [ "$deployed" = "$latest" ]; then
        log "no change: latest release already deployed, leaving server running"
        return 0
    fi

    # Download/validate/extract happen before the live bundle is touched, so a
    # bad download leaves the running server undisturbed (Req 2.3).
    download_archive
    validate_archive
    extract_archive

    # Stop the live server, then swap keeping PREV for rollback (Req 2.1, 2.4).
    graceful_stop
    rm -rf "$PREV"
    if [ -d "$BUNDLE" ]; then
        mv "$BUNDLE" "$PREV"
    fi
    mv "$NEW/mc-lovers" "$BUNDLE"
    rm -rf "$NEW"

    relaunch

    # [Readiness gate]
    #
    # On success the tag marker is advanced, PREV is dropped, and the validated
    # temp archive is promoted (Req 1.6). On failure the new bundle is rolled
    # back to PREV and the run exits non-zero, but a server is left running
    # (Req 2.4, Req 2.6).
    if wait_ready; then
        printf '%s' "$latest" > "$TAG_MARKER"
        rm -rf "$PREV"
        mv -f "$ARCHIVE.tmp" "$ARCHIVE"
        log "deploy complete: ${latest}"
        return 0
    fi

    err "new bundle failed readiness"
    rollback
    return 1
}

# ------------------------------------------------------------------------------
# Entry point
# ------------------------------------------------------------------------------

usage() {
    cat >&2 <<'USAGE'
usage: mc-deploy.sh --deploy | --reboot
  --deploy   download the latest release, swap the bundle, restart the server
  --reboot   restart the current bundle only
USAGE
}

main() {
    case "${1:-}" in
        --deploy) do_deploy ;;
        --reboot) do_reboot ;;
        *)
            usage
            exit 2
            ;;
    esac
}

main "$@"
