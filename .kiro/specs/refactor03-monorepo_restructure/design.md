# Design Document

## Overview

This design relocates the entire Gradle project from the repository root into a single dedicated `server/` subdirectory and updates the two GitHub Actions workflows so they drive the build from that new location. It is a pure relocation and reference-update effort: no wrapper runtime behavior changes, the produced native bundle is byte-identical in layout, and every published release artifact keeps the same filename so the existing Oracle Cloud Infrastructure (OCI) deployment continues to pull and run it unchanged.

The core insight that keeps the change small is that the Gradle wrapper (`gradlew`, `gradlew.bat`), the settings file (`settings.gradle.kts`), the `gradle/` directory, and the `app/` module all move together as one unit. Because every path reference inside the Gradle project is relative to that unit (the wrapper resolves `gradle/wrapper/gradle-wrapper.properties` beside itself, `settings.gradle.kts` includes `app` beside itself, and `app/build.gradle.kts` uses `layout.buildDirectory`), the project is self-contained and needs no internal path edits. The only edits outside the moved tree are in the two CI workflow files, which live at the repository root under `.github/workflows/` and are not part of the Gradle project.

### Confirmed layout decisions

The following decisions were confirmed with the user and are binding for this design.

- The App_Subdirectory is named `server/`.
- The relocated set is exactly: `app/`, `gradle/`, `build/`, `gradlew`, `gradlew.bat`, `settings.gradle.kts`, `gradle.properties`, `Dockerfile`, `run.sh`, and IDE files such as `.idea/`.
- `devops-aws/` and `devops-oci/` are documentation with example scripts for later work. They are left completely untouched: no moves, no edits. They are not active build or deploy concerns in this refactor.
- Everything else stays at the repository root: `docs/`, `GwinnetMCLovers/`, `README.md`, the `*.bat` helper scripts, `.github/`, `.kiro/`, `.git/`, `.env`, `.gitignore`, `.gitattributes`.

### Requirements coverage map

| Requirement | Addressed by |
| --- | --- |
| R1 Relocate Gradle project into `server/` | Architecture, Relocation Strategy, Path-Reference Audit |
| R2 Root exposes sibling concern directories | Target Directory Layout, Relocation Strategy |
| R3 Gradle build functional from new location | Path-Reference Audit, Verification Strategy |
| R4 Test workflow references new paths | CI test.yml Changes |
| R5 Release workflow references new paths, preserves artifact names | CI release.yml Changes |
| R6 OCI deployment remains compatible | Artifact and URL Preservation, Verification Strategy |
| R7 Docker and helper scripts resolve from new location | Docker and run.sh Handling |

## Architecture

The change operates on three layers of the repository, and only the first two are modified.

1. **Filesystem layout (modified).** The Gradle project unit is moved from the repository root into `server/`. Sibling concern directories that are not part of the Gradle project stay at the root.
2. **CI configuration (modified).** `.github/workflows/test.yml` and `.github/workflows/release.yml` stay at the root but are edited so every Gradle invocation and every archive path resolves under `server/`.
3. **Gradle project internals (unchanged).** `settings.gradle.kts`, `app/build.gradle.kts`, `gradle/libs.versions.toml`, the wrapper, and `app/src/main/resources/download.properties` are moved verbatim. Their relative references remain valid because their anchor (`settings.gradle.kts` / the wrapper) moves with them.

```mermaid
graph TD
    subgraph Before["Before: Gradle project at root"]
        R1["Repository_Root"]
        R1 --> A1["app/"]
        R1 --> G1["gradle/"]
        R1 --> W1["gradlew, gradlew.bat"]
        R1 --> S1["settings.gradle.kts, gradle.properties"]
        R1 --> D1["Dockerfile, run.sh"]
        R1 --> DA1["devops-aws/, devops-oci/"]
        R1 --> DOC1["docs/, README.md, *.bat"]
        R1 --> CI1[".github/workflows/"]
    end

    subgraph After["After: Gradle project under server/"]
        R2["Repository_Root"]
        R2 --> SRV["server/"]
        SRV --> A2["app/"]
        SRV --> G2["gradle/"]
        SRV --> W2["gradlew, gradlew.bat"]
        SRV --> S2["settings.gradle.kts, gradle.properties"]
        SRV --> D2["Dockerfile, run.sh, .idea/"]
        R2 --> DA2["devops-aws/, devops-oci/ (untouched)"]
        R2 --> DOC2["docs/, GwinnetMCLovers/, README.md, *.bat"]
        R2 --> CI2[".github/workflows/ (edited)"]
    end

    CI2 -. "runs ./gradlew in" .-> SRV
```

