# CSIT 314 Final – Spring Boot + MySQL on Kubernetes (Minikube)

A Spring Boot "Hello World" web app that connects to MySQL, plus Jenkins and
Nexus, all running on a Minikube Kubernetes cluster. Jenkins checks out this
repository, builds the JAR and pushes it to Nexus.

| What | Where |
|---|---|
| Spring Boot app | `src/`, `pom.xml`, `Dockerfile` |
| Jenkins pipeline | `Jenkinsfile` |
| Kubernetes manifests + deploy script | `k8s/` |

## Files → tasks

| Task | File | What it creates |
|---|---|---|
| 0 | `src/`, `pom.xml` | Spring Boot hello world that connects to MySQL |
| 1 | `k8s/jenkins-deployment.yaml` | Jenkins LTS Deployment (+ `jenkins-home` PVC) |
| 2 | `k8s/nexus-deployment.yaml` | Nexus 3 Deployment (+ `nexus-data` PVC) |
| 3 | `k8s/mysql-deployment.yaml` | MySQL 8.4 Deployment |
| 4 | `k8s/mysql-configmap.yaml` | ConfigMap `mysql-config`: DB name, username, password |
| 5 | `Jenkinsfile` | Checkout → Test → Build JAR → Archive → Push JAR to Nexus → Verify |
| 6 | `k8s/webapp-deployment.yaml` | Webapp Deployment (image `csit314-webapp:1`) |
| 7 | `k8s/pv.yaml` | PersistentVolume `mysql-pv` (2Gi, hostPath `/data/mysql-pv`) |
| 8 | `k8s/pvc.yaml` | PersistentVolumeClaim `mysql-pvc`, bound to `mysql-pv` |
| 9 | `k8s/service.yaml` | Services `mysql-service`, `webapp-service`, `jenkins`, `nexus` |
| 10 | `k8s/deploy.sh` | Starts Minikube, deploys everything, checks ConfigMaps/Deployments/Services |

## Prerequisites

A Linux machine (or VM) with at least **2 CPUs, 8 GB RAM and 20 GB free disk**
(4 CPUs is faster), Docker, Minikube and kubectl. On Debian/Ubuntu:

```bash
# Docker (skip if `docker ps` already works without sudo)
sudo apt-get update && sudo apt-get install -y docker.io curl git
sudo usermod -aG docker $USER && newgrp docker

# Minikube + kubectl
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube && rm minikube-linux-amd64
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install kubectl /usr/local/bin/kubectl && rm kubectl
```

No Java or Maven is needed on the machine: the webapp image is built with a
multi-stage `Dockerfile`, and Jenkins uses the Maven wrapper (`./mvnw`).

## Quick start (one command)

```bash
git clone https://github.com/jastrzebskid1/csit314-final.git
cd csit314-final
./k8s/deploy.sh
```

`deploy.sh` will:

1. check that docker, minikube and kubectl are installed
2. start Minikube with the docker driver if it is not running, sized to the machine (up to 4 CPUs / 8 GB)
3. validate every manifest with `kubectl apply --dry-run=server`
4. build the webapp image inside Minikube: `minikube image build -t csit314-webapp:1 .`
5. apply all manifests and wait for every rollout
6. check that the ConfigMap exists, every Deployment is fully ready, every Service has endpoints, and `mysql-pvc` is Bound
7. call the webapp (`/` and `/db`) through `webapp-service`

It exits with code 0 only if every check passes. To choose the size yourself: `MINIKUBE_MEMORY=6144 MINIKUBE_CPUS=2 ./k8s/deploy.sh`.
If it reports that an existing Minikube cluster is too small, run `minikube delete` and start it again.

## Apply and verify each file by hand

Run from the repository root. Apply in this order (ConfigMap and storage first).

