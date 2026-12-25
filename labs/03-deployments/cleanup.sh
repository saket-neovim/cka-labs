#!/usr/bin/env bash
# Removes the lab03 namespace and the files this lab created.
. "$(dirname "$0")/lib.sh"
kubectl delete ns "$NS" --ignore-not-found
# Only fixed file names, and only from inside the lab's answer folder.
if cd "$OUT" 2>/dev/null; then
  rm -f count.txt info.txt rs-count.txt orders.txt deploy-1.yaml deploy-2.yaml api.yaml
  rm -f .frontend-rs .uid-frontend-deployment .uid-cache .uid-orders .uid-checkout
  cd .. && { rmdir lab03 2>/dev/null || echo "Kept $OUT because it holds other files."; }
fi
echo "Lab 3 cleaned up."