### Why the move is behavior-preserving

The wrapper spawns the Minecraft server as a child JVM whose working directory is the Base Runtime Directory resolved to `<user.home>/mclovers`, independent of the current working directory. That resolution is unaffected by where the Gradle project lives on disk or where the bundle is unpacked. Likewise the Staging Directory resolves to `<user.home>/resources`. Relocating the source tree therefore cannot change any runtime path the wrapper computes at execution time.

## Components and Interfaces

This feature has no software components in the traditional sense. Its "interfaces" are the contracts that must remain stable across the move. Each is treated as a fixed surface that the relocation must not perturb.

### Interface 1: The Gradle invocation surface

- Before: `./gradlew <task>` run from the repository root.
- After: `./gradlew <task>` run from `server/`.
- Tasks unchanged: `test`, `jpackage` (depends on `installDist`), `clean`, `build`, `:app:run`.
- The main class stays `minecraft.wrapper.App`; the Java 21 toolchain stays pinned (R3.4).

### Interface 2: The bundle output path

- Before: `app/build/dist/mc-lovers` (relative to root).
- After: `server/app/build/dist/mc-lovers` (relative to root).
- The bundle's internal layout is unchanged, including the runtime `java` patched in by the `jpackage` task's `doLast` block at the per-OS path (`mc-lovers/runtime/bin/java` on Windows, `mc-lovers.app/Contents/runtime/bin/java` on macOS, `mc-lovers/lib/runtime/bin/java` on Linux).

### Interface 3: The release artifact and download URL surface (OCI contract)

- The seven artifact filenames are frozen: `mc-lovers-windows-x64.zip`, `mc-lovers-ubuntu-x64.tar.gz`, `mc-lovers-ubuntu-arm64.tar.gz`, `mc-lovers-macos-x64.zip`, `mc-lovers-macos-arm64.zip`, `mc-lovers-oracle-linux-x64.tar.gz`, `mc-lovers-oracle-linux-arm64.tar.gz`.
- Because a GitHub release download URL is built from the repository, the release tag, and the artifact filename, and none of those three change, both the latest-release URL form and the version-pinned form observed in `docs/current.md` (for example `.../releases/latest/download/mc-lovers-ubuntu-arm64.tar.gz`) remain byte-identical (R6.1).
- The extracted archive still exposes a single top-level `mc-lovers/` directory with a runnable `mc-lovers/bin/mc-lovers` (R6.2). This is a property of the `installDist`/`jpackage` output, which the move does not touch.

### Interface 4: The CI trigger surface

- `test.yml`: triggers on push and pull request to `main`, provisions Temurin JDK 21, marks the wrapper executable, runs `./gradlew test` (R4).
- `release.yml`: triggers on `v*` tags, builds seven platform jobs, then a gated `release` job publishes via `softprops/action-gh-release` (R5).

## Data Models

There is no persistent data model. The design does, however, work against three fixed sets, which the correctness properties later quantify over.

### The relocation manifest (moved set)

```
Manifest = {
  app/,
  gradle/,
  build/,
  gradlew,
  gradlew.bat,
  settings.gradle.kts,
  gradle.properties,
  Dockerfile,
  run.sh,
  .idea/            # IDE files, present at root per session listing
}
```

Relocation rule: for an item at `Repository_Root/<item>`, its destination is `Repository_Root/server/<item>`, preserving the relative subpath below the item.

### The untouched sibling set

```
Untouched = { devops-aws/, docs/ }        # devops-oci/ absent in the working tree; docs stays
Untouched-devops = { devops-aws/, devops-oci/ }   # per requirements glossary; both left as-is if present
```

`devops-aws/` and `devops-oci/` are documentation-only and explicitly left in place and unedited. `docs/` also stays. Any of these that exist keep their location and byte content.

### The root residue set (what remains at the root)

