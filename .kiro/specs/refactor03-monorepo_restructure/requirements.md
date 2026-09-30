# Requirements Document

## Introduction

This feature reorganizes the repository from a Gradle-project-at-root layout into a multi-directory monorepo layout, and refactors the GitHub Actions CI pipeline to match. Today the Gradle project files sit directly at the repository root (`app/`, `gradle/`, `gradlew`, `settings.gradle.kts`, `Dockerfile`, `run.sh`, and related files), mixed with devops directories (`devops-aws/`, `devops-oci/`) and documentation. The goal is to relocate all Gradle and project-build concerns into a single dedicated subdirectory so the repository root holds a small set of clearly-separated sibling concern directories (the Gradle application, Jenkins/devops, OCI/devops, docs).

The restructuring is a pure relocation and reference-update effort. The wrapper's runtime behavior, the produced native bundle, and the released artifact filenames must remain identical so that the existing Oracle Cloud Infrastructure (OCI) deployment continues to consume the same download URLs. The CI test and release workflows must continue to build, test, package, and publish successfully after the move.

## Glossary

- **Repository_Root**: The top-level directory of the git repository.
- **Gradle_Project**: The complete set of Gradle build files and wrapper source currently located at the Repository_Root, comprising `app/`, `gradle/`, `build/`, `gradlew`, `gradlew.bat`, `settings.gradle.kts`, `gradle.properties`, `Dockerfile`, `run.sh`, and IDE files such as `.idea/`.
- **App_Subdirectory**: The new dedicated Repository_Root child directory into which the Gradle_Project is relocated.
- **Concern_Directory**: A top-level Repository_Root child directory that groups one area of responsibility, for example the App_Subdirectory, the Jenkins/devops directory, the OCI/devops directory, and the docs directory.
- **Test_Workflow**: The GitHub Actions workflow defined in `.github/workflows/test.yml` that runs the Gradle test suite on pushes and pull requests targeting `main`.
- **Release_Workflow**: The GitHub Actions workflow defined in `.github/workflows/release.yml` that builds native bundles across all target platforms and publishes them to a GitHub release on `v*` tags.
- **Native_Bundle**: The portable `app-image` produced by the `jpackage` Gradle task, named `mc-lovers`.
- **Release_Artifact**: A compressed archive of a Native_Bundle attached to a GitHub release, for example `mc-lovers-ubuntu-arm64.tar.gz`.
- **Bundle_Output_Path**: The filesystem path, relative to Repository_Root, where the `jpackage` task writes the Native_Bundle. Currently `app/build/dist`.
- **OCI_Deployment**: The Oracle Cloud Infrastructure virtual machine that downloads a Release_Artifact by URL and runs the extracted Native_Bundle.
- **Gradle_Invocation**: The command used to drive the build, run from the directory containing the Gradle wrapper, such as `./gradlew test`, `./gradlew jpackage`, and `./gradlew clean`.

## Requirements

### Requirement 1: Relocate the Gradle project into a dedicated subdirectory

**User Story:** As a repository maintainer, I want all Gradle and build-related files moved under one dedicated subdirectory, so that the repository root cleanly separates the application from the devops and documentation concerns.

#### Acceptance Criteria

1. THE Repository_Restructure SHALL relocate every Gradle_Project item (`app/`, `gradle/`, `build/`, `gradlew`, `gradlew.bat`, `settings.gradle.kts`, `gradle.properties`, `Dockerfile`, `run.sh`, and IDE files such as `.idea/`) from the Repository_Root into the App_Subdirectory, such that upon completion each listed item is absent from the Repository_Root and present at the corresponding path within the App_Subdirectory.
2. THE Repository_Restructure SHALL preserve each relocated Gradle_Project item so that its directory structure and file contents at the App_Subdirectory are byte-for-byte identical to the originals, with only its location changed.
3. WHEN a relocated file contains a path reference to another relocated file, THE Repository_Restructure SHALL update that reference so that the Gradle build (`./gradlew build`) executed from the App_Subdirectory completes with a success exit code.
4. THE Repository_Restructure SHALL leave the existing Concern_Directory siblings (`devops-aws/`, `devops-oci/`, `docs/`) at the Repository_Root unchanged in location and contents.
5. IF a path reference within a relocated file cannot be updated to resolve from the App_Subdirectory, THEN THE Repository_Restructure SHALL halt without leaving the Repository_Root in a partially relocated state and SHALL produce an error indication identifying the unresolved reference.

