#!/usr/bin/env bash
# Lab 2 starting state. Don't read this file before the lab: it shows the faults.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
if kubectl get ns "$NS" >/dev/null 2>&1; then
  echo "Namespace $NS already exists. Run cleanup.sh first."; exit 1
fi
mkdir -p "$OUT"
kubectl create ns "$NS" >/dev/null

rs() { # name, replicas, label key, label value, image, command (JSON list or empty)
  local cmd=""; [ -n "${6:-}" ] && cmd="        command: $6"
  kubectl apply -f - >/dev/null <<Y
apiVersion: apps/v1
kind: ReplicaSet
metadata: {name: $1, namespace: $NS}
spec:
  replicas: $2
  selector:
    matchLabels: {$3: $4}
  template:
    metadata:
      labels: {$3: $4}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: ${1}-container
        image: $5
$cmd
Y
}

# A bare Pod that exists before its ReplicaSet does.
kubectl apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: payments-k8m2x, namespace: $NS, labels: {app: payments}}
spec:
  terminationGracePeriodSeconds: 1
  containers:
  - {name: payments-container, image: "nginx:1.25-alpine"}
Y
rs new-replica-set 4 name busybox-pod busybox777 '["sleep", "3600"]'
rs frontend 3 app frontend nginx:1.27-alpine
rs payments 3 app payments nginx:1.27-alpine
rs legacy 2 app legacy nginx:1.27-alpine
rs batch 3 app batch busybox:1.37 '["sleep", "36000"]'

cat > "$OUT/rs-1.yaml" <<Y
apiVersion: v1
kind: ReplicaSet
metadata:
  name: replicaset-1
  namespace: $NS
spec:
  replicas: 2
  selector:
    matchLabels:
      app: reports
  template:
    metadata:
      labels:
        app: reports
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
Y
cat > "$OUT/rs-2.yaml" <<Y
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: replicaset-2
  namespace: $NS
spec:
  replicas: 2
  selector:
    matchLabels:
      tier: cache
  template:
    metadata:
      labels:
        tier: proxy
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
Y

for r in frontend payments legacy batch; do
  kubectl -n "$NS" wait --for=jsonpath='{.status.readyReplicas}'="$(kubectl -n "$NS" get rs "$r" -o jsonpath='{.spec.replicas}')" rs/"$r" --timeout=180s >/dev/null
done
victim=$(kubectl -n "$NS" get pod -l app=batch -o jsonpath='{.items[0].metadata.name}')
kubectl -n "$NS" label pod "$victim" drain=me >/dev/null
# Remember object identities so verify.sh can tell "modified" from "recreated".
kubectl -n "$NS" get rs new-replica-set -o jsonpath='{.metadata.uid}' > "$OUT/.nrs-uid"
echo "Lab 2 ready: namespace $NS, files and answers go in $OUT"