```
RootResidue = {
  server/,                          # the new App_Subdirectory concern
  devops-aws/, devops-oci/,         # devops concerns (untouched)
  docs/,                            # documentation concern
  GwinnetMCLovers/,                 # kept at root
  README.md,
  AGENTS.md, AGENT-kiro-cli.bat, AGENT-kiro-ide.bat, dev.bat, edu.bat,  # helper scripts / index
  .github/, .kiro/, .git/, .gradle/, logs/,
  .env, .gitignore, .gitattributes  # repo metadata
}
```

After the move, no Gradle build entry point (`gradlew`, `gradlew.bat`, `settings.gradle.kts`) exists at the root (R2.4).

Note on `.gradle/` and `logs/`: these are generated caches, not authored Gradle project sources, so they are not part of the manifest and are left where they are. They are regenerated under `server/` on the next build from that directory.

## Relocation Strategy

The relocation is performed with `git mv` for each manifest item so that git records the move as a rename, preserving file history and guaranteeing byte-identical content at the destination (R1.2). Using `git mv` rather than a plain filesystem copy avoids accidental content mutation (for example line-ending normalization) and keeps blame/history intact.

Sequence:

1. Create the `server/` directory at the repository root.
2. For each item in the manifest, `git mv <item> server/<item>`. Directories move whole (`git mv app server/app`), preserving their internal structure.
3. Do not touch `devops-aws/`, `devops-oci/`, or `docs/` (R1.4).
4. Edit only the two CI workflow files at the root (they are not in the manifest and are not moved).
5. Stage and commit as a single logical change so the tree is never left partially relocated (R1.5).

Because `settings.gradle.kts` and the wrapper move together with `app/` and `gradle/`, no reference inside the Gradle project needs editing (see the audit below). If the audit had found an intra-project absolute or root-anchored reference that could not resolve from `server/`, the strategy would be to halt and surface that specific reference rather than commit a half-moved tree (R1.5, R3.6).

## Path-Reference Audit

This audit is the heart of the risk analysis. Each file that could conceivably hold a path reference was inspected.

| File | Reference found | Resolves after move? | Action |
| --- | --- | --- | --- |
| `settings.gradle.kts` | `include("app")` and `rootProject.name` | Yes. `include("app")` is resolved relative to the settings file, which moves with `app/`. | None |
| `app/build.gradle.kts` | `layout.buildDirectory.dir("install/app/lib")`, `dir("dist")`, `project.file("bin")`, toolchain lookup | Yes. All are project-relative via `layout`/`project`; no root-anchored paths. | None |
| `gradle/libs.versions.toml` | version catalog, referenced by `libs` accessor | Yes. Discovered by Gradle relative to the settings file. | None |
| `gradle/wrapper/gradle-wrapper.properties` | wrapper distribution URL | Yes. No filesystem path to the project root. | None |
| `gradle/jpackage.gradle.kts` | deprecated placeholder, not applied | N/A. Not referenced by the active build. | None (moves as-is) |
| `gradle.properties` | toolchain auto-detect/-download flags | Yes. No paths. | None |
| `app/src/main/resources/download.properties` | download URLs and directory names for runtime dirs | Yes. Packaged as a classpath resource under `app/src/main/resources`; relative to the module, not the repo root. | None |
| `Dockerfile` | `WORKDIR /app` (container path), no host `COPY` of project files | Yes. The only path is the in-container `/app`; there is no `COPY` from the host build context, so relocating the build context does not break it. | None |
| `run.sh` | `ROOT=$(pwd)` / `pwd -W`, mounts `-v "$ROOT:/app"`, builds image with context `.` | Yes. `ROOT` is derived from the current working directory at run time, and the image is built from `.`. Run from `server/`, both resolve to `server/`. | None |

Conclusion: no intra-project reference edit is required. The relocation preserves build correctness from `server/` (R1.3, R3.x). The Gradle multi-project wiring (`rootProject.name = "minecraft-lovers"`, `include("app")`) is unaffected because `gradlew` and `settings.gradle.kts` move together and `app/` stays relative to `settings.gradle.kts`.

## CI test.yml Changes

`test.yml` stays at `.github/workflows/test.yml`. The Gradle steps are pointed at `server/`. Two equivalent techniques are available; this design uses `working-directory: server` on the Gradle run step for clarity, and targets `server/gradlew` for the executable-bit step (which runs before a `working-directory` is otherwise in effect).

