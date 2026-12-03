# Minecraft Server Wrapper

A robust, self-contained wrapper application for managing a Purpur (Minecraft Java Edition) server with built-in Bedrock Edition support (via Geyser/Floodgate). This tool handles installation, configuration, and lifecycle management, ensuring a smooth experience for both developers and server administrators.

## Features

- **Automatic Installation**: Automatically extracts `server.jar` and required plugins (`Geyser`, `Floodgate`, `ViaVersion`, `ViaBackwards`) and accepts the EULA.
- **Shadow Configuration**: Performs an automated "Shadow Run" on the first launch to generate default configuration files before the user session begins.
- **Environment-Based Configuration**: Configure server properties (`motd`, `max-players`, `online-mode`, etc.) using simple Environment Variables.
- **Graceful Shutdown**: Robustly handles `Ctrl+C` signals to ensure the server process terminates cleanly, preventing "zombie" processes.
- **Cross-Platform**: Built on standard Java 21, runnable on Windows, Linux, and macOS.
- **Native Distribution**: Can be packaged into a standalone executable (using `jpackage`) that includes its own Java runtime.
- **Cloud Optimized**: Automatically enforces `mtu: 1200` in Geyser configuration to prevent timeout issues on cloud networks (like OCI).

## Usage

### Configuration

You can configure the server by setting the following Environment Variables before running the wrapper.

| Variable | Default | Description |
| --- | --- | --- |
| `MC_GUI` | `true` | If `true`, shows the Minecraft Server GUI window. If `false`, runs in headless (CLI) mode. |
| `MC_MOTD` | _Default_ | The "Message of the Day" shown in the server list. |
| `MC_MAX_PLAYERS` | `10` | Maximum number of players allowed. |
| `MC_ONLINE_MODE` | `true` | Verify player accounts with Mojang servers. |

**Example (PowerShell):**

```powershell
$env:MC_GUI="false"; $env:MC_MOTD="My Production Server"; .\dist\mc-lovers\mc-lovers.exe
```

### Running from Source (Developers)

Requires Java 21+ and Gradle.

```bash
# To run
./gradlew clean run
```

```bash
# To distribute
./gradlew clean jpackage
```

## Distribution

This project supports creating a native, standalone executable using `jpackage`. This eliminates the need for the end-user to have Java installed system-wide.

### Prerequisites

- JDK 21 or higher installed.
- Gradle.

### Build Steps

1.  **Build the Project**: Run the `jpackage` task.

    ```powershell
    .\gradlew.bat clean jpackage
    ```

2.  **Run the Distribution**: The executable will be located in `app/build/dist/mc-lovers/`.
    ```powershell
    .\app\build\dist\mc-lovers\mc-lovers.exe
    ```

## Project Structure

- `app/src/main/java/minecraft/wrapper/`
  - `App.java`: Main entry point and orchestrator.
  - `ServerLoader.java`: Handles server jar setup.
  - `PluginsLoader.java`: Installs required plugins (`Geyser`, `Floodgate`, etc.).
  - `ServerConfig.java`: Manages `server.properties` and env vars.
  - `GeyserConfig.java`: Optimizes Geyser configuration (MTU fix).
  - `ServerRunner.java`: Manages the server process lifecycle and "Shadow Run" logic.
- `app/src/main/resources/`: Contains the bundled `server.jar` and plugins.

## Architecture

This wrapper implements a **Single-Server Architecture**:

- **Server**: Purpur (Fork of Paper/Spigot).
- **Ports**:
  - **25565 (TCP):** Java Edition.
  - **19132 (TCP + UDP):** Bedrock Edition via Geyser (`transport: nethernet`, `signaling.mode: builtin`) — **TCP 19132** serves Geyser's built-in HTTP/WebSocket signaling for initial connection setup, and **UDP 19132** carries the WebRTC gameplay stream (legacy RakNet required UDP only).
- **Compatibility**: Includes `ViaVersion` and `ViaBackwards` to allow clients from newer and older Minecraft versions to connect.

### "Shadow Run" Logic

On the first launch (or if configs are missing), the wrapper starts the server in a special headless mode. It waits for initialization to complete and then immediately shuts it down. This ensures all default configuration files (`server.properties`, `config.yml`) are generated on disk. The wrapper then modifies these files (e.g., setting `online-mode`, adjusting MTU) before starting the actual server session.

## Troubleshooting

**"File locked" error on startup:** This usually means a previous instance of the server is still running in the background.

- **Fix:** Ensure you exit the wrapper using `Ctrl+C` or following the prompt. Avoid using Task Manager to kill the wrapper unless necessary.

