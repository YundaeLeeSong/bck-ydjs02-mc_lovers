# Requirements Document

## Introduction

This feature enhances the Oracle Cloud Infrastructure (OCI) virtual machine deployment of the mc-lovers Minecraft server so that keeping the live server current becomes automatic and operator-friendly, while preserving the existing host-level runtime model.

The live VM is an OCI ARM A1 instance (Ubuntu 24.04.3 LTS, aarch64, 2 vCPU, 11 GiB RAM, no swap, timezone Etc/UTC). The Minecraft server currently runs as a detached host-level `screen` session named `mc`, launched from `~/mc-lovers/bin/mc-lovers`, listening on TCP 25565 (Java Edition) and UDP 19132 (Bedrock Edition). Today, updating the server is a manual sequence performed over SSH: download the latest release archive, extract it, quit the old `screen` session, and start a new one.

This feature introduces a scheduled, automated deploy driven by Jenkins running in a host-bound Docker container, plus a manual "reboot the Minecraft server" action exposed through the Jenkins web UI. A separate host-bound nginx Docker container serves the `ydjs-hub.me` website (unrelated to Minecraft traffic). The Minecraft server itself is explicitly NOT containerized; it remains a host-level `screen` session. The net runtime topology is two host-bound containers (Jenkins and nginx) that are not nested, alongside one host-level `screen` session (`mc`).

The work also provisions Docker and Docker Compose on the ARM host, addresses out-of-memory safety on a no-swap box that now runs a second JVM, and produces operator documentation. Throughout, the existing live server must not be disrupted during setup, and the established runtime conventions (session name `mc`, `-Xmx1024M` heap, runtime directories under `$HOME`) must be preserved.

## Glossary

- **VM**: The single Oracle Cloud Infrastructure ARM A1 virtual machine (Ubuntu 24.04.3 LTS, aarch64, timezone `Etc/UTC`) that hosts the Minecraft server and the deployment containers. SSH user is `ubuntu` with passwordless sudo.
- **Minecraft_Server**: The running Purpur 1.21.4 server process launched from the extracted bundle executable `~/mc-lovers/bin/mc-lovers` with JVM heap flags `-Xms1024M -Xmx1024M`, serving Java Edition clients on TCP port 25565 and Bedrock Edition clients on UDP port 19132.
- **Screen_Session_mc**: The detached GNU `screen` session named `mc` on the VM host, created with `screen -dmS mc ./mc-lovers/bin/mc-lovers`, inside which the Minecraft_Server process runs. This is a host-level session, not a container.
- **Bundle_Directory**: The extracted native bundle directory at `~/mc-lovers/` containing `bin/mc-lovers` and its trimmed Java runtime.
- **Release_Archive**: The downloaded release artifact file `~/mc-lovers-ubuntu-arm64.tar.gz` that extracts into the Bundle_Directory.
- **Base_Runtime_Directory**: The Minecraft server working directory `~/mclovers-server/` that receives the server jar, `eula.txt`, `server.properties`, and the `plugins/` tree with generated configs.
- **Staging_Directory**: The directory `~/mclovers-resources/` that holds freshly downloaded jars before they are injected into the Base_Runtime_Directory.
- **Latest_Release_Artifact**: The most recent GitHub release asset for this ARM host, published at the frozen filename `mc-lovers-ubuntu-arm64.tar.gz`, retrievable via the latest-release URL `https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz`.
- **Host_Bound_Container**: A Docker container that operates against the VM host directly (for example by SSH-back-to-host with a key, or by host namespace access) rather than by nesting containers or containerizing the target workload. Host-bound containers are not nested (no Docker-in-Docker) and do not containerize the Minecraft_Server.
- **Jenkins_Container**: The Host_Bound_Container running Jenkins, which schedules the automated deploy and exposes the manual reboot action through its web UI.
- **Nginx_Container**: The Host_Bound_Container running nginx that serves the `ydjs-hub.me` and `www.ydjs-hub.me` website over HTTPS, unrelated to Minecraft traffic.
- **Deploy_Job**: The Jenkins job that fetches the Latest_Release_Artifact and refreshes the Minecraft_Server by replacing the Bundle_Directory and restarting the Screen_Session_mc.
- **Reboot_Action**: The manually triggered Jenkins job, invokable from the Jenkins web UI, that restarts the Minecraft_Server in the Screen_Session_mc without necessarily deploying a new release.
- **Website_Upstream**: The website application the Nginx_Container reverse-proxies to at `http://127.0.0.1:5000`, serving `ydjs-hub.me`. Its provisioning is outside the scope of Minecraft server work.
- **TLS_Certificates**: The existing Let's Encrypt certificates on the VM host at `/etc/letsencrypt/live/ydjs-hub.me/`, valid until 3 November 2026.
- **Feedback_Document**: The deliverable `devops-oci/FEEDBACK.md` describing what was executed on the VM and the manual actions the operator must perform.
- **Remote_Audit_Log**: The record of VM interactions written under `logs/remote/` when remote commands are executed against the VM.
- **Deploy_Schedule**: The recurring trigger that starts the Deploy_Job once per day at 00:00 UTC.