Before (relevant steps):

```yaml
- name: Make gradlew executable
  run: chmod +x gradlew

- name: Run Tests
  run: ./gradlew test
```

After:

```yaml
- name: Make gradlew executable
  run: chmod +x server/gradlew

- name: Run Tests
  working-directory: server
  run: ./gradlew test
```

Unchanged: the `on:` triggers (push and pull_request to `main`), the checkout step, and the Temurin JDK 21 setup step (R4.2, R4.4). Test failures still propagate a non-zero exit and fail the job (R4.3), since that is standard Actions/Gradle behavior and the invocation semantics are unchanged.

## CI release.yml Changes

`release.yml` stays at `.github/workflows/release.yml` and keeps its structure: seven platform build jobs plus a gated `release` job. Each build job needs three edits: the executable-bit step targets `server/gradlew`, the `jpackage` step runs from `server/`, and the archive step reads the bundle from `server/app/build/dist`. Artifact filenames and upload names are unchanged (R5.4).

### Per-platform edits (pattern)

Linux/macOS jobs (Ubuntu, Oracle Linux, macOS), before:

```yaml
- name: Make gradlew executable
  run: chmod +x gradlew

- name: Build with JPackage
  run: ./gradlew jpackage

- name: Archive Bundle (Tar)
  run: |
    cd app/build/dist
    tar -czvf mc-lovers-ubuntu-x64.tar.gz mc-lovers
```

After:

```yaml
- name: Make gradlew executable
  run: chmod +x server/gradlew

- name: Build with JPackage
  working-directory: server
  run: ./gradlew jpackage

- name: Archive Bundle (Tar)
  run: |
    cd server/app/build/dist
    tar -czvf mc-lovers-ubuntu-x64.tar.gz mc-lovers
```

Windows job (no `chmod`, PowerShell archive), before/after archive step:

```yaml
# before
- name: Build with JPackage
  run: ./gradlew jpackage
- name: Archive Bundle (Zip)
  run: |
    cd app/build/dist
    Compress-Archive -Path mc-lovers -DestinationPath mc-lovers-windows-x64.zip
```

```yaml
# after
- name: Build with JPackage
  working-directory: server
  run: ./gradlew jpackage
- name: Archive Bundle (Zip)
  run: |
    cd server/app/build/dist
    Compress-Archive -Path mc-lovers -DestinationPath mc-lovers-windows-x64.zip
```

macOS jobs archive the app bundle directory `mc-lovers.app` rather than `mc-lovers`; only the `cd` path gains the `server/` prefix, the `zip -r mc-lovers-macos-*.zip mc-lovers.app` target is unchanged:

```yaml
- name: Archive Bundle (Zip)
  run: |
    cd server/app/build/dist
    zip -r mc-lovers-macos-arm64.zip mc-lovers.app
```

Oracle Linux jobs run inside the `oraclelinux:9` container and install the JDK with `dnf`; those steps are unchanged. Their `chmod +x` and archive steps take the same `server/` prefix as the other Linux jobs.

The upload path also gains the `server/` prefix so the uploaded file is found. For example:

```yaml
- name: Upload Artifact
  uses: actions/upload-artifact@v4
  with:
    name: mc-lovers-ubuntu-x64
    path: server/app/build/dist/mc-lovers-ubuntu-x64.tar.gz
```

### The archive filename table (frozen)

| Job | `cd` path after | Archive command target | Artifact filename (unchanged) |
| --- | --- | --- | --- |
| windows-x64 | `server/app/build/dist` | `mc-lovers` -> zip | `mc-lovers-windows-x64.zip` |
| ubuntu-x64 | `server/app/build/dist` | `mc-lovers` -> tar.gz | `mc-lovers-ubuntu-x64.tar.gz` |
| ubuntu-arm64 | `server/app/build/dist` | `mc-lovers` -> tar.gz | `mc-lovers-ubuntu-arm64.tar.gz` |
| macos-x64 | `server/app/build/dist` | `mc-lovers.app` -> zip | `mc-lovers-macos-x64.zip` |
| macos-arm64 | `server/app/build/dist` | `mc-lovers.app` -> zip | `mc-lovers-macos-arm64.zip` |
| oracle-linux-x64 | `server/app/build/dist` | `mc-lovers` -> tar.gz | `mc-lovers-oracle-linux-x64.tar.gz` |
| oracle-linux-arm64 | `server/app/build/dist` | `mc-lovers` -> tar.gz | `mc-lovers-oracle-linux-arm64.tar.gz` |

