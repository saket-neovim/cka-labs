#!/usr/bin/env bash
# Lab 1 starting state. Don't read this file before the lab: it shows the faults.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
if kubectl get ns "$NS" >/dev/null 2>&1; then
  echo "Namespace $NS already exists. Run cleanup.sh first."; exit 1
fi
mkdir -p "$OUT"
kubectl create ns "$NS" >/dev/null
for s in 7hx2k m4qzp vd9tw; do
cat <<Y
apiVersion: v1
kind: Pod
metadata: {name: newpods-$s, namespace: $NS, labels: {app: newpods}}
spec:
  terminationGracePeriodSeconds: 1
  containers:
  - {name: busybox, image: "busybox:1.37", command: ["sleep", "36000"]}
---
Y
done | kubectl apply -f - >/dev/null
kubectl apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: webapp, namespace: $NS, labels: {app: webapp}}
spec:
  containers:
  - {name: nginx, image: "nginx:1.27-alpine"}
  - {name: agentx, image: "registry.invalid/agentx:1.0"}
---
apiVersion: v1
kind: Pod
metadata: {name: orders-api, namespace: $NS, labels: {app: orders, tier: backend}}
spec:
  terminationGracePeriodSeconds: 1
  containers:
  - name: api
    image: busybox:1.37
    env: [{name: ORDERS_REGION, value: ap-south-1}]
    command: ["sh", "-c", "echo orders-api starting in \$ORDERS_REGION; sleeep 36000"]
Y
kubectl -n "$NS" wait --for=condition=Ready pod -l app=newpods --timeout=100s >/dev/null
# Wait (up to 60s) until every Pod has settled into its starting state.
for _ in $(seq 30); do
  r=$(kubectl -n "$NS" get pod orders-api -o jsonpath='{.status.containerStatuses[0].restartCount}')
  a=$(kubectl -n "$NS" get pod webapp -o jsonpath='{.status.containerStatuses[?(@.name=="nginx")].ready}')
  if [ "${r:-0}" -ge 1 ] && [ "$a" = true ]; then break; fi
  sleep 2
done
echo "Lab 1 ready: namespace $NS, answer files go in $OUT"
