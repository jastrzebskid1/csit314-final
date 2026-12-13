# CSIT 314 Final: Spring Boot and MySQL on Kubernetes

A Spring Boot hello world app that connects to MySQL, running on Minikube with
Jenkins and Nexus. Jenkins checks out this repository, builds the JAR and pushes
it to Nexus.

## Files

| Task | File | Purpose |
|---|---|---|
| Setup | `src/`, `pom.xml`, `Dockerfile` | Spring Boot app |
| 1 | `k8s/jenkins-deployment.yaml` | Jenkins Deployment and its storage claim |
| 2 | `k8s/nexus-deployment.yaml` | Nexus Deployment and its storage claim |
| 3 | `k8s/mysql-deployment.yaml` | MySQL Deployment |
| 4 | `k8s/mysql-configmap.yaml` | MySQL database name, username and password |
| 5 | `Jenkinsfile` | Pipeline: checkout, test, build, archive, push to Nexus, verify |
| 6 | `k8s/webapp-deployment.yaml` | Webapp Deployment |
| 7 | `k8s/pv.yaml` | PersistentVolume for MySQL |
| 8 | `k8s/pvc.yaml` | PersistentVolumeClaim for MySQL |
| 9 | `k8s/service.yaml` | Services for all four Deployments |
| 10 | `k8s/deploy.sh` | Starts Minikube, deploys everything and checks it |

## Prerequisites

A Linux machine or VM with 2 CPUs, 8 GB of RAM, 20 GB of free disk, Docker,
Minikube and kubectl. Java and Maven are not needed. To install the tools on
Debian or Ubuntu:

```bash
sudo apt-get update && sudo apt-get install -y docker.io curl git
sudo usermod -aG docker $USER && newgrp docker

curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube && rm minikube-linux-amd64
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install kubectl /usr/local/bin/kubectl && rm kubectl
```

## Run

```bash
git clone https://github.com/jastrzebskid1/csit314-final.git
cd csit314-final
./k8s/deploy.sh
```

The script starts Minikube, validates the YAML files, builds the webapp image,
deploys everything and checks the result. It ends with `All checks passed.`

If it says the existing Minikube cluster is too small, run `minikube delete` and
try again. This deletes everything in that cluster.

## Apply and verify by hand

Start Minikube first, then run these from the project folder in this order.

| Apply | Verify |
|---|---|
| `kubectl apply -f k8s/mysql-configmap.yaml` | `kubectl get configmap mysql-config` |
| `kubectl apply -f k8s/pv.yaml` | `kubectl get pv mysql-pv` |
| `kubectl apply -f k8s/pvc.yaml` | `kubectl get pvc mysql-pvc` |
| `kubectl apply -f k8s/service.yaml` | `kubectl get svc` |
| `kubectl apply -f k8s/mysql-deployment.yaml` | `kubectl get pods -l app=mysql` |
| `minikube image build -t csit314-webapp:1 .`<br>`kubectl apply -f k8s/webapp-deployment.yaml` | `kubectl get pods -l app=webapp` |
| `kubectl apply -f k8s/jenkins-deployment.yaml` | `kubectl get pods -l app=jenkins` |
| `kubectl apply -f k8s/nexus-deployment.yaml` | `kubectl get pods -l app=nexus` |

## Test the webapp

```bash
URL=http://$(minikube ip):30080
curl $URL/       # hello world message
curl $URL/db     # database the app is connected to
curl -X POST $URL/api/messages -H 'Content-Type: application/json' -d '{"content":"hello from k8s"}'
curl $URL/api/messages

# Read the same row directly from MySQL
kubectl exec deployment/mysql -- sh -c \
  'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" -e "SELECT * FROM messages;"'
```

Without Kubernetes, `./mvnw spring-boot:run` runs the app with an in-memory H2
database. This needs Java 17 or newer.

## URLs

| Service | Inside the cluster | From the Minikube machine |
|---|---|---|
| Webapp | `http://webapp-service:8080` | `http://$(minikube ip):30080` |
| Jenkins | `http://jenkins:8080` | `http://$(minikube ip):32000` |
| Nexus | `http://nexus:8081` | `http://$(minikube ip):32081` |
| MySQL | `mysql-service:3306` | not exposed |

### Opening the UIs from your laptop

If Minikube runs on a VM, open an SSH tunnel. Replace `192.168.49.2` if
`minikube ip` prints something else.

```bash
ssh -L 8080:192.168.49.2:30080 -L 8083:192.168.49.2:32000 -L 8081:192.168.49.2:32081 <user>@<vm>
```

Then open http://localhost:8080 (webapp), http://localhost:8083 (Jenkins) and
http://localhost:8081 (Nexus).

## Nexus setup

1. Get the first password: `kubectl exec deployment/nexus -- cat /nexus-data/admin.password`
2. Sign in as `admin`, set a new password and finish the setup wizard. Uploads
   are refused until the Community Edition license is accepted.

The pipeline uses the built-in `maven-snapshots` repository.

## Jenkins setup

1. Get the first password: `kubectl exec deployment/jenkins -- cat /var/jenkins_home/secrets/initialAdminPassword`
2. Install the suggested plugins and create the admin user.
3. Add a global credential of type *Username with password*, using the Nexus
   admin login and the ID `nexus-credentials`.
4. Create a Pipeline job with *Pipeline script from SCM*, Git, this repository's
   URL, branch `*/main` and script path `Jenkinsfile`.
5. Click **Build Now**. The JAR appears in Nexus under `maven-snapshots`.

## Clean up

```bash
minikube stop      # stop the cluster and keep the data
minikube delete    # delete the cluster and all its data
```
