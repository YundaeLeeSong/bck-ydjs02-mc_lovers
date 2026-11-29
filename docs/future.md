# Future Reference: Jenkins Deployment Patterns

This document records the two distinct Jenkins deployment patterns used in this project so future refactors (refactor06 and beyond) can build on the right foundation without rediscovering why each pattern exists.

---

## Pattern A: Docker-outside-of-Docker (AWS, devops-aws/)

### What it is

Jenkins manages **sibling Docker containers** on the same EC2 host. The Jenkins container is given access to the host Docker daemon by mounting the Docker socket into the container. Jenkins then issues `docker build`, `docker stop`, and `docker run` commands that run on the host as if they were native Docker commands.

### Why it was used on AWS

The Jenkins job on AWS had to:

- Build the backend application Docker image (`docker build`)
- Stop the running backend container (`docker stop`)
- Start the new backend container with the updated image (`docker run`)

All of these are Docker operations on sibling containers. DooD is the correct pattern when Jenkins's deploy target is another container.

### Key artifacts

```
devops-aws/jenkins/Dockerfile
  FROM jenkins/jenkins:lts-alpine
  USER root
  RUN apk add --no-cache docker-cli docker-compose   <- DooD tooling installed
  RUN apk add --no-cache nodejs npm aws-cli
  COPY plugins.txt /usr/share/jenkins/ref/plugins.txt
  RUN jenkins-plugin-cli --plugin-file ...
  USER jenkins

devops-aws/jenkins/docker-compose.jenkins.yml
  volumes:
    - /var/run/docker.sock:/var/run/docker.sock      <- host socket mounted in
    - jenkins_home:/var/jenkins_home
  environment:
    - JAVA_OPTS=-Djenkins.install.runSetupWizard=false
```

### Why DooD requires docker-cli inside the image

Without `docker-cli` installed inside the Jenkins container, the `docker` command does not exist in the container's PATH. Mounting the socket alone is not enough -- the CLI binary must also be present to talk to the daemon through it. `docker-compose` is installed for the same reason: the Jenkinsfile uses `docker compose` commands.

### Tradeoffs

- Simple for container-to-container deploy workflows.
- The mounted socket gives Jenkins full host Docker access -- broad privilege.
- Not suitable when the deploy target is a host process rather than a container.

---

## Pattern B: SSH-back-to-host (OCI, devops-oci/)

### What it is

Jenkins manages a **host process** (the Minecraft `mc` screen session) by SSHing from the Jenkins container back to the VM host as `ubuntu`. The deploy script `mc-deploy.sh` runs on the host directly. Jenkins never touches Docker.

### Why it was used on OCI

The Jenkins job on OCI has to:

- Download a new release archive from GitHub
- Gracefully stop the host `screen` session named `mc`
- Swap the bundle directory and relaunch the server

All of these are host-level operations on a process that is not containerized. There are no sibling containers to manage. Mounting the Docker socket would give Jenkins unnecessary host Docker access without any benefit. SSH-back-to-host is the correct pattern when the deploy target is a host process.

### Key artifacts

```
devops-oci/docker/Dockerfile
  FROM jenkins/jenkins:lts-jdk21
  # NO docker-cli, NO docker-compose, NO socket mount
  # plugins only + JCasC YAML + Groovy init script
  USER root
  RUN jenkins-plugin-cli --plugin-file ...
  COPY docker/jenkins.yaml /var/jenkins_home/casc_configs/
  COPY docker/init.groovy.d/ /var/jenkins_home/init.groovy.d/
  USER jenkins
  ENV CASC_JENKINS_CONFIG=...
  ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Duser.timezone=UTC"

devops-oci/docker/compose.yaml
  jenkins:
    build: { context: .., dockerfile: docker/Dockerfile }
    # NO ports: block (Jenkins reached via nginx reverse proxy)
    # NO /var/run/docker.sock mount
    extra_hosts: host.docker.internal:host-gateway  <- for SSH back to host
  nginx:
    proxy_pass http://jenkins:8080                  <- service-name DNS
    ports: 80:80, 443:443
```

### How the SSH path works

```
Jenkins container
  -> ssh ubuntu@host.docker.internal
       (host.docker.internal resolves to host gateway via extra_hosts)
  -> sshd on the VM host (port 22)
  -> ~/deploy/mc-deploy.sh --deploy | --reboot
  -> screen session "mc" (the Minecraft server)
```

The deploy keypair `mc-oci-deploy` has its public half in `~ubuntu/.ssh/authorized_keys`. The private half is stored as a Jenkins credential (`mc-oci-deploy-key`) and never committed.

### Why no DooD

DooD is for managing containers. The OCI deploy target is a host `screen` session -- a plain Unix process. Mounting the Docker socket would add attack surface with zero benefit. SSH-back-to-host is both narrower in privilege (the deploy key can be restricted with `command=` in `authorized_keys`) and more directly expressive of what the job actually does.

### Tradeoffs

- Requires an SSH keypair and `authorized_keys` setup (one-time operator step).
- The deploy key should be restricted with `command=~/deploy/mc-deploy.sh ...` and `from=172.17.0.0/16` in `authorized_keys` for tighter security (see devops-oci/FEEDBACK.md, section C).
- Jenkins has no Docker access at all -- it cannot inspect or restart its own sibling nginx container. That is intentional and acceptable for this workflow.

---

## Side-by-side comparison

| Dimension | AWS (DooD) | OCI (SSH-back-to-host) |
| --- | --- | --- |
| Deploy target | Docker containers (backend) | Host process (screen session) |
| Jenkins accesses host via | `/var/run/docker.sock` mount | SSH keypair |
| docker-cli in Jenkins image | Yes (required) | No (not needed) |
| docker-compose in Jenkins image | Yes (required) | No (not needed) |
| Jenkins port published to host | Yes (9090:8080) | No (nginx proxies it) |
| Jenkins UI access | Direct on host port 9090 | Via nginx HTTPS on 443 |
| Setup wizard | Skipped via JAVA_OPTS | Skipped via JAVA_OPTS + JCasC |
| Plugin install | Build-time (jenkins-plugin-cli) | Build-time (jenkins-plugin-cli) |
| Job/credential config | Manual UI (AWS) | JCasC YAML + Groovy init (OCI) |
| Host privilege level | Full Docker daemon access | SSH to one user, script-limited |
| Secrets in compose | `.env` file (EC2) | `.env` file (OCI) |

---

## What a future refactor06 might add

If the OCI setup ever needs Jenkins to manage Docker containers (e.g. to containerize the website upstream at `:5000`), the pattern would evolve:

- Add `/var/run/docker.sock:/var/run/docker.sock` back to `compose.yaml`.
- Add `docker-cli` to the OCI Dockerfile.
- The SSH deploy path for the Minecraft server would stay unchanged alongside it.

This would make OCI a hybrid of both patterns, which is valid as long as the intent of each path is kept clear in the Jenkinsfiles.

If the deploy target ever moves fully into a container (Minecraft containerized), the SSH path could be replaced with DooD entirely and `mc-deploy.sh` would become a Docker entrypoint or Compose service -- but that would require careful handling of the `screen` session, world data persistence, and the per-OS runtime directory that the current wrapper depends on.
