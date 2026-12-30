#!/usr/bin/env bash
# Lab 4 starting state. Don't read this file before the lab: it shows the faults.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

for n in $ALL_NS; do
  if kubectl get ns "$n" >/dev/null 2>&1; then
    echo "Namespace $n already exists. Nothing was changed."
    echo "If it is left over from this lab, run cleanup.sh first."; exit 1
  fi
done
if kubectl get ns --no-headers | grep -q Terminating; then
  echo "A namespace is still being deleted. Wait until it is gone, then run setup.sh again."; exit 1
fi

mkdir -p "$OUT"
echo "$ctx" > "$OUT/.setup-context"
for n in $SETUP_NS; do
  kubectl apply -f - >/dev/null <<Y
apiVersion: v1
kind: Namespace
metadata: {name: $n, labels: {cka-lab: "04"}}
Y
done
# Pods can't be created until a namespace has its default ServiceAccount.
for n in $SETUP_NS; do
  i=0
  until kubectl -n "$n" get sa default >/dev/null 2>&1; do
    i=$((i+1)); [ "$i" -lt 60 ] || { echo "Timed out waiting for namespace $n"; exit 1; }
    sleep 1
  done
done

pod() { # namespace, name, image
  kubectl -n "$1" run "$2" --image="$3" --command -- sleep 86400 >/dev/null
}
pod research api busybox:1.37
pod research worker busybox:1.37
pod research cache busybox:1.37
pod finance ledger busybox:1.37
pod finance blue busybox:1.37
pod marketing client busybox:1.37

db() { # namespace, text the database answers with
  kubectl apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: db, namespace: $1, labels: {app: db}}
spec:
  containers:
  - name: db
    image: nginx:1.27-alpine
    command: ["sh", "-c", "echo $2 > /usr/share/nginx/html/index.html && exec nginx -g 'daemon off;'"]
    readinessProbe:
      httpGet: {path: /, port: 80}
---
apiVersion: v1
kind: Service
metadata: {name: db-service, namespace: $1}
spec:
  selector: {app: db}
  ports:
  - {port: 80, targetPort: 80}
Y
}
db marketing marketing-database
db dev dev-database

kubectl -n billing create quota team-quota --hard=pods=2 >/dev/null
kubectl -n analytics create quota compute-quota --hard=requests.cpu=500m,requests.memory=512Mi >/dev/null
# A quota is only enforced cleanly once its usage has been calculated.
kubectl -n billing wait --for=jsonpath='{.status.hard.pods}'=2 quota/team-quota --timeout=60s >/dev/null
kubectl -n analytics wait --for=jsonpath='{.status.hard.requests\.cpu}'=500m quota/compute-quota --timeout=60s >/dev/null
kubectl -n dev create serviceaccount deployer >/dev/null

dep() { # namespace, name, replicas, extra Pod spec line
  kubectl apply -f - >/dev/null <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $2, namespace: $1}
spec:
  replicas: $3
  selector:
    matchLabels: {app: $2}
  template:
    metadata:
      labels: {app: $2}
    spec:
      terminationGracePeriodSeconds: 1
      ${4:-}
      containers:
      - name: nginx
        image: nginx:1.27-alpine
Y
}
dep billing payments 4
dep analytics report 3
dep staging release 2 "serviceAccountName: deployer"

kubectl -n research wait --for=condition=Ready pod --all --timeout=180s >/dev/null
kubectl -n finance wait --for=condition=Ready pod --all --timeout=180s >/dev/null
kubectl -n marketing wait --for=condition=Ready pod --all --timeout=180s >/dev/null
kubectl -n dev wait --for=condition=Ready pod --all --timeout=180s >/dev/null
kubectl -n billing wait --for=jsonpath='{.status.readyReplicas}'=2 deploy/payments --timeout=180s >/dev/null

# Remember identities so verify.sh can tell "modified" from "recreated".
kubectl -n billing get deploy payments -o jsonpath='{.metadata.uid}' > "$OUT/.uid-payments"
kubectl -n billing get quota team-quota -o jsonpath='{.metadata.uid}' > "$OUT/.uid-team-quota"
kubectl -n analytics get deploy report -o jsonpath='{.metadata.uid}' > "$OUT/.uid-report"
kubectl -n analytics get quota compute-quota -o jsonpath='{.metadata.uid}' > "$OUT/.uid-compute-quota"
kubectl -n staging get deploy release -o jsonpath='{.metadata.uid}' > "$OUT/.uid-release"
kubectl get ns --no-headers | wc -l | tr -d ' ' > "$OUT/.ns-count"
echo "Lab 4 ready. Answer files go in $OUT"