### Requirement 2: Repository root exposes sibling concern directories

**User Story:** As a repository maintainer, I want the repository root to contain a small set of sibling concern directories, so that the application, Jenkins/devops, OCI/devops, and documentation areas are each isolated.

#### Acceptance Criteria

1. WHILE the relocation is complete, THE Repository_Root SHALL contain the App_Subdirectory as a Concern_Directory whose contents include the Gradle build entry points (`gradlew`, `gradlew.bat`, `settings.gradle.kts`).
2. WHILE the relocation is complete, THE Repository_Root SHALL retain a distinct Concern_Directory for Jenkins/devops content and a distinct Concern_Directory for OCI/devops content, each isolated from the App_Subdirectory.
3. WHILE the relocation is complete, THE Repository_Root SHALL contain exactly the four sibling Concern_Directory areas for the Gradle application, Jenkins/devops, OCI/devops, and documentation, plus repository-level metadata that is not part of any Gradle_Project.
4. THE Repository_Root SHALL NOT contain any Gradle build entry point (`gradlew`, `gradlew.bat`, `settings.gradle.kts`) after the relocation is complete.

### Requirement 3: Gradle build remains functional from the new location

**User Story:** As a developer, I want the Gradle build commands to keep working after the move, so that I can test, package, and clean the project without changing my workflow beyond the new directory.

#### Acceptance Criteria

1. WHEN a Gradle_Invocation of `./gradlew test` is run from the App_Subdirectory, THE Gradle_Project SHALL compile the wrapper sources, execute every JUnit test case in the test suite, and report a successful build with a zero exit status.
2. WHEN a Gradle_Invocation of `./gradlew jpackage` is run from the App_Subdirectory, THE Gradle_Project SHALL produce the Native_Bundle named `mc-lovers` in the packaging output directory and report a successful build with a zero exit status.
3. WHEN a Gradle_Invocation of `./gradlew clean` is run from the App_Subdirectory, THE Gradle_Project SHALL remove the Gradle build output directory and the packaging output directory so that neither remains present, and report a successful build with a zero exit status.
4. THE Gradle_Project SHALL retain the main class `minecraft.wrapper.App` and the Java 21 toolchain setting after relocation.
5. WHEN a Gradle_Invocation of `./gradlew jpackage` completes from the App_Subdirectory, THE Gradle_Project SHALL place within the Native_Bundle runtime a `java` executable that exists, carries execute permission on non-Windows systems, and returns a zero exit status when invoked to report its version.
6. IF any Gradle_Invocation run from the App_Subdirectory fails to complete its task, THEN THE Gradle_Project SHALL terminate with a non-zero exit status and emit a build failure indication identifying the failed task, without producing a partial Native_Bundle.

### Requirement 4: Test workflow references the new paths

**User Story:** As a maintainer, I want the CI test workflow to run against the relocated Gradle project, so that pushes and pull requests to main continue to be validated.

#### Acceptance Criteria

1. THE Test_Workflow SHALL invoke `./gradlew test` resolved from the App_Subdirectory rather than from the Repository_Root.
2. WHEN a push targets the `main` branch or a pull request targets the `main` branch, THE Test_Workflow SHALL execute the relocated Gradle test suite and record the run outcome as a passed or failed job status observable in the workflow run.
3. IF the Gradle test suite reports one or more failing tests, THEN THE Test_Workflow SHALL exit with a non-zero status and mark the workflow run as failed.
4. WHILE preparing to run the test suite, THE Test_Workflow SHALL provision a Temurin distribution of Java 21 and set the Gradle wrapper as executable before invoking `./gradlew test`.