## Requirements

### Requirement 1: Daily scheduled auto-deploy of the latest release

**User Story:** As an operator, I want the latest server release deployed automatically once a day, so that the live server stays current without manual SSH work.

#### Acceptance Criteria

1. THE Deploy_Schedule SHALL trigger the Deploy_Job once per day at 00:00 UTC, evaluated against the VM timezone `Etc/UTC`.
2. WHEN the Deploy_Job is triggered, THE Deploy_Job SHALL download the Latest_Release_Artifact from `https://github.com/YundaeLeeSong/bck-ydjs02-mc_lovers/releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz` into the VM host user home.
3. WHEN the Latest_Release_Artifact has been downloaded, THE Deploy_Job SHALL extract it into the Bundle_Directory such that a runnable executable is present at `~/mc-lovers/bin/mc-lovers`.
4. WHEN the Bundle_Directory has been refreshed, THE Deploy_Job SHALL restart the Minecraft_Server within the Screen_Session_mc so that the running server corresponds to the newly extracted bundle.
5. THE Deploy_Job SHALL preserve the established runtime conventions of the session name `mc`, the JVM heap flag `-Xmx1024M`, and the runtime directories `~/mclovers-server/` and `~/mclovers-resources/` under the VM host user home.
6. WHEN a scheduled Deploy_Job run completes without error, THE Deploy_Job SHALL leave exactly one Screen_Session_mc running the Minecraft_Server.

### Requirement 2: Idempotent and safe deploy that never leaves the server down

**User Story:** As an operator, I want the deploy to be safe and idempotent, so that a failed or redundant deploy never takes my server permanently offline.

#### Acceptance Criteria

1. WHEN the Deploy_Job restarts the Minecraft_Server, THE Deploy_Job SHALL first stop the existing Minecraft_Server gracefully so that the Java child process of the prior Screen_Session_mc is terminated rather than orphaned.
2. WHEN the Deploy_Job has restarted the Minecraft_Server, THE Deploy_Job SHALL verify that the Minecraft_Server is listening on TCP port 25565 and UDP port 19132 before reporting success.
3. IF the Latest_Release_Artifact download fails or produces a truncated or unextractable archive, THEN THE Deploy_Job SHALL retain the currently deployed Bundle_Directory, leave the running Minecraft_Server undisturbed, and terminate with a non-zero exit status and an error indication.
4. IF the restarted Minecraft_Server does not become reachable on TCP port 25565 and UDP port 19132 within a bounded verification window, THEN THE Deploy_Job SHALL restore the previously deployed bundle, restart the Minecraft_Server from that previous bundle, and terminate with a non-zero exit status and an error indication.
5. WHERE the Latest_Release_Artifact already matches the currently deployed bundle, THE Deploy_Job SHALL skip the restart of the Minecraft_Server and report that no change was applied.
6. WHEN a Deploy_Job run terminates for any reason, THE Deploy_Job SHALL leave a running Minecraft_Server in the Screen_Session_mc.

### Requirement 3: Manual server reboot from the Jenkins web UI

**User Story:** As an operator, I want a one-click reboot of the Minecraft server from the Jenkins web UI, so that I can recover the server on demand without SSH access.

#### Acceptance Criteria

1. THE Jenkins_Container SHALL expose the Reboot_Action as a job that an authenticated operator can trigger from the Jenkins web UI.
2. WHEN the Reboot_Action is triggered, THE Reboot_Action SHALL gracefully stop the Minecraft_Server currently running in the Screen_Session_mc and start a new Minecraft_Server from the currently deployed Bundle_Directory.
3. WHEN the Reboot_Action has restarted the Minecraft_Server, THE Reboot_Action SHALL verify that the Minecraft_Server is listening on TCP port 25565 and UDP port 19132 before reporting success.
4. IF the Reboot_Action fails to bring the Minecraft_Server back to a reachable state on TCP port 25565 and UDP port 19132, THEN THE Reboot_Action SHALL terminate with a non-zero exit status and an error indication.
5. THE Reboot_Action SHALL preserve the session name `mc` and the JVM heap flag `-Xmx1024M` when starting the Minecraft_Server.

### Requirement 4: Host-bound Jenkins container without nesting or containerizing the server

**User Story:** As an operator, I want Jenkins to run in a host-bound container that acts on the host, so that automation manages the host-level server without nested containers and without containerizing Minecraft.

#### Acceptance Criteria

1. THE Jenkins_Container SHALL run as a Host_Bound_Container that interacts with the VM host filesystem and the host-level Screen_Session_mc.
2. THE Jenkins_Container SHALL refresh and restart the host-level Screen_Session_mc without nesting a Docker daemon inside the Jenkins_Container and without containerizing the Minecraft_Server.
3. WHEN the Jenkins_Container acts on the VM host, THE Jenkins_Container SHALL authenticate to the host using a dedicated credential rather than an interactive password prompt.
4. THE Minecraft_Server SHALL remain a host-level process inside the Screen_Session_mc and SHALL NOT be executed inside any Docker container.
5. WHILE the Jenkins_Container and the Nginx_Container are running, THE VM SHALL run exactly two host-bound Docker containers alongside exactly one host-level Screen_Session_mc.

