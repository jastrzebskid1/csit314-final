#!/usr/bin/env bash
# Task 10: start Minikube, deploy everything, and check all ConfigMaps,
# Deployments and Services.   Usage:  ./k8s/deploy.sh
# Optional: MINIKUBE_MEMORY=6144 MINIKUBE_CPUS=2 ./k8s/deploy.sh
set -euo pipefail

K8S_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$K8S_DIR")"
IMAGE="csit314-webapp:1"
MIN_MEMORY=5500   # MB needed for Jenkins + Nexus + MySQL + webapp together

# Size Minikube to this machine: up to 4 CPUs / 8 GB, leaving 1 GB for the OS.
TOTAL_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
MEMORY="${MINIKUBE_MEMORY:-$(( TOTAL_MB - 1024 < 8192 ? TOTAL_MB - 1024 : 8192 ))}"
CPUS="${MINIKUBE_CPUS:-$(( $(nproc) < 4 ? $(nproc) : 4 ))}"

EXPECTED_CONFIGMAPS="mysql-config"
EXPECTED_DEPLOYMENTS="mysql webapp jenkins nexus"
EXPECTED_SERVICES="mysql-service webapp-service jenkins nexus"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m[OK]\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31m[FAIL]\033[0m %s\n' "$*"; FAILED=1; }
FAILED=0

step "1/7 Checking required tools"
for tool in docker minikube kubectl; do
  if command -v "$tool" >/dev/null 2>&1; then ok "$tool found: $(command -v "$tool")"
  else echo "ERROR: $tool is not installed. See README 'Prerequisites'." >&2; exit 1; fi
done

if [ "$MEMORY" -lt "$MIN_MEMORY" ]; then
  echo "ERROR: only ${MEMORY} MB available for Minikube, ${MIN_MEMORY} MB needed. Give this machine more RAM." >&2; exit 1
fi
# An existing cluster keeps the memory it was created with, so catch one that is too small.
have=$(docker inspect minikube --format '{{.HostConfig.Memory}}' 2>/dev/null || true)
have=$(( ${have:-0} / 1048576 ))
if [ "$have" -gt 0 ] && [ "$have" -lt "$MIN_MEMORY" ]; then
  echo "ERROR: the existing Minikube cluster only has ${have} MB. Run 'minikube delete' and try again." >&2; exit 1
fi
ok "Minikube size: ${MEMORY} MB RAM, ${CPUS} CPUs"

step "2/7 Starting the Minikube cluster"
if minikube status --format '{{.Host}} {{.APIServer}}' 2>/dev/null | grep -q "Running Running"; then
  ok "Minikube is already running"
else
  minikube start --driver=docker --memory="$MEMORY" --cpus="$CPUS"
fi
kubectl config use-context minikube >/dev/null
kubectl get nodes

step "3/7 Validating every manifest against the cluster (dry run)"
for f in mysql-configmap pv pvc service mysql-deployment webapp-deployment jenkins-deployment nexus-deployment; do
  kubectl apply --dry-run=server -f "$K8S_DIR/$f.yaml" >/dev/null   # set -e stops the script on an error
  ok "$f.yaml is valid"
done

step "4/7 Building the webapp image inside Minikube ($IMAGE)"
minikube image build -t "$IMAGE" "$PROJECT_DIR"

step "5/7 Deploying everything"
if kubectl get deployment webapp >/dev/null 2>&1; then REDEPLOY=1; else REDEPLOY=0; fi
kubectl apply -f "$K8S_DIR/mysql-configmap.yaml"
kubectl apply -f "$K8S_DIR/pv.yaml"
kubectl apply -f "$K8S_DIR/pvc.yaml"
kubectl apply -f "$K8S_DIR/service.yaml"
kubectl apply -f "$K8S_DIR/mysql-deployment.yaml"
kubectl apply -f "$K8S_DIR/webapp-deployment.yaml"
kubectl apply -f "$K8S_DIR/jenkins-deployment.yaml"
kubectl apply -f "$K8S_DIR/nexus-deployment.yaml"
# On a re-run the image tag is unchanged, so restart the webapp to pick up the new build.
if [ "$REDEPLOY" = 1 ]; then kubectl rollout restart deployment/webapp; fi

echo "Waiting for rollouts (Nexus can take a few minutes on first start)..."
for d in $EXPECTED_DEPLOYMENTS; do
  kubectl rollout status "deployment/$d" --timeout=1200s
done

step "6/7 Checking ConfigMaps, Deployments, Services and storage"
for cm in $EXPECTED_CONFIGMAPS; do
  if kubectl get configmap "$cm" >/dev/null 2>&1; then ok "ConfigMap $cm exists"; else bad "ConfigMap $cm missing"; fi
done
for d in $EXPECTED_DEPLOYMENTS; do
  ready=$(kubectl get deployment "$d" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true)
  want=$(kubectl get deployment "$d" -o jsonpath='{.spec.replicas}' 2>/dev/null || true)
  if [ -n "$want" ] && [ "${ready:-0}" = "$want" ]; then ok "Deployment $d ready ${ready}/${want}"
  else bad "Deployment $d ready ${ready:-0}/${want:-?}"; fi
done
for s in $EXPECTED_SERVICES; do
  eps=$(kubectl get endpointslices -l "kubernetes.io/service-name=$s" -o jsonpath='{.items[*].endpoints[*].addresses[*]}' 2>/dev/null || true)
  if [ -n "$eps" ]; then ok "Service $s -> endpoints $eps"; else bad "Service $s has no endpoints"; fi
done
phase=$(kubectl get pvc mysql-pvc -o jsonpath='{.status.phase}')
if [ "$phase" = "Bound" ]; then ok "PVC mysql-pvc is Bound to $(kubectl get pvc mysql-pvc -o jsonpath='{.spec.volumeName}')"
else bad "PVC mysql-pvc is $phase"; fi

echo
kubectl get configmaps,deployments,services,pv,pvc
echo
kubectl get pods -o wide

step "7/7 Smoke-testing the webapp through webapp-service"
URL="http://$(minikube ip):30080"
if curl -fsS "$URL/" && echo && curl -fsS "$URL/db" && echo; then ok "Webapp answered at $URL and reached MySQL"
else bad "Webapp did not answer at $URL"; fi

echo
if [ "$FAILED" -eq 0 ]; then
  printf '\033[1;32mAll checks passed.\033[0m\n'
else
  printf '\033[1;31mSome checks failed - see [FAIL] lines above.\033[0m\n'
fi
cat <<INFO

Inside this machine:   webapp  $URL
                       jenkins http://$(minikube ip):32000
                       nexus   http://$(minikube ip):32081
From another computer, see README section "Opening the UIs from your laptop".
INFO
exit "$FAILED"