### Requirement 5: Release workflow references the new paths and preserves artifact names

**User Story:** As a maintainer, I want the CI release workflow to build and publish bundles from the relocated project, so that tagged releases keep producing the same downloadable artifacts.

#### Acceptance Criteria

1. THE Release_Workflow SHALL invoke `./gradlew jpackage` resolved from the App_Subdirectory on each supported platform (Windows x64, Ubuntu x64, Ubuntu ARM64, macOS x64, macOS ARM64, Oracle Linux x64, Oracle Linux ARM64).
2. WHEN a per-platform build creates its archive, THE Release_Workflow SHALL locate the Native_Bundle at the relocated Bundle_Output_Path under the App_Subdirectory.
3. IF the Native_Bundle is not present at the relocated Bundle_Output_Path when a per-platform build attempts to archive it, THEN THE Release_Workflow SHALL fail that platform's job with a non-zero status rather than publishing an empty or partial Release_Artifact.
4. THE Release_Workflow SHALL publish each Release_Artifact under the same filename used before the relocation, including `mc-lovers-ubuntu-arm64.tar.gz`, `mc-lovers-ubuntu-x64.tar.gz`, `mc-lovers-windows-x64.zip`, `mc-lovers-macos-x64.zip`, `mc-lovers-macos-arm64.zip`, `mc-lovers-oracle-linux-x64.tar.gz`, and `mc-lovers-oracle-linux-arm64.tar.gz`.
5. WHEN a `v*` tag is pushed and every per-platform build has produced its Release_Artifact, THE Release_Workflow SHALL attach every Release_Artifact to the resulting GitHub release.
6. IF any per-platform build fails, THEN THE Release_Workflow SHALL NOT publish the GitHub release.

### Requirement 6: OCI deployment remains compatible

**User Story:** As an operator, I want the OCI deployment to keep working unchanged, so that I can pull and run the released bundle without editing my deployment commands.

#### Acceptance Criteria

1. THE Release_Artifact download URLs referenced by the OCI_Deployment SHALL remain unchanged after the relocation, retaining the same host, path structure, and per-platform artifact filename (including `mc-lovers-ubuntu-arm64.tar.gz`) for both the latest-release URL and version-pinned release URL forms.
2. WHEN the OCI_Deployment extracts a downloaded Release_Artifact, THE extracted content SHALL contain a single top-level `mc-lovers` directory that exposes a runnable executable at `mc-lovers/bin/mc-lovers`, with the executable permission bit set on Unix targets, as it did before the relocation.
3. IF the OCI_Deployment extracts a Release_Artifact and no runnable executable is present at `mc-lovers/bin/mc-lovers`, THEN THE OCI_Deployment SHALL halt the run attempt without launching a server process and surface an indication that the expected executable is missing or not runnable.

### Requirement 7: Docker and helper scripts resolve from the new location

**User Story:** As a developer, I want the Docker environment and helper scripts to run correctly after the move, so that the containerized build workflow stays intact.

#### Acceptance Criteria

1. WHEN the Docker image is built from the relocated `Dockerfile`, THE Docker build SHALL complete with a non-zero exit only on failure and otherwise produce a tagged image available for use, using the relocated build context under the App_Subdirectory.
2. WHILE a helper script (`run.sh`) relocated to the App_Subdirectory mounts or references a project path, THE script SHALL resolve that path to the corresponding location under the App_Subdirectory such that the referenced path exists at run time.
3. IF a relocated script references the Gradle wrapper, THEN THE script SHALL invoke the wrapper at its new App_Subdirectory location.
4. IF a relocated Docker build or helper script cannot resolve a referenced project path from the App_Subdirectory, THEN it SHALL terminate with a non-zero exit status and surface an indication identifying the unresolved path.
