# Found: AWS / Docker / Jenkins Context

Collected deployment and CI/CD context extracted from the **PEP-Team02-TheDJs** Todo Management Application (Java 21 / Spring Boot backend + Angular frontend). Every file here is a verbatim copy of an artifact from the original project, grouped by concern so it can be reused as a deployment guide elsewhere. The original project was not modified.

## Architecture at a glance

- **Local:** Docker Compose runs two containers (Spring Boot backend + Angular/Nginx frontend) on one network. Nginx reverse-proxies `/api/*` to the backend, so the browser sees a single origin (no CORS).
- **Production (AWS):** Angular build is uploaded to an **S3** static website; the Spring Boot backend runs in a Docker container on an **EC2** instance. The browser loads from S3 and calls EC2 directly, so **CORS** must be configured on the backend.
- **CI/CD:** **Jenkins** runs in its own container on the same EC2 host (Docker-outside-of-Docker via the mounted host socket). Its pipeline checks out the repo, builds/tests backend and frontend, redeploys the backend container, and syncs the frontend build to S3.

## Folder map

### `docker/` — Local containerization

| File | Origin in project | Purpose |
| --- | --- | --- |
| `docker-compose.yml` | `docker-compose.yml` (root) | Orchestrates backend + frontend services, network, and `todo-data` volume |
| `LOCAL-DEPLOY.md` | `LOCAL-DEPLOY.md` (root) | Full local Docker guide: Nginx config, env vars, multi-stage builds, ports |
| `backend/Dockerfile` | `spring-todo-backend/Dockerfile` | Multi-stage build (`gradle:8-jdk21` -> `eclipse-temurin:21-jre-alpine`) |
| `backend/.dockerignore` | `spring-todo-backend/.dockerignore` | Excludes build/, .gradle/, todo.db, IDE files |
| `frontend/Dockerfile` | `angular-todo-frontend/Dockerfile` | Multi-stage build (`node:22-alpine` -> `nginx:alpine`) |
| `frontend/.dockerignore` | `angular-todo-frontend/.dockerignore` | Excludes node_modules/, dist/, .angular/ |
| `frontend/nginx.conf` | `angular-todo-frontend/nginx.conf` | Static serving + `/api/*` reverse proxy + SPA fallback |
| `02-DockerOutsideOfDocker.png` | `docs/images/` | Diagram: Jenkins managing sibling containers via host Docker socket |

### `aws/` — Cloud infrastructure (S3 + EC2)

| File | Origin in project | Purpose |
| --- | --- | --- |
| `REMOTE-DEPLOY.md` | `REMOTE-DEPLOY.md` (root) | Production S3 + EC2 guide: CORS, bucket policy, systemd service, checklist |
| `ec2-setup-script.sh` | `docs/images/script_used_on_server.sh` | EC2 bootstrap: swap, Docker, Compose/Buildx, AWS CLI, `.env`, clone, start Jenkins |
| `phase-8-cloud-infrastructure.md` | `docs/module/appendix/phase-8.md` | Requirements for provisioning S3 (frontend) and EC2 (backend) |
| `01-deployment.png` | `docs/images/` | Deployment architecture diagram |
| `frontend-runtime-config/config.json` | `angular-todo-frontend/public/config.json` | Runtime `apiUrl` (empty locally; Jenkins rewrites with EC2 IP for S3) |
| `frontend-runtime-config/app-config.ts` | `angular-todo-frontend/src/app/app-config.ts` | Explains how `config.json` drives local-vs-production API routing |

### `jenkins/` — CI/CD pipeline

| File | Origin in project | Purpose |
| --- | --- | --- |
| `Jenkinsfile` | `jenkins/Jenkinsfile` | Declarative pipeline: Checkout, Load Config, Build/Test backend, Build frontend, Deploy backend (Docker), Deploy frontend to S3 |
| `Dockerfile` | `jenkins/Dockerfile` | `jenkins/jenkins:lts-alpine` + docker-cli, node/npm, aws-cli, pre-installed plugins |
| `docker-compose.jenkins.yml` | `jenkins/docker-compose.jenkins.yml` | Runs Jenkins on EC2; mounts host Docker socket + `.env` secrets |
| `plugins.txt` | `jenkins/plugins.txt` | Plugins baked into the image (git, workflow-aggregator, docker-workflow, junit, etc.) |
| `phase-9-cicd-pipeline.md` | `docs/module/appendix/phase-9.md` | Requirements for the CI/CD pipeline stages and testing gatekeeping |
| `03-IdentityAccessManagementJenkins.png` | `docs/images/` | Diagram: IAM/credential flow for Jenkins |
| `04-env_injection.png` | `docs/images/` | Diagram: how the `.env` secrets are injected into the pipeline |

## How the pieces connect

1. `ec2-setup-script.sh` provisions the EC2 host and starts Jenkins via `jenkins/docker-compose.jenkins.yml`.
2. Jenkins (built from `jenkins/Dockerfile`) runs `jenkins/Jenkinsfile` on each push to `main`.
3. The pipeline builds the backend Docker image (from `docker/backend/Dockerfile`) and runs it on EC2 with the production `.env`.
4. The pipeline builds the Angular app, rewrites `config.json` with the EC2 public IP, and `aws s3 sync`s it to the S3 bucket.
5. Because S3 and EC2 are different origins, the backend's `CORS_ALLOWED_ORIGINS` (set in `.env`) must list the S3 website URL — see `aws/REMOTE-DEPLOY.md`.

## Notes on secrets

The original `ec2-setup-script.sh` contains placeholder values (`=???...`) for `JWT_SECRET`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `EC2_PUBLIC_IP`. No real credentials are present in these copies. Fill in real values only in the deployment environment, never in committed files.
