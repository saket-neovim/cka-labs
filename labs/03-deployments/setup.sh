#!/usr/bin/env bash
# Lab 3 starting state. Don't read this file before the lab: it shows the faults.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
if kubectl get ns "$NS" >/dev/null 2>&1; then
  echo "Namespace $NS already exists. Run cleanup.sh first."; exit 1
fi
mkdir -p "$OUT"
kubectl create ns "$NS" >/dev/null
k() { kubectl -n "$NS" "$@"; }

dep() { # name, replicas, image, extra Pod spec line, command (JSON list or empty)
  local cmd=""; [ -n "${5:-}" ] && cmd="        command: $5"
  kubectl apply -f - >/dev/null <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $1, namespace: $NS}
spec:
  replicas: $2
  selector:
    matchLabels: {app: $1}
  template:
    metadata:
      labels: {app: $1}
    spec:
      terminationGracePeriodSeconds: 1
      ${4:-}
      containers:
      - name: ${1%%-*}-container
        image: $3
$cmd
Y
}

k create serviceaccount checkout-sa >/dev/null
dep frontend-deployment 4 busybox888 "" '["sleep", "3600"]'
dep cache 2 nginx:1.25-alpine
dep orders 3 nginx:1.27-alpine
dep checkout 3 nginx:1.27-alpine "serviceAccountName: checkout"

k rollout status deploy/cache --timeout=180s >/dev/null
k rollout status deploy/orders --timeout=180s >/dev/null
# A change that never rolled out, and a rollout that got stuck.
k rollout pause deploy/cache >/dev/null
k set image deploy/cache cache-container=nginx:1.27-alpine >/dev/null
k set image deploy/orders orders-container=nginx:1.27-alpne >/dev/null
k wait --for=jsonpath='{.status.updatedReplicas}'=1 deploy/orders --timeout=60s >/dev/null
k wait --for=jsonpath='{.status.replicas}'=4 deploy/frontend-deployment --timeout=60s >/dev/null

cat > "$OUT/deploy-1.yaml" <<Y
apiVersion: apps/v1
kind: deployment
metadata:
  name: deployment-1
  namespace: $NS
spec:
  replicas: 2
  selector:
    matchLabels:
      app: billing
  template:
    metadata:
      labels:
        app: billing
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
Y
cat > "$OUT/deploy-2.yaml" <<Y
apiVersion: apps/v1
kind: Deployment
metadata:
  name: deployment-2
  namespace: $NS
spec:
  replicas: "2"
  selector:
    matchLabels:
      app: reports-api
  template:
    metadata:
      labels:
        app: reports
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
Y

# Remember identities so verify.sh can tell "modified" from "recreated".
for d in frontend-deployment cache orders checkout; do
  k get deploy "$d" -o jsonpath='{.metadata.uid}' > "$OUT/.uid-$d"
done
k get rs -l app=frontend-deployment -o jsonpath='{.items[0].metadata.name}' > "$OUT/.frontend-rs"
echo "Lab 3 ready: namespace $NS, files and answers go in $OUT"
