// Task 5: check out the code, build the JAR, and push it to the Nexus server.
// Runs on the Jenkins pod from k8s/jenkins-deployment.yaml. Jenkins reaches Nexus
// through the "nexus" Kubernetes Service (k8s/service.yaml) at http://nexus:8081.
//
// One-time Jenkins setup (see README):
//   Manage Jenkins > Credentials > add "Username with password", ID = nexus-credentials
//   New Item > Pipeline > "Pipeline script from SCM" > Git > this repo, branch */main
pipeline {
    agent any

    options {
        skipStagesAfterUnstable()
    }

    environment {
        NEXUS_URL  = 'http://nexus:8081'
        NEXUS_REPO = 'maven-snapshots'      // version 0.0.1-SNAPSHOT goes to the snapshots repo
        ARTIFACT   = 'csit314-webapp'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                sh 'git log -1 --oneline'
            }
        }

        stage('Test') {
            steps {
                // The Maven wrapper downloads Maven itself, so no Maven tool setup is needed in Jenkins.
                sh 'chmod +x mvnw && ./mvnw -B clean test'
            }
        }

        stage('Build JAR') {
            steps {
                sh './mvnw -B package -DskipTests'
                sh 'ls -lh target/*.jar'
            }
        }

        stage('Archive JAR') {
            steps {
                archiveArtifacts artifacts: 'target/*.jar', fingerprint: true
            }
        }

        stage('Push JAR to Nexus') {
            steps {
                withCredentials([usernamePassword(credentialsId: 'nexus-credentials',
                                                  usernameVariable: 'NEXUS_USER',
                                                  passwordVariable: 'NEXUS_PASS')]) {
                    // Maven reads the credentials from these environment variables
                    // (${env.NEXUS_USER}), so the password is never written into the file.
                    sh '''
cat > nexus-settings.xml <<'XML'
<settings>
  <servers>
    <server>
      <id>nexus-snapshots</id>
      <username>${env.NEXUS_USER}</username>
      <password>${env.NEXUS_PASS}</password>
    </server>
    <server>
      <id>nexus-releases</id>
      <username>${env.NEXUS_USER}</username>
      <password>${env.NEXUS_PASS}</password>
    </server>
  </servers>
</settings>
XML
./mvnw -B -s nexus-settings.xml deploy -DskipTests
'''
                }
            }
        }

        stage('Verify JAR in Nexus') {
            steps {
                withCredentials([usernamePassword(credentialsId: 'nexus-credentials',
                                                  usernameVariable: 'NEXUS_USER',
                                                  passwordVariable: 'NEXUS_PASS')]) {
                    // Ask the Nexus REST API which JARs it now holds for this project.
                    // Retries because Nexus can take a few seconds to index a new upload.
                    sh '''
for attempt in 1 2 3 4 5 6 7 8 9 10 11 12; do
  if curl -fsS -u "$NEXUS_USER:$NEXUS_PASS" \
      "$NEXUS_URL/service/rest/v1/search/assets?repository=$NEXUS_REPO&name=$ARTIFACT&maven.extension=jar" \
      | grep '"downloadUrl"'; then
    echo "JAR found in Nexus."
    exit 0
  fi
  echo "Not indexed yet, retrying ($attempt/12)..."
  sleep 5
done
echo "JAR not found in Nexus."
exit 1
'''
                }
            }
        }
    }

    post {
        always {
            sh 'rm -f nexus-settings.xml'
        }
        success {
            echo 'SUCCESS: JAR built and pushed to Nexus.'
        }
        failure {
            echo 'FAILED: check the stage that turned red.'
        }
    }
}
