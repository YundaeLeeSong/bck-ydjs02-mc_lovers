# Custom Jenkins image for the OCI ARM A1 VM (refactor05-oci_jenkins_scripted_setup).
#
# Build context: devops-oci/ (one level up from this file, set in compose.yaml).
# This means COPY paths are relative to devops-oci/, allowing access to both
# docker/ and jenkins/ subdirectories without symlinks.
#
# What this image bakes in:
#   - All required plugins (pre-installed at build time, no wizard install step)
#   - JCasC YAML (admin user, Jenkins URL, pipeline jobs via job-dsl)
#   - Groovy init script for the SSH deploy credential (handles multiline PEM)
#   - JAVA_OPTS with wizard-skip and UTC timezone flags
#
# Requirement refs: 1.1, 1.2, 1.4, 1.5, 6.1, 6.2

# 1. No --platform flag: Docker on the arm64 VM builds a native arm64 image via
#    manifest selection (Requirement 6.1, 6.2).
FROM jenkins/jenkins:lts-jdk21

# 2. Root access required for jenkins-plugin-cli.
USER root

# 3. Pre-install all plugins listed in plugins.txt at build time so no plugin
#    installation is needed at container startup (Requirement 1.2).
#    Build context is devops-oci/, so the path jenkins/plugins.txt resolves
#    correctly (design: build-context decision).
COPY jenkins/plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt

# 4. Embed the JCasC YAML so configuration-as-code finds it on every start
#    (Requirement 1.5).
COPY docker/jenkins.yaml /var/jenkins_home/casc_configs/jenkins.yaml

# 5. Embed the Groovy init script for the SSH deploy credential. This runs at
#    every Jenkins startup and is the reliable path for multiline PEM keys that
#    cannot be safely passed through environment variables (Requirement 1.7).
COPY docker/init.groovy.d/ /var/jenkins_home/init.groovy.d/

# 6. Return to the jenkins user for runtime.
USER jenkins

# 7. Tell JCasC where to find its configuration file (Requirement 1.5).
ENV CASC_JENKINS_CONFIG=/var/jenkins_home/casc_configs/jenkins.yaml

# 8. Skip the setup wizard and pin timezone to UTC so Deploy_Job's
#    cron(0 0 * * *) evaluates at 00:00 UTC (Requirements 1.4, 2.3).
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"