### The release job

The `release` job keeps its `needs:` list of all seven build jobs, so if any platform build fails the release is not published (R5.6). Its `download-artifact` steps and the `softprops/action-gh-release@v1` `files:` list reference artifact names only, not build paths, so they need no edit (R5.5). The artifact names are unchanged, so the published files and their resulting download URLs are identical to before (R5.4, R6.1).

## Docker and run.sh Handling

Both the `Dockerfile` and `run.sh` move into `server/` as part of the manifest.

- **Dockerfile.** It defines an environment image only: it installs `dos2unix`, sets `WORKDIR /app` (a container-internal path), exposes 25565, and defaults to `bash`. There is no `COPY` of host project files, so the build context location is irrelevant to correctness. Built from `server/` with `docker build -t minecraft-wrapper-dev .`, it succeeds exactly as before (R7.1).
- **run.sh.** It computes `ROOT` from `pwd` (or `pwd -W` on Windows shells) and mounts `-v "$ROOT:/app"`, then builds the image from context `.`. Run from `server/`, `ROOT` becomes the `server/` path and the mount resolves to the project tree that now lives there, so `./gradlew :app:run` inside the container finds the wrapper (R7.2, R7.3). No edit to `run.sh` is required; its self-referential design absorbs the move. If a referenced path cannot resolve, `set -euo pipefail` already forces a non-zero exit (R7.4).

## Correctness Properties

_A property is a characteristic or behavior that should hold true across all valid executions of a system-essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees._

The relocation is a filesystem transformation with strong structural invariants (completeness, content preservation, closed-set membership) and a naming contract (artifact filenames and URLs). These invariants are universally quantified over fixed sets and are well suited to property-style verification, implemented here as parameterized checks that enumerate the relevant set and assert the invariant for every element (minimum 100 iterations is not meaningful for a fixed finite manifest; the property is instead asserted exhaustively over every member of each set, which is the strongest possible form of the "for all" claim).

### Property 1: Relocation completeness

_For any_ item in the relocation manifest, after the relocation that item is absent at its original `Repository_Root/<item>` location and present at `Repository_Root/server/<item>` with its relative subpath preserved.

**Validates: Requirements 1.1, 2.1**

### Property 2: Content preservation

_For any_ file tracked in the working tree before the relocation (whether in the moved manifest or in the untouched sibling set), the file's content hash after the relocation equals its content hash before, and its path changed only by the manifest relocation rule (moved files gain the `server/` prefix; untouched files keep their exact path).

**Validates: Requirements 1.2, 1.4**

### Property 3: Root closed set with no Gradle stragglers

_For any_ entry at the `Repository_Root` after the relocation, that entry is either one of the sibling concern areas (`server/`, `devops-aws/`, `devops-oci/`, `docs/`) or an allowed repository-level metadata entry, and in particular no Gradle build entry point (`gradlew`, `gradlew.bat`, `settings.gradle.kts`) remains at the root.

**Validates: Requirements 2.3, 2.4**

### Property 4: Artifact filename preservation

_For any_ of the seven platform release jobs, the filename of the artifact it publishes equals that platform's pre-relocation filename, and the set of published filenames equals the exact expected set of seven names.

**Validates: Requirements 5.4**

### Property 5: Download URL preservation

_For any_ (platform, URL-form) pair, where URL-form is either the latest-release form or the version-pinned form, the release download URL constructed after the relocation is byte-identical to the URL constructed before, because host, release path structure, and per-platform filename are all unchanged.

**Validates: Requirements 6.1**

### Property 6: Bundle layout preservation

_For any_ produced Unix platform archive, extracting it yields a single top-level `mc-lovers/` directory that contains a runnable executable at `mc-lovers/bin/mc-lovers` with the execute permission bit set.

**Validates: Requirements 6.2**

## Error Handling

