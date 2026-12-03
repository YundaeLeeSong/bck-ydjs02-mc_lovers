// Reboot_Action - manually triggered restart of the Minecraft server.
//
// This job is a THIN SSH wrapper, identical in shape to Deploy_Job but calling
// the host script with --reboot: it only stops and relaunches the server from
// the currently deployed bundle (no download, no extract) and verifies
// readiness on 25565/19132 (design: "--reboot algorithm", Req 3).
//
// It is manually triggered from the Jenkins web UI (no `triggers` block), so an
// authenticated operator drives it on demand (Req 3.1).
//
// Host-binding and secrets follow the same model as Deploy_Job: SSH-back-to-host
// via host.docker.internal, deploy key referenced by Jenkins credential ID only
// and never committed (Req 4.3).
pipeline {
    agent any

    environment {
        MC_DEPLOY_SSH_CRED = 'mc-oci-deploy-key'
        MC_HOST            = 'ubuntu@host.docker.internal'
    }

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    stages {
        stage('Reboot Minecraft server') {
            steps {
                sshagent(credentials: [env.MC_DEPLOY_SSH_CRED]) {
                    sh """
                        ssh -o StrictHostKeyChecking=accept-new \\
                            ${MC_HOST} '~/deploy/mc-deploy.sh --reboot'
                    """
                }
            }
        }
    }

    post {
        failure {
            echo 'Reboot_Action failed to bring the server back on 25565/19132.'
        }
        success {
            echo 'Reboot_Action succeeded. Server is reachable in the mc session.'
        }
    }
}
