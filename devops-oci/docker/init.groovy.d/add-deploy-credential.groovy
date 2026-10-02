// add-deploy-credential.groovy
//
// Jenkins init script (devops-oci/docker/init.groovy.d/).
// Runs on every Jenkins startup from $JENKINS_HOME/init.groovy.d/.
//
// Purpose: decode the MC_DEPLOY_PRIVATE_KEY_B64 environment variable (a single-line
// base64-encoded OpenSSH PEM private key) and register it as a Jenkins SSH credential
// so the Deploy_Job and Reboot_Action pipelines can use it without any manual UI step.
//
// The Groovy init script path is used instead of the JCasC credentials block because
// Docker environment variables cannot carry literal newlines reliably. The base64
// encoding sidesteps the newline problem; this script reconstructs the PEM string
// (Requirement 1.7, design: Groovy init script for SSH credential).
//
// Idempotency: the credential is added only if no credential with ID mc-oci-deploy-key
// already exists in the global store, so repeated startups are safe.
//
// Error handling: the entire script is wrapped in try/catch. If MC_DEPLOY_PRIVATE_KEY_B64
// is absent or contains invalid base64, a warning is logged to the Jenkins startup log
// and the script returns without crashing Jenkins startup (Requirement 1.7).

import jenkins.model.Jenkins
import com.cloudbees.plugins.credentials.CredentialsScope
import com.cloudbees.plugins.credentials.SystemCredentialsProvider
import com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey
import com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey.DirectEntryPrivateKeySource

try {
    // 1. Read and validate the base64-encoded private key from the environment.
    def b64Key = System.getenv('MC_DEPLOY_PRIVATE_KEY_B64')
    if (!b64Key || b64Key.trim().isEmpty()) {
        println('[add-deploy-credential] WARNING: MC_DEPLOY_PRIVATE_KEY_B64 is not set. ' +
                'The mc-oci-deploy-key credential will not be created. ' +
                'Set the variable in .env and rebuild to add the credential.')
        return
    }

    // 2. Decode the base64 string to recover the PEM private key (with newlines).
    def pemBytes = Base64.getDecoder().decode(b64Key.trim())
    def pemKey   = new String(pemBytes, 'UTF-8')

    // 3. Check whether mc-oci-deploy-key already exists in the global credentials
    //    store to keep the script idempotent across restarts.
    def store       = SystemCredentialsProvider.getInstance().getStore()
    def globalDomain = com.cloudbees.plugins.credentials.domains.Domain.global()
    def existingCred = SystemCredentialsProvider.getInstance()
            .getCredentials()
            .find { it.id == 'mc-oci-deploy-key' }

    if (existingCred) {
        println('[add-deploy-credential] INFO: mc-oci-deploy-key already exists; skipping.')
        return
    }

    // 4. Build the SSH Username with Private Key credential.
    def keySource = new DirectEntryPrivateKeySource(pemKey)
    def credential = new BasicSSHUserPrivateKey(
            CredentialsScope.GLOBAL,
            'mc-oci-deploy-key',    // ID used in both Jenkinsfiles
            'ubuntu',               // SSH username on the OCI VM
            keySource,
            '',                     // passphrase (none)
            'OCI VM deploy key for mc-deploy.sh'  // description
    )

    // 5. Register the credential in the global domain.
    store.addCredentials(globalDomain, credential)
    println('[add-deploy-credential] INFO: mc-oci-deploy-key credential created successfully.')

} catch (Exception e) {
    // Log the error without crashing Jenkins startup (Requirement 1.7 error handling).
    println('[add-deploy-credential] WARNING: Failed to create mc-oci-deploy-key credential: ' +
            e.getMessage() + '. Fix MC_DEPLOY_PRIVATE_KEY_B64 in .env and rebuild.')
}