**Bedrock Connection Timeout:**

- The wrapper automatically fixes this by enforcing `mtu: 1200` in the Geyser config, which is critical for Cloud environments (OCI, AWS).

**Bedrock `Terracotta` (`InitialConnection-149`) Error:**

- **Cause:** Modern Geyser builds (`2.12+`, downloaded dynamically from `versions/latest`) use **NetherNet** (`transport: nethernet`, `signaling.mode: builtin`) instead of UDP-only RakNet. Before sending UDP gameplay traffic, Bedrock clients connect to Geyser's built-in HTTP/WebSocket signaling server on **TCP port `19132`**. If only UDP `19132` is open, the client fails during the initial handshake with codeword `Terracotta` (`InitialConnection-149`) and no entry appears in `logs/latest.log`.
- **Fix (self-hosted built-in signaling, recommended):** Allow **both TCP and UDP on port `19132`** at every firewall layer:
  - **Host firewall:** e.g., `sudo iptables -I INPUT -p tcp --dport 19132 -j ACCEPT` (plus `sudo netfilter-persistent save` on Ubuntu/OCI), `sudo ufw allow 19132/tcp`, or Windows Firewall.
  - **Cloud / router firewall:** Add a stateful inbound rule for **TCP `19132`** (Source `0.0.0.0/0`) in the OCI VCN Security List / NSG, AWS Security Group, or router port-forwarding table alongside the existing UDP `19132` rule.
- **Verification:** Run `curl -I http://<server-ip>:19132/` from an external machine. An immediate `HTTP/1.1 404 Not Found` response confirms Geyser's built-in signaling listener is reachable; a timeout means an upstream firewall is still dropping TCP `19132`.
- **Alternative (without opening TCP `19132`):** Set `bedrock.signaling.mode: nxs` in `plugins/Geyser-Spigot/config.yml` and restart the server so Geyser uses its outbound external signaling service over HTTPS instead of hosting a local TCP `19132` listener.

**Geyser "Outdated Version of ViaVersion" Warning / Bedrock Protocol Mismatch:**

- **Cause:** `Geyser-Spigot` and `Floodgate` track `versions/latest`, so when Geyser advances to emulate a newer Minecraft Java protocol (for example Java `26.3` for Bedrock `1.26.x`), an older `ViaVersion` jar on a pinned Purpur server (such as `1.21.4`) causes Purpur to disconnect Bedrock players with `Outdated server! I'm still on 1.21.4`.
- **Automatic Resolution:** `server/app/src/main/resources/download.properties` configures `plugin.viaversion.version.url` and `plugin.viabackwards.version.url` against Hangar's `latestrelease` endpoints (`https://hangar.papermc.io/api/v1/projects/<Project>/latestrelease`) and substitutes `{version}` into each PAPER download URL at startup. After all new jars are copied into `<base-dir>/plugins/`, `ResourceProvisioner` automatically deletes superseded versioned jars matching each managed plugin pattern so duplicate jars are not left behind.
- **If an older wrapper release is still running:** Deploy the updated wrapper release (or trigger Jenkins `Deploy_Job` after tagging a new release) so dynamic `latestrelease` resolution and stale-jar cleanup take effect.

## Build Architecture

The project is configured to support multiple architectures to ensure broader compatibility, especially for ARM-based systems like Apple Silicon Macs and ARM Linux servers.

### Supported Platforms & Architectures

| OS | Architectures | Notes |
| :-- | :-- | :-- |
| **Windows** | `x86_64` (Intel/AMD) | Standard Windows build. |
| **Ubuntu (Linux)** | `x86_64`, `ARM64` | Covers standard servers and ARM-based instances (e.g., AWS Graviton, Oracle Cloud Ampere). |
| **MacOS** | `x86_64` (Intel), `ARM64` (Apple Silicon) | Separate builds for Intel Macs and M1/M2/M3 chips to avoid Rosetta translation overhead. |
| **Oracle Linux** | `x86_64`, `ARM64` | Containerized builds to match Oracle Cloud infrastructure. |

### CI/CD Workflow (`release.yml`)

The GitHub Actions workflow has been modernized to prevent "Architecture Trap" (building only for the runner's architecture).

- **Runners**: Uses specific runners for each job (e.g., `ubuntu-24.04-arm` for Linux ARM builds, `macos-latest` for Apple Silicon).
- **Artifacts**: Releases are tagged with their specific architecture (e.g., `mc-lovers-ubuntu-arm64.tar.gz`), making it easy for users to download the correct version for their hardware.