| File | Apply | Verify |
|---|---|---|
| `mysql-configmap.yaml` | `kubectl apply -f k8s/mysql-configmap.yaml` | `kubectl get configmap mysql-config` · `kubectl describe configmap mysql-config` |
| `pv.yaml` | `kubectl apply -f k8s/pv.yaml` | `kubectl get pv mysql-pv` (Available, then Bound) · `kubectl describe pv mysql-pv` |
| `pvc.yaml` | `kubectl apply -f k8s/pvc.yaml` | `kubectl get pvc mysql-pvc` (STATUS `Bound`, VOLUME `mysql-pv`) |
| `service.yaml` | `kubectl apply -f k8s/service.yaml` | `kubectl get svc` · `kubectl describe svc webapp-service` (Endpoints) · `minikube service list` |
| `mysql-deployment.yaml` | `kubectl apply -f k8s/mysql-deployment.yaml` | `kubectl rollout status deployment/mysql` · `kubectl get pods -l app=mysql` · `kubectl logs deployment/mysql` |
| `webapp-deployment.yaml` | `minikube image build -t csit314-webapp:1 .` then `kubectl apply -f k8s/webapp-deployment.yaml` | `kubectl rollout status deployment/webapp` · `kubectl get pods -l app=webapp` · `curl http://$(minikube ip):30080/db` |
| `jenkins-deployment.yaml` | `kubectl apply -f k8s/jenkins-deployment.yaml` | `kubectl rollout status deployment/jenkins` · `kubectl get pods -l app=jenkins` · `kubectl logs deployment/jenkins` |
| `nexus-deployment.yaml` | `kubectl apply -f k8s/nexus-deployment.yaml` | `kubectl rollout status deployment/nexus --timeout=1200s` · `kubectl get pods -l app=nexus` · `kubectl logs deployment/nexus` |
| `deploy.sh` | `./k8s/deploy.sh` | script prints `[OK]` per check and `All checks passed.` |

### Check that the app really talks to MySQL

```bash
URL=http://$(minikube ip):30080
curl $URL/                                   # Hello World from the CSIT 314 final project!
curl $URL/db                                 # {"product":"MySQL","version":"8.4.x",...}
curl -X POST $URL/api/messages -H 'Content-Type: application/json' -d '{"content":"hello from k8s"}'
curl $URL/api/messages

# Read the same row straight from the MySQL pod (bypassing the app):
kubectl exec deployment/mysql -- sh -c \
  'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" -e "SELECT * FROM messages;"'
```

## Webapp endpoints

| Path | Returns |
|---|---|
| `GET /` | `Hello World from the CSIT 314 final project!` |
| `GET /db` | Database product, version, JDBC URL, user, server time, row count |
| `GET /api/messages` | All rows in the `messages` table |
| `POST /api/messages` `{"content":"..."}` | Inserts a row, returns it with its new id |
| `GET /actuator/health` | `{"status":"UP"}` |

Locally (no Kubernetes) the app uses an in-memory H2 database: `./mvnw spring-boot:run`.
In Kubernetes, `SPRING_PROFILES_ACTIVE=kubernetes` switches it to MySQL at `mysql-service:3306`
using the database, user and password from the `mysql-config` ConfigMap.

## URLs

| Service | Inside the cluster | From the Minikube machine |
|---|---|---|
| Webapp | `http://webapp-service:8080` | `http://$(minikube ip):30080` |
| Jenkins | `http://jenkins:8080` | `http://$(minikube ip):32000` |
| Nexus | `http://nexus:8081` | `http://$(minikube ip):32081` |
| MySQL | `mysql-service:3306` | not exposed (ClusterIP) |

### Opening the UIs from your laptop

If Minikube runs on a VM, tunnel the NodePorts over SSH (`minikube ip` is usually `192.168.49.2`):

```bash
ssh -L 8080:192.168.49.2:30080 -L 8083:192.168.49.2:32000 -L 8081:192.168.49.2:32081 <user>@<vm>
```

Then open http://localhost:8080/db (webapp), http://localhost:8083 (Jenkins), http://localhost:8081 (Nexus).

## Nexus setup (once)

```bash
kubectl exec deployment/nexus -- cat /nexus-data/admin.password
```

1. Sign in as `admin` with that password and finish the setup wizard (set a new password, review the Community Edition license; uploads are refused until it is accepted).
2. The built-in `maven-snapshots` hosted repository is used, so you don't need to create one.

## Jenkins setup (once)

```bash
kubectl exec deployment/jenkins -- cat /var/jenkins_home/secrets/initialAdminPassword
```

1. Unlock Jenkins, choose **Install suggested plugins**, create the admin user.
2. **Manage Jenkins → Credentials → System → Global → Add Credentials**:
   Kind *Username with password*, username `admin`, password = your Nexus admin password, **ID `nexus-credentials`**.
3. **New Item → Pipeline** (name `csit314-final`) → *Pipeline script from SCM* → Git →
   repository URL of this repo, branch `*/main`, script path `Jenkinsfile`.
4. **Build Now**. All stages should turn green. The JAR then appears in Nexus under
   *Browse → maven-snapshots → edu/csit314/csit314-webapp*.

## Tear down

```bash
kubectl delete -f k8s/           # remove everything (PV data on the node is kept: Retain)
minikube stop                    # or: minikube delete
```
