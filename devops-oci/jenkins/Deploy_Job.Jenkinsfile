// Deploy_Job - scheduled daily auto-deploy of the latest mc-lovers release.
//
// This job is a THIN SSH wrapper. All deploy logic (download, integrity
// validation, graceful stop, bundle swap, readiness verification, rollback)
// lives in the single host-side script ~/deploy/mc-deploy.sh so it stays
// testable on the host independently of Jenkins and is not duplicated across
// the scheduled and manual jobs (design: "Jenkins jobs (thin)").
//
// Host-binding: the target (the `mc` screen session) is a host user process,
// not a container, so this reaches the host over SSH-back-to-host via
// host.docker.internal (mapped to the host gateway in compose.yaml) rather
// than the Docker-outside-of-Docker pattern used in devops-aws/.
//
// Secrets: the SSH private key is NOT committed and NOT baked into the image.
// It is stored as a Jenkins "SSH Username with private key" credential and
// referenced here by ID only (Req 4.3).
pipeline {
    agent any

    // [Deploy credential + host]
    //
    // MC_DEPLOY_SSH_CRED is the Jenkins credential ID of the dedicated deploy
    // key. MC_HOST resolves to the VM host gateway from inside the container.
    environment {
        MC_DEPLOY_SSH_CRED = 'mc-oci-deploy-key'
        MC_HOST            = 'ubuntu@host.docker.internal'
    }

    triggers {
        // [Schedule]
        //
        // Once per day at 00:00. Jenkins cron granularity is one minute; the
        // "00:00 UTC daily" contract holds because the controller timezone is
        // pinned to UTC via JAVA_OPTS=-Duser.timezone=UTC in compose.yaml,
        // so this expression is evaluated in UTC (Req 1.1).
        cron('0 0 * * *')
    }

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    stages {
        stage('Deploy latest release') {
            steps {
                // sshagent loads the deploy private key into an ssh-agent for
                // the duration of the block; the key never lands on disk.
                sshagent(credentials: [env.MC_DEPLOY_SSH_CRED]) {
                    // StrictHostKeyChecking=accept-new trusts the host key on
                    // first connect, then pins it, so the job is not blocked by
                    // an interactive prompt on the initial run.
                    sh """
                        ssh -o StrictHostKeyChecking=accept-new \\
                            ${MC_HOST} '~/deploy/mc-deploy.sh --deploy'
                    """
                }
            }
        }
    }

    post {
        failure {
            echo 'Deploy_Job failed. The host script leaves a running server in the mc session.'
        }
        success {
            echo 'Deploy_Job succeeded. Latest release is live (or unchanged).'
        }
    }
}
