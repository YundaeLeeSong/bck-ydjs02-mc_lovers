# TODO: Deferred Upgrades and Follow-Up Items

This file tracks non-blocking maintenance advisories and follow-up improvements observed after the `v3.0.1` release and
`refactor06-containerized-tls` rollout (`2026-12-03 UTC`). Completed OCI TLS containerization work is recorded
separately in `devops-oci/TODO.md`.

---

## 1. Upgrade Purpur Server Beyond `1.21.4` (`1.21.5+`)

### Purpur protocol advisory

`ViaVersion 5.12.3` logs the following security advisory on every startup against the pinned `Purpur 1.21.4` backend:

```text
[ViaVersion] The Vanilla protocol of Minecraft 1.20.5-1.21.4 is exploitable easily.
Please consider updating your server to at least 1.21.5.
```

The wrapper currently pins `server.url` to `1.21.4` in `server/app/src/main/resources/download.properties`
(`purpur-1.21.4-2416.jar`).

### Purpur upgrade plan

- Back up `~/mclovers-server/world`, `~/mclovers-server/world_nether`, and `~/mclovers-server/world_the_end` on the OCI
  VM before upgrading (Minecraft world schema upgrades are one-way).
- Select the target Purpur release (`1.21.5` or newer stable build supported by `Geyser-Spigot`, `Floodgate`,
  `ViaVersion`, and `ViaBackwards`).
- Update `server.url` in `server/app/src/main/resources/download.properties`.
- Test locally with `./gradlew clean test` and a staging run, then tag a new release and roll out via Jenkins
  `Deploy_Job`.

| File | Purpur upgrade change |
| --- | --- |
| `server/app/src/main/resources/download.properties` | Bump `server.url` from `1.21.4` to target Purpur version |
| `devops-oci/README.md` | Update `Current Live State` server version snapshot |

### Purpur acceptance criteria

- [ ] World directories backed up prior to upgrade on the OCI VM.
- [ ] Server boots cleanly on Purpur `1.21.5+` without the `1.20.5-1.21.4` `ViaVersion` protocol advisory.
- [ ] Both Java Edition (`TCP 25565`) and Bedrock Edition (`TCP/UDP 19132`) clients connect and load existing worlds.

---

## 2. Upgrade Java Runtime from JDK 21 to JDK 25+

### Java 21 deprecation notice

`ViaVersion 5.12.3` logs the following deprecation notice on startup:

```text
[ViaVersion] Please update your Java runtime to at least Java 25 (your version is 21).
[ViaVersion] At some point in the future, ViaVersion will no longer be compatible with this version of Java.
```

Both the Gradle toolchain (`server/app/build.gradle.kts`) and all seven CI build jobs in
`.github/workflows/release.yml` currently build and bundle JDK 21 via `jpackage`.

### Java 25 upgrade plan

- Confirm Gradle compatibility with JDK 25 (upgrade Gradle wrapper if needed).
- Update `JavaLanguageVersion.of(21)` to `25` in `server/app/build.gradle.kts`.
- Update `java-version: '21'` and `java-21-openjdk-*` packages across all seven platform jobs in
  `.github/workflows/release.yml` (verify JDK 25 package availability on `oraclelinux:9` containers).
- Update JDK prerequisite notes in `README.md`.

| File | Java 25 upgrade change |
| --- | --- |
| `server/app/build.gradle.kts` | Bump `java.toolchain.languageVersion` from `21` to `25` |
| `.github/workflows/release.yml` | Update `setup-java` and Oracle Linux container JDK packages to `25` |
| `README.md` | Update JDK prerequisite and runtime version notes |

### Java 25 acceptance criteria

- [ ] `./gradlew clean test jpackage` succeeds locally on JDK 25.
- [ ] All seven platform jobs in `.github/workflows/release.yml` build green on a release tag.
- [ ] Live OCI VM boots `mc-lovers` on Java 25 with no `ViaVersion` Java-version warning.

---

## 3. Resolve Gradle 10 Deprecation Warnings

### Gradle deprecation notice

Running `./gradlew clean test jar` on Gradle `9.2.0` reports:

```text
Deprecated Gradle features were used in this build, making it incompatible with Gradle 10.
```

### Gradle cleanup plan

- Run `./gradlew check --warning-mode all` inside `server/` to list each deprecated API usage.
- Update `server/app/build.gradle.kts` and `server/gradle/jpackage.gradle.kts` to remove deprecated calls ahead of any
  Gradle 10 upgrade.

- [ ] `./gradlew clean test --warning-mode fail` completes with zero deprecation warnings.

---

## 4. Optional: Configure TLS for Geyser NetherNet Built-In Signaling

### Geyser signaling transport note

`plugins/Geyser-Spigot/config.yml` currently leaves `bedrock.signaling.builtin.https.certificate` and `private-key`
empty, serving built-in NetherNet signaling over plain HTTP on `TCP 19132`. This works reliably, but Bedrock clients
may display a trust-on-first-use prompt on initial connection.

### Geyser TLS plan

- Optionally point Geyser's `bedrock.signaling.builtin.https` fields to a readable PEM certificate chain and key (for
  example exported from the `docker_certs` volume for `ydjs-hub.me` on renewal, or via a dedicated renewal hook) if
  removing the client trust prompt becomes desirable.

- [ ] `https://ydjs-hub.me:19132/` serves a valid TLS certificate matching the configured domain (if enabled).

---

## 5. Repository Housekeeping

- [ ] Remove temporary local debug screenshots (`Screenshot_20261202_222208_Minecraft.jpg` and
      `Screenshot_20261202_224650_Minecraft.jpg`) before committing.
- [ ] Commit remaining local `devops-oci/` updates (`compose.yaml`, `jenkins.yaml`, `rebuild-containers.sh`,
      `mc-deploy.sh`, `README.md`, `TODO.md`, and deletion of `nginx/ydjs-hub.me.conf`).