### Requirement 5: Separate nginx container for website hosting

**User Story:** As an operator, I want a separate nginx container serving the ydjs-hub.me website, so that website hosting is isolated from Minecraft traffic and reuses existing certificates.

#### Acceptance Criteria

1. THE Nginx_Container SHALL run as a Host_Bound_Container that serves the `ydjs-hub.me` and `www.ydjs-hub.me` website over HTTPS.
2. THE Nginx_Container SHALL bind VM host TCP ports 80 and 443.
3. THE Nginx_Container SHALL reuse the existing TLS_Certificates located at `/etc/letsencrypt/live/ydjs-hub.me/` by mounting them into the container rather than generating new certificates.
4. THE Nginx_Container SHALL reverse-proxy website requests to the Website_Upstream at `http://127.0.0.1:5000`.
5. THE Nginx_Container SHALL NOT proxy or serve Minecraft_Server traffic on TCP port 25565 or UDP port 19132.
6. BEFORE the Nginx_Container binds VM host TCP ports 80 and 443, THE deployment SHALL disable the host-level nginx service so that host ports 80 and 443 are free for the Nginx_Container.
7. IF the Website_Upstream at `http://127.0.0.1:5000` is not reachable, THEN THE Feedback_Document SHALL record that the Website_Upstream must be started or provisioned separately, given that Minecraft_Server containerization is out of scope.

### Requirement 6: Docker and Docker Compose provisioning on the ARM host

**User Story:** As an operator, I want Docker and Docker Compose installed on the ARM VM, so that the Jenkins and nginx containers can run.

#### Acceptance Criteria

1. THE deployment SHALL install Docker Engine and Docker Compose on the VM running Ubuntu 24.04.3 LTS on aarch64.
2. THE deployment SHALL add the `ubuntu` user to the `docker` group so that the operator can manage containers without per-command elevation.
3. WHEN Docker Engine has been installed, THE deployment SHALL verify that the Docker service is active and able to run a container before proceeding to launch the Jenkins_Container and the Nginx_Container.
4. IF Docker Engine or Docker Compose installation fails, THEN THE deployment SHALL terminate with a non-zero exit status and an error indication, without disturbing the running Minecraft_Server.

### Requirement 7: Out-of-memory safety on a no-swap host

**User Story:** As an operator, I want an OOM safety margin when a second JVM is added to a no-swap box, so that adding Jenkins does not risk killing the Minecraft server.

#### Acceptance Criteria

1. THE deployment SHALL provision a swap file on the VM to provide an out-of-memory safety margin, given that the VM has no swap and now runs the Jenkins JVM alongside the Minecraft_Server JVM.
2. WHEN a swap file is provisioned, THE deployment SHALL configure the swap file so that it persists across VM reboots.
3. WHERE a swap file cannot be provisioned, THE Feedback_Document SHALL record the memory-pressure risk and the recommended swap configuration as a required manual operator action.

### Requirement 8: Non-disruption of the live server during setup

**User Story:** As an operator, I want the initial setup to leave my live server running, so that players are not disconnected while the automation is installed.

#### Acceptance Criteria

1. WHILE Docker Engine, the Jenkins_Container, and the Nginx_Container are being installed and configured, THE deployment SHALL keep the existing Minecraft_Server running in the Screen_Session_mc.
2. THE deployment SHALL preserve the existing Screen_Session_mc session name `mc`, the JVM heap flag `-Xmx1024M`, and the runtime directories `~/mclovers-server/` and `~/mclovers-resources/` throughout setup.
3. WHEN setup completes, THE deployment SHALL leave the Minecraft_Server reachable on TCP port 25565 and UDP port 19132.
4. IF a setup step would require stopping the Minecraft_Server, THEN THE deployment SHALL surface that requirement in the Feedback_Document rather than stopping the running Minecraft_Server implicitly.

### Requirement 9: Operator documentation and auditable VM interactions

**User Story:** As an operator, I want documentation of what ran on the VM and what I must do manually, so that I can complete and audit the deployment safely.

#### Acceptance Criteria

1. THE deployment SHALL produce the Feedback_Document at `devops-oci/FEEDBACK.md`.
2. THE Feedback_Document SHALL describe the commands and changes executed on the VM during this feature's setup.
3. THE Feedback_Document SHALL list the manual operator actions required to complete the deployment, including Docker installation confirmation, DNS configuration, retrieval of the Jenkins initial administrator password, Jenkins plugin and credential setup, disabling the host-level nginx service, and provisioning of secrets.
4. WHEN a command is executed against the VM, THE deployment SHALL record that interaction in the Remote_Audit_Log under `logs/remote/` so that VM interactions are auditable.