- **Partial relocation guard (R1.5, R3.6).** The move is committed as one logical unit. If the pre-commit path audit finds an intra-project reference that cannot resolve from `server/`, the relocation halts and reports that specific reference rather than committing a half-moved tree. In practice the audit found no such reference, so this guard is a safety net.
- **Build failure surfacing (R3.6).** Any `./gradlew` task run from `server/` that fails exits non-zero and prints Gradle's own failed-task indication; no partial bundle is published because the archive step only runs after a successful `jpackage`.
- **Missing-bundle guard in CI (R5.3).** If `jpackage` did not produce the bundle, the archive step's `tar`/`Compress-Archive` on a missing `mc-lovers` path fails with a non-zero exit, failing that platform job before any upload.
- **Release gating (R5.6).** The `release` job's `needs:` list ensures a single failed platform build blocks publication of the entire release.
- **OCI missing-executable guard (R6.3).** Operator-side: if `mc-lovers/bin/mc-lovers` is absent or not runnable after extraction, the run attempt halts without launching a server process. This is documented operator behavior in the deployment runbook (`docs/current.md`) and is outside this repository's build.
- **Script path resolution (R7.4).** `run.sh` uses `set -euo pipefail`, so an unresolved path or a failed `docker build` terminates the script with a non-zero exit.

## Testing Strategy

This feature is a repository restructuring and CI configuration change, not application logic. The bulk of verification is therefore build/CI smoke and integration verification, with a focused set of property-style structural checks for the invariants that must hold across the entire moved tree and the frozen naming contract.

### Manual and scripted verification (primary)

Run from `server/` after the move:

1. `./gradlew build` completes with a zero exit status (R1.3, R3.1).
2. `./gradlew test` compiles the wrapper and runs every JUnit test with a zero exit status (R3.1). The existing JUnit 4 suites (`AppTest`, `ServerConfigTest`) run unchanged.
3. `./gradlew jpackage` produces `server/app/build/dist/mc-lovers` and patches a runtime `java` into the bundle; invoking that `java --version` returns zero and, on non-Windows, the file carries the execute bit (R3.2, R3.5).
4. `./gradlew clean` removes `server/app/build` and the `dist` output (R3.3).
5. Confirm the bundle exposes `mc-lovers/bin/mc-lovers` and, on Unix, that it is executable (R6.2).
6. `docker build` from `server/` succeeds, and `run.sh` invoked from `server/` mounts the correct tree (R7.1, R7.2).

### CI integration verification

- A push or pull request to `main` exercises `test.yml` end to end, confirming Temurin JDK 21 provisioning, the `server/gradlew` executable step, and the `working-directory: server` test run (R4).
- A `v*` tag exercises `release.yml`: all seven platform jobs build and archive from `server/app/build/dist` under the frozen filenames, and the gated `release` job attaches all seven artifacts (R5). This is the authoritative check for the naming and URL contract.

### Property-style structural checks

Property-based testing is applied here in its structural form: each property is asserted exhaustively over its fixed set (the manifest, the tracked-file set, the root listing, the seven-job naming map, the URL-form matrix, the produced archives). A lightweight verification script (or a repository check step) enumerates each set and asserts the corresponding property from the Correctness Properties section:

- Property 1 and Property 3 are checked by listing the root and `server/` trees and comparing against the manifest and the root-residue allowlist.
- Property 2 is checked by recording content hashes of all tracked files before the move and re-checking them after.
- Property 4 and Property 5 are checked by parsing `release.yml` and asserting the archive/upload filenames and derived download URLs equal the frozen expected values.
- Property 6 is checked by extracting each produced Unix archive in CI and asserting the `mc-lovers/bin/mc-lovers` layout and execute bit.

Each property-style check is tagged referencing its design property, for example: **Feature: refactor03-monorepo_restructure, Property 4: Artifact filename preservation**.

### Edge and error cases (example-based)

- Simulated unresolved reference triggers the partial-relocation halt (R1.5) — verified by the audit process rather than an automated test, since `git mv` of a self-contained unit produces no such reference in practice.
- Missing bundle at archive time fails the platform job (R5.3) — relied upon via `tar`/`Compress-Archive` failure semantics.
- Absent `mc-lovers/bin/mc-lovers` halts the OCI run (R6.3) — documented operator behavior.
