# Implementation Plan: refactor03-monorepo_restructure

## Overview

This plan relocates the entire Gradle project into a new `server/` subdirectory using `git mv` so history and byte content are preserved, then edits only the two GitHub Actions workflow files at the repository root so every Gradle invocation and archive path resolves under `server/`. The wrapper runtime, the produced native bundle layout, and the frozen release artifact filenames stay identical, keeping the existing OCI deployment compatible.

Work proceeds in incremental, verifiable steps: capture a pre-move content-hash snapshot, perform the move as one logical unit, audit intra-project references, edit `test.yml` and `release.yml`, then verify the build/test/package/clean cycle, the bundle layout, the frozen artifact names and URLs, and the Docker/`run.sh` paths. The six correctness properties from the design are reflected as exhaustive structural verification sub-tasks.

## Tasks

- [x] 1. Capture pre-move baseline for content preservation
  - [x] 1.1 Record content-hash snapshot of all tracked files
    - From the repository root, enumerate every git-tracked file (`git ls-files`) and record a content hash per path into a baseline manifest (for example `sha256` per path) so the post-move state can be compared byte-for-byte.
    - Also record the current root directory listing to establish the "before" root set.
    - _Requirements: 1.2, 1.4_

- [x] 2. Relocate the Gradle project into `server/`
  - [x] 2.1 Create `server/` and git mv each manifest item
    - Create the `server/` directory at the repository root.
    - For each manifest item run `git mv <item> server/<item>`: `app/`, `gradle/`, `build/`, `gradlew`, `gradlew.bat`, `settings.gradle.kts`, `gradle.properties`, `Dockerfile`, `run.sh`, and IDE files such as `.idea/`.
    - Move directories whole so internal structure and relative subpaths are preserved.
    - Do NOT touch `devops-aws/`, `devops-oci/`, or `docs/`.
    - Stage the move so the tree is committed as a single logical change (never left partially relocated).
    - _Requirements: 1.1, 1.2, 1.4, 1.5, 2.1, 2.2, 2.3_

  - [x] 2.2 Audit intra-project path references from the new location
    - Inspect each moved file that could hold a path reference (`settings.gradle.kts` `include("app")`/`rootProject.name`, `app/build.gradle.kts` `layout`/`project.file` paths and toolchain, `gradle/libs.versions.toml`, `gradle/wrapper/gradle-wrapper.properties`, `gradle.properties`, `app/src/main/resources/download.properties`, `Dockerfile` `WORKDIR`, `run.sh` `ROOT`/mount/context).
    - Confirm every reference resolves relative to the moved unit; if any reference cannot resolve from `server/`, halt and surface that specific reference rather than proceeding with a half-moved tree.
    - _Requirements: 1.3, 1.5, 3.4, 3.6_

- [x] 3. Edit the CI test workflow for the new paths
  - [x] 3.1 Point `test.yml` Gradle steps at `server/`
    - In `.github/workflows/test.yml`, change the executable-bit step to `chmod +x server/gradlew`.
    - Change the test run step to use `working-directory: server` with `./gradlew test`.
    - Leave the `on:` triggers (push and pull_request to `main`), the checkout step, and the Temurin JDK 21 setup step unchanged.
    - _Requirements: 4.1, 4.2, 4.3, 4.4_

- [x] 4. Edit the CI release workflow for the new paths
  - [x] 4.1 Update the Linux/macOS platform build jobs
    - In `.github/workflows/release.yml`, for the Ubuntu x64, Ubuntu ARM64, Oracle Linux x64, Oracle Linux ARM64, macOS x64, and macOS ARM64 jobs: set `chmod +x server/gradlew`, run `jpackage` with `working-directory: server`, and `cd server/app/build/dist` in the archive step.
    - Keep the tar/zip targets frozen: Linux jobs archive `mc-lovers` to `.tar.gz`; macOS jobs archive `mc-lovers.app` to `.zip`. Prefix each upload `path:` with `server/app/build/dist/`.
    - Leave the Oracle Linux `dnf` JDK install steps unchanged.
    - _Requirements: 5.1, 5.2, 5.4_

  - [x] 4.2 Update the Windows platform build job
    - In the windows-x64 job (no `chmod`), run `jpackage` with `working-directory: server` and `cd server/app/build/dist` before `Compress-Archive -Path mc-lovers -DestinationPath mc-lovers-windows-x64.zip`.
    - Prefix the upload `path:` with `server/app/build/dist/`.
    - _Requirements: 5.1, 5.2, 5.4_

  - [x] 4.3 Confirm the gated release job needs no path edits
    - Verify the `release` job keeps its `needs:` list of all seven build jobs and that its `download-artifact` steps and `softprops/action-gh-release` `files:` list reference artifact names only (not build paths), so no edit is required.
    - _Requirements: 5.3, 5.5, 5.6_

- [x] 5. Checkpoint - Verify workflow edits are internally consistent
  - Ensure all tests pass, ask the user if questions arise.

- [x] 6. Verify the Gradle build cycle from `server/`
  - [x] 6.1 Run build and test from `server/`
    - From `server/`, run `./gradlew build` and `./gradlew test`; confirm the wrapper sources compile, every JUnit case runs, and each reports a zero exit status.
    - _Requirements: 1.3, 3.1_

  - [x] 6.2 Run jpackage and verify the bundled runtime java
    - From `server/`, run `./gradlew jpackage`; confirm the `mc-lovers` Native_Bundle is produced at `server/app/build/dist` and that the patched runtime `java` exists, carries the execute bit on non-Windows, and returns zero when invoked with `--version`.
    - _Requirements: 3.2, 3.5_

  - [x] 6.3 Run clean from `server/`
    - From `server/`, run `./gradlew clean`; confirm the Gradle build output directory and the `dist` packaging output are both removed and a zero exit status is reported.
    - _Requirements: 3.3, 3.6_

  - [x] 6.4 Property test - Relocation completeness
    - **Property 1: Relocation completeness**
    - **Validates: Requirements 1.1, 2.1**
    - Enumerate the relocation manifest and assert each item is absent at `Repository_Root/<item>` and present at `Repository_Root/server/<item>` with relative subpath preserved.

  - [x] 6.5 Property test - Content preservation
    - **Property 2: Content preservation**
    - **Validates: Requirements 1.2, 1.4**
    - Re-hash every tracked file and assert each hash equals its pre-move baseline (task 1.1), with paths changed only by the manifest rule (moved files gain `server/`; untouched files unchanged).

  - [x] 6.6 Property test - Root closed set with no Gradle stragglers
    - **Property 3: Root closed set with no Gradle stragglers**
    - **Validates: Requirements 2.3, 2.4**
    - List the repository root and assert every entry is a sibling concern area (`server/`, `devops-aws/`, `devops-oci/`, `docs/`) or allowed repo-level metadata, and that no `gradlew`, `gradlew.bat`, or `settings.gradle.kts` remains at the root.

- [x] 7. Verify the bundle layout and OCI compatibility
  - [x] 7.1 Confirm bundle exposes the runnable executable
    - Inspect the produced bundle and confirm a single top-level `mc-lovers/` directory exposing `mc-lovers/bin/mc-lovers`, with the execute permission bit set on Unix targets.
    - _Requirements: 6.2, 6.3_

  - [x] 7.2 Property test - Bundle layout preservation
    - **Property 6: Bundle layout preservation**
    - **Validates: Requirements 6.2**
    - For each produced Unix platform archive, extract it and assert a single top-level `mc-lovers/` directory containing a runnable `mc-lovers/bin/mc-lovers` with the execute bit set.

  - [x] 7.3 Property test - Artifact filename preservation
    - **Property 4: Artifact filename preservation**
    - **Validates: Requirements 5.4**
    - Parse `release.yml` and assert each of the seven platform jobs publishes its frozen filename and that the published set equals the exact expected seven names (`mc-lovers-windows-x64.zip`, `mc-lovers-ubuntu-x64.tar.gz`, `mc-lovers-ubuntu-arm64.tar.gz`, `mc-lovers-macos-x64.zip`, `mc-lovers-macos-arm64.zip`, `mc-lovers-oracle-linux-x64.tar.gz`, `mc-lovers-oracle-linux-arm64.tar.gz`).

  - [x] 7.4 Property test - Download URL preservation
    - **Property 5: Download URL preservation**
    - **Validates: Requirements 6.1**
    - For each (platform, URL-form) pair (latest-release and version-pinned), assert the constructed release download URL is byte-identical to the pre-relocation URL because host, release path structure, and filename are unchanged.

- [x] 8. Verify Docker and helper script resolution from `server/`
  - [x] 8.1 Verify docker build and run.sh from `server/`
    - Build the relocated `Dockerfile` from `server/` (context `.`) and confirm it produces a tagged image and exits non-zero only on failure.
    - Run `run.sh` from `server/` and confirm `ROOT` resolves to the `server/` tree, the `-v "$ROOT:/app"` mount references an existing path, and the Gradle wrapper is invoked at its new `server/` location.
    - _Requirements: 7.1, 7.2, 7.3, 7.4_

- [x] 9. Final checkpoint - Ensure all verification passes
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for a faster MVP; they implement the design's structural (property-style) checks asserted exhaustively over each fixed set.
- Each task references specific requirements for traceability; property tasks additionally reference their design property number.
- The relocation is committed as a single logical unit so the tree is never left partially moved (R1.5); the reference audit (2.2) is the safety net that halts on an unresolvable reference.
- Verification tasks rely on standard Gradle/Actions failure semantics for the missing-bundle and build-failure guards (R3.6, R5.3, R5.6).

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["2.1"] },
    { "id": 2, "tasks": ["2.2", "3.1", "4.1", "4.2"] },
    { "id": 3, "tasks": ["4.3", "6.1"] },
    { "id": 4, "tasks": ["6.2", "6.3", "6.4", "6.5", "6.6"] },
    { "id": 5, "tasks": ["7.1", "7.3", "7.4", "8.1"] },
    { "id": 6, "tasks": ["7.2"] }
  ]
}
```
